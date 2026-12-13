using System.Collections.Concurrent;
using System.Diagnostics;
using System.Reflection;
using System.Text.Json;
using CelesteMusicPlayer;

// Use an audio file at least 8 seconds long. For unattended checks, use a generated silent sample.
if (args.Length != 2 || !File.Exists(args[0]) || !File.Exists(args[1]))
{
    Console.Error.WriteLine("用法: EchoHostPlayerRegression <echo-audio-host.exe> <音频文件>");
    return 2;
}

const BindingFlags Members = BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public;
var playerType = typeof(HiFiOutputBackend).Assembly.GetType("CelesteMusicPlayer.EchoHostPlayer", throwOnError: true)!;
using var player = (IDisposable)Activator.CreateInstance(playerType, Members, null, [Path.GetFullPath(args[0])], null)!;
string audio = Path.GetFullPath(args[1]);
var positions = new ConcurrentQueue<(long At, double Seconds)>();
var errors = new ConcurrentQueue<string>();
var gaplessTransitions = new ConcurrentQueue<(long At, string NextPath, double NextDuration)>();
int ended = 0;

void Hook(string name, Delegate handler)
{
    var ev = playerType.GetEvent(name, Members) ?? throw new MissingMemberException(playerType.Name, name);
    ev.AddEventHandler(player, handler);
}

Hook("PositionChanged", new Action<double>(position => positions.Enqueue((Stopwatch.GetTimestamp(), position))));
Hook("Ended", new Action(() => Interlocked.Increment(ref ended)));
Hook("GaplessTrackChanged", new Action<string, double>((nextPath, nextDur) => gaplessTransitions.Enqueue((Stopwatch.GetTimestamp(), nextPath, nextDur))));
Hook("ErrorOccurred", new Action<string>(errors.Enqueue));
Hook("Disconnected", new Action<string>(message => errors.Enqueue("宿主断开：" + message)));
Hook("LogLine", new Action<string>(line => Console.WriteLine("  [宿主] " + line)));

async Task<T> CallAsync<T>(string name, params object?[] parameters)
{
    var method = playerType.GetMethod(name, Members) ?? throw new MissingMethodException(playerType.Name, name);
    return await (Task<T>)method.Invoke(player, parameters)!;
}

T Read<T>(string name)
{
    var prop = playerType.GetProperty(name, Members) ?? throw new MissingMemberException(playerType.Name, name);
    return (T)prop.GetValue(player)!;
}

static void Require(bool passed, string message)
{
    if (!passed) throw new InvalidOperationException(message);
}

void CheckHost()
{
    Require(errors.IsEmpty, string.Join(" / ", errors));
    Require(Read<bool>("IsRunning"), "音频宿主已经退出");
}

async Task CheckCommandAsync(string name, params object?[] parameters)
{
    Require(await CallAsync<bool>(name, parameters), name + " 返回失败");
    CheckHost();
}

async Task WaitForAsync(Func<bool> condition, TimeSpan timeout, string message)
{
    var timer = Stopwatch.StartNew();
    while (true)
    {
        CheckHost();
        if (condition()) return;
        Require(timer.Elapsed < timeout, message);
        await Task.Delay(50);
    }
}

try
{
    JsonElement devices = await CallAsync<JsonElement>("EnumerateDevicesAsync");
    Require(devices.TryGetProperty("result", out var list)
        && list.ValueKind == JsonValueKind.Array && list.GetArrayLength() > 0,
        "设备枚举未返回可用设备：" + devices.GetRawText());
    Console.WriteLine($"PASS 设备枚举（{list.GetArrayLength()} 台）");
    string? defaultDevId = null;
    string? defaultDevName = null;
    foreach (var dev in list.EnumerateArray())
    {
        if (dev.TryGetProperty("isDefault", out var isDef) && isDef.ValueKind == JsonValueKind.True)
        {
            if (dev.TryGetProperty("id", out var idProp) && idProp.ValueKind == JsonValueKind.String) defaultDevId = idProp.GetString();
            if (dev.TryGetProperty("name", out var nameProp) && nameProp.ValueKind == JsonValueKind.String) defaultDevName = nameProp.GetString();
            break;
        }
    }
    await CheckCommandAsync("ConfigureDeviceAsync", "shared", defaultDevId, defaultDevName, 0);
    // 验证 A5 设置开关 Clone 同步（铁律防漏拷贝）
    var cloneMethod = typeof(AppSettingsStore).GetMethod("Clone", BindingFlags.Static | BindingFlags.NonPublic)
        ?? throw new MissingMethodException(nameof(AppSettingsStore), "Clone");
    var cloneCheck = (AppSettingsState)cloneMethod.Invoke(null, [new AppSettingsState { EchoNativePlayback = true }])!;
    Require(cloneCheck.EchoNativePlayback, "AppSettingsStore.Clone 未同步 EchoNativePlayback");
    Console.WriteLine("PASS 指定声卡配置与 EchoNativePlayback 设置克隆校验");
    await CheckCommandAsync("SetVolumeAsync", 0.1f);
    var replayGainTags = (-6.0, -3.0, 1.0);
    await CheckCommandAsync("SetReplayGainAsync", new ReplayGainState { Mode = ReplayGainMode.Track }, replayGainTags);

    int beforeOpen = Volatile.Read(ref ended);
    long start = Stopwatch.GetTimestamp();
    await CheckCommandAsync("OpenFileAsync", audio, 0.0, CancellationToken.None);
    double duration = Read<double>("DurationSeconds");
    Require(double.IsFinite(duration) && duration >= 8, $"验收文件需要至少 8 秒，现在为 {duration:F2} 秒");
    await WaitForAsync(() => positions.Any(p => p.At >= start && p.Seconds >= 0.6), TimeSpan.FromSeconds(5),
        "起播收到命令响应，但宿主进度没有持续推进");
    Require(Volatile.Read(ref ended) == beforeOpen, "曲首播放时收到提前结束事件");
    var positionReady = positions.First(p => p.At >= start && p.Seconds > 0);
    Console.WriteLine($"PASS 起播与进度（首个正进度通知 {Stopwatch.GetElapsedTime(start, positionReady.At).TotalMilliseconds:F0} ms）");
    await CheckCommandAsync("SetReplayGainAsync", new ReplayGainState { Mode = ReplayGainMode.Album }, replayGainTags);
    await CheckCommandAsync("SetReplayGainAsync", new ReplayGainState { Mode = ReplayGainMode.Off, PreampDb = 6 }, replayGainTags);
    Console.WriteLine("PASS ReplayGain 起播设置、播放中切换及关闭回显");
    await CheckCommandAsync("SetEqAsync", new EqCurveState { Enabled = true, PreampDb = -6 });
    await CheckCommandAsync("SetEqAsync", new EqCurveState());
    await CheckCommandAsync("SetSafetyAsync", new DspSafetyState { HeadroomDb = -6, EnableLimiter = true });
    await CheckCommandAsync("SetSafetyAsync", DspSafetyState.Default());
    Console.WriteLine("PASS EQ、输入余量和限幅设置及关闭回显");

    await CheckCommandAsync("SetChannelBalanceAsync", new ChannelBalanceState
    {
        Enabled = true,
        Balance = -0.25,
        LeftGainDb = -3,
        RightGainDb = -1,
        SwapChannels = true,
        CrossfeedEnabled = true,
        CrossfeedLevel = 35,
        CrossfeedCutoffHz = 700
    });
    await CheckCommandAsync("SetChannelBalanceAsync", ChannelBalanceState.Default());
    await CheckCommandAsync("SetRackAsync", new RackState
    {
        RackOrder = [7, 0, 1, 2, 3, 4, 5, 6],
        Compressor = new CompressorSettings { Enabled = true, ThresholdDb = -18, Ratio = 4, Mix = 0.8 },
        StereoField = new StereoFieldSettings { Enabled = true, Width = 1.25, CenterGainDb = -1, SideGainDb = 1 },
        Matrix = new ChannelMatrixSettings { Enabled = true, LeftToLeft = 0.85, RightToLeft = 0.15, LeftToRight = 0.15, RightToRight = 0.85 }
    });
    await CheckCommandAsync("SetRackAsync", new RackState());
    Console.WriteLine("PASS 声道平衡、Crossfeed 与机架（顺序/压缩器/立体声场/声道矩阵）设置及关闭回显");

    string chineseIrDir = Path.Combine(Path.GetTempPath(), "房间校正回归测试");
    Directory.CreateDirectory(chineseIrDir);
    string chineseIrPath = Path.Combine(chineseIrDir, "脉冲响应_44100.wav");
    try
    {
        // 生成 44.1kHz 立体声单位脉冲（64 samples），同时验证中文路径与 44.1k->48k 重采样桥接
        const int irSr = 44100;
        const int irSamples = 64;
        using (var fs = new FileStream(chineseIrPath, FileMode.Create, FileAccess.Write, FileShare.None))
        using (var bw = new BinaryWriter(fs))
        {
            int dataBytes = irSamples * 2 * 4;
            bw.Write("RIFF"u8); bw.Write(36 + dataBytes); bw.Write("WAVE"u8);
            bw.Write("fmt "u8); bw.Write(16); bw.Write((short)3); bw.Write((short)2);
            bw.Write(irSr); bw.Write(irSr * 8); bw.Write((short)8); bw.Write((short)32);
            bw.Write("data"u8); bw.Write(dataBytes);
            for (int i = 0; i < irSamples; i++)
            {
                float v = i == 0 ? 0.5f : 0f;
                bw.Write(v);
                bw.Write(v);
            }
        }
        int activeRate = Read<int>("SampleRate");
        await CheckCommandAsync("SetRoomCorrectionAsync", new RoomCorrectionState
        {
            Enabled = true,
            IrPath = chineseIrPath,
            IrName = "脉冲响应_44100.wav",
            GainDb = -1.5,
            TrimDb = -0.5
        }, activeRate);
        Require(Read<int>("IrTapCount") > 0, "FIR 加载后 IrTapCount 仍为 0");
        await CheckCommandAsync("SetRoomCorrectionAsync", new RoomCorrectionState { Enabled = false }, activeRate);
        Require(Read<int>("IrTapCount") == 0, "FIR 关闭后 IrTapCount 未清零");
        Console.WriteLine("PASS FIR 房间校正（含中文路径与异采样率 IR 重采样）启用及关闭回显");
    }
    finally
    {
        try { if (File.Exists(chineseIrPath)) File.Delete(chineseIrPath); } catch { }
    }

    const double seekTarget = 4.0;
    long seek = Stopwatch.GetTimestamp();
    await CheckCommandAsync("SeekAsync", seekTarget, CancellationToken.None);
    await WaitForAsync(() => positions.Any(p => p.At >= seek && Math.Abs(p.Seconds - seekTarget) <= 0.65)
        && positions.Any(p => p.At >= seek && p.Seconds > seekTarget + 0.2), TimeSpan.FromSeconds(3),
        "拖动已返回成功，但宿主没有从目标位置继续推进");
    Console.WriteLine("PASS 定位后继续播放");

    await CheckCommandAsync("PauseAsync");
    await Task.Delay(250);
    double pausedPosition = Read<double>("PositionSeconds");
    await Task.Delay(650);
    Require(Math.Abs(Read<double>("PositionSeconds") - pausedPosition) <= 0.15, "暂停后进度仍在移动");
    long resume = Stopwatch.GetTimestamp();
    await CheckCommandAsync("ResumeAsync");
    await WaitForAsync(() => positions.Any(p => p.At >= resume && p.Seconds > pausedPosition + 0.2),
        TimeSpan.FromSeconds(2), "恢复已返回成功，但进度没有继续");
    Require(Volatile.Read(ref ended) == beforeOpen, "控制期间收到提前结束事件");
    Console.WriteLine("PASS 暂停与恢复");

    await CheckCommandAsync("SetVolumeAsync", 0f);
    await CheckCommandAsync("SetVolumeAsync", 0.1f);
    Console.WriteLine("PASS 静音和音量命令");

    long underruns = Read<long>("Underruns");
    await CheckCommandAsync("StopAsync");
    await Task.Delay(250);
    double stoppedPosition = Read<double>("PositionSeconds");
    await Task.Delay(650);
    CheckHost();
    Require(Math.Abs(Read<double>("PositionSeconds") - stoppedPosition) <= 0.15, "停止后进度仍在移动");
    Console.WriteLine("PASS 停止");

    // Reopen near the tail. Require output progress before counting an end as natural.
    int beforeTail = Volatile.Read(ref ended);
    double tail = duration - 1.5;
    long tailStart = Stopwatch.GetTimestamp();
    await CheckCommandAsync("OpenFileAsync", audio, tail, CancellationToken.None);
    await WaitForAsync(() => positions.Any(p => p.At >= tailStart && p.Seconds >= tail + 0.25)
        && Volatile.Read(ref ended) > beforeTail, TimeSpan.FromSeconds(6),
        "尾段没有持续输出，或未收到自然结束事件");
    Require(Volatile.Read(ref ended) == beforeTail + 1, "单次播放收到多个自然结束事件");
    underruns = Math.Max(underruns, Read<long>("Underruns"));
    Require(underruns == 0, $"播放报告 {underruns} 次输出缓冲欠载");

    Console.WriteLine("PASS 自然结束和缓冲欠载检查");

    // 两轨无缝续接回归：从尾段起播第一轨，挂载第二轨，验证不触发提前结束、收到无缝换轨且第二轨进度推进后自然结束
    string secondTrack = Path.Combine(Path.GetTempPath(), "celeste-echo-gapless-next.wav");
    try
    {
        const int sr2 = 48000;
        const int samples2 = sr2 * 2; // 2 秒低音量测试音
        using (var fs = new FileStream(secondTrack, FileMode.Create, FileAccess.Write, FileShare.None))
        using (var bw = new BinaryWriter(fs))
        {
            int dataBytes = samples2 * 2 * 2;
            bw.Write("RIFF"u8); bw.Write(36 + dataBytes); bw.Write("WAVE"u8);
            bw.Write("fmt "u8); bw.Write(16); bw.Write((short)1); bw.Write((short)2);
            bw.Write(sr2); bw.Write(sr2 * 4); bw.Write((short)4); bw.Write((short)16);
            bw.Write("data"u8); bw.Write(dataBytes);
            for (int i = 0; i < samples2; i++)
            {
                short s = (short)(Math.Sin(2 * Math.PI * 659.25 * i / sr2) * 32.0);
                bw.Write(s);
                bw.Write(s);
            }
        }

        // 按主播放器真实生命周期：自然播完后由新会话起播第一轨，推进后挂载第二轨无缝续接
        using var gaplessPlayer = (IDisposable)Activator.CreateInstance(playerType, Members, null, [Path.GetFullPath(args[0])], null)!;
        var gPositions = new ConcurrentQueue<(long At, double Seconds)>();
        var gTransitions = new ConcurrentQueue<(long At, string NextPath, double NextDuration)>();
        var gErrors = new ConcurrentQueue<string>();
        int gEnded = 0;

        void HookG(string name, Delegate handler)
        {
            var ev = playerType.GetEvent(name, Members) ?? throw new MissingMemberException(playerType.Name, name);
            ev.AddEventHandler(gaplessPlayer, handler);
        }
        async Task<T> CallGAsync<T>(string name, params object?[] parameters)
        {
            var method = playerType.GetMethod(name, Members) ?? throw new MissingMethodException(playerType.Name, name);
            return await (Task<T>)method.Invoke(gaplessPlayer, parameters)!;
        }
        T ReadG<T>(string name)
        {
            var prop = playerType.GetProperty(name, Members) ?? throw new MissingMemberException(playerType.Name, name);
            return (T)prop.GetValue(gaplessPlayer)!;
        }

        HookG("PositionChanged", new Action<double>(p => gPositions.Enqueue((Stopwatch.GetTimestamp(), p))));
        HookG("Ended", new Action(() => Interlocked.Increment(ref gEnded)));
        HookG("GaplessTrackChanged", new Action<string, double>((np, nd) => gTransitions.Enqueue((Stopwatch.GetTimestamp(), np, nd))));
        HookG("ErrorOccurred", new Action<string>(gErrors.Enqueue));
        HookG("Disconnected", new Action<string>(m => gErrors.Enqueue("无缝宿主断开：" + m)));
        HookG("LogLine", new Action<string>(line => Console.WriteLine("  [无缝宿主] " + line)));

        playerType.GetMethod("EnsureStarted", Members)!.Invoke(gaplessPlayer, null);
        Require(await CallGAsync<bool>("ConfigureDeviceAsync", "shared", null, null, 0), "无缝宿主 ConfigureDeviceAsync 失败");
        Require(await CallGAsync<bool>("SetVolumeAsync", 0.1f), "无缝宿主 SetVolumeAsync 失败");
        double gaplessTail = duration - 2.0;
        long gaplessStart = Stopwatch.GetTimestamp();
        Require(await CallGAsync<bool>("OpenFileAsync", audio, gaplessTail, CancellationToken.None), "无缝宿主 OpenFileAsync 失败");

        var gTimer = Stopwatch.StartNew();
        while (!gPositions.Any(p => p.At >= gaplessStart && p.Seconds >= gaplessTail + 0.1))
        {
            Require(gErrors.IsEmpty, string.Join(" / ", gErrors));
            Require(gTimer.Elapsed < TimeSpan.FromSeconds(5), "无缝测试第一轨未开始推进");
            await Task.Delay(50);
        }

        Require(await CallGAsync<bool>("PrepareGaplessAsync", secondTrack, CancellationToken.None), "PrepareGaplessAsync 返回失败");

        gTimer.Restart();
        while (gTransitions.IsEmpty)
        {
            Require(gErrors.IsEmpty, string.Join(" / ", gErrors));
            Require(gTimer.Elapsed < TimeSpan.FromSeconds(6), "第一轨播完后未收到 ECHO 无缝换轨事件");
            await Task.Delay(50);
        }
        Require(Volatile.Read(ref gEnded) == 0, "无缝换轨期间错误触发了曲目结束事件");
        var transition = gTransitions.Last();
        Require(string.Equals(Path.GetFullPath(transition.NextPath), Path.GetFullPath(secondTrack), StringComparison.OrdinalIgnoreCase),
            $"无缝换轨路径不匹配：{transition.NextPath}");

        gTimer.Restart();
        while (!(gPositions.Any(p => p.At >= transition.At && p.Seconds >= 0.25) && Volatile.Read(ref gEnded) == 1))
        {
            Require(gErrors.IsEmpty, string.Join(" / ", gErrors));
            Require(gTimer.Elapsed < TimeSpan.FromSeconds(6), "无缝切入第二轨后进度未推进或未自然结束");
            await Task.Delay(50);
        }
        long gUnderruns = ReadG<long>("Underruns");
        Require(gUnderruns == 0, $"无缝续接期间报告 {gUnderruns} 次输出缓冲欠载");
        Console.WriteLine("PASS 两轨无缝切歌续接（不断设备、换轨后进度归零推进、0 欠载）");
    }
    finally
    {
        try { if (File.Exists(secondTrack)) File.Delete(secondTrack); } catch { }
    }

    Console.WriteLine("PASS 全部自动判据通过。实际声音与音量变化由回采或人工确认。");
    return 0;
}
catch (Exception ex)
{
    Console.Error.WriteLine("FAIL " + ex.GetBaseException().Message);
    Console.Error.WriteLine($"  进度通知={positions.Count}  当前位置={Read<double>("PositionSeconds"):F2}s  结束事件={Volatile.Read(ref ended)}  欠载={Read<long>("Underruns")}");
    return 1;
}
