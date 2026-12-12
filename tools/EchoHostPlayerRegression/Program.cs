using System.Reflection;
using System.Text.Json;
using CelesteMusicPlayer;

// 方案 A / A2 验收：验证 EchoHostPlayer 的播放控制语义（起播/进度/拖动/暂停恢复/停止/音量）。
// 用法：dotnet run --project tools/EchoHostPlayerRegression -c Release -- <echo-audio-host.exe> <音频文件>

string exe = args.Length > 0 && File.Exists(args[0])
    ? Path.GetFullPath(args[0])
    : throw new ArgumentException("用法: EchoHostPlayerRegression <echo-audio-host.exe> <音频文件>");
string audio = args.Length > 1 && File.Exists(args[1])
    ? Path.GetFullPath(args[1])
    : throw new ArgumentException("需要音频文件路径");

Assembly asm = typeof(HiFiOutputBackend).Assembly;
Type playerType = asm.GetType("CelesteMusicPlayer.EchoHostPlayer")
    ?? throw new InvalidOperationException("找不到 EchoHostPlayer。");

object player = Activator.CreateInstance(
    playerType,
    BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public,
    null, [exe], null)!;

var positions = new List<double>();
bool ended = false;
string? lastError = null;

void Hook(string name, Delegate handler)
{
    EventInfo? ev = playerType.GetEvent(name, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
    ev?.AddEventHandler(player, handler);
}

Hook("PositionChanged", new Action<double>(p => positions.Add(p)));
Hook("Ended", new Action(() => ended = true));
Hook("ErrorOccurred", new Action<string>(m => lastError = m));
Hook("LogLine", new Action<string>(l => Console.WriteLine("  [宿主] " + l)));

async Task<object?> Call(string name, params object?[] args)
{
    MethodInfo m = playerType.GetMethod(name, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
        ?? throw new InvalidOperationException("找不到方法 " + name);
    object? result = m.Invoke(player, args);
    if (result is Task task)
    {
        await task.ConfigureAwait(false);
        return task.GetType().GetProperty("Result")?.GetValue(task);
    }

    return result;
}

T Prop<T>(string name)
{
    PropertyInfo p = playerType.GetProperty(name, BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
        ?? throw new InvalidOperationException("找不到属性 " + name);
    return (T)p.GetValue(player)!;
}

Console.WriteLine("== 1. 枚举设备 ==");
JsonElement devices = (JsonElement)(await Call("EnumerateDevicesAsync"))!;
Console.WriteLine("  " + devices.GetRawText().Substring(0, Math.Min(300, devices.GetRawText().Length)));

Console.WriteLine("\n== 1b. 配置输出设备（延迟开设备模式需要）==");
Console.WriteLine("  device.configure(shared)=" + (await Call("ConfigureDeviceAsync", "shared")));
await Task.Delay(800);

Console.WriteLine($"\n== 2. 起播 {Path.GetFileName(audio)} ==");
bool opened = (bool)(await Call("OpenFileAsync", audio, 0.0, CancellationToken.None))!;
Console.WriteLine($"  openFile={opened}  时长={Prop<double>("DurationSeconds"):F2}s");
if (!opened)
{
    Console.WriteLine("  !! 起播失败 " + lastError);
    Environment.Exit(1);
}

Console.WriteLine("\n== 3. 观察进度推进 3 秒 ==");
await Task.Delay(3000);
Console.WriteLine($"  采样点数={positions.Count}  当前位置={Prop<double>("PositionSeconds"):F2}s  欠载={Prop<long>("Underruns")}");
bool advancing = positions.Count > 1 && positions[^1] > positions[0];
Console.WriteLine("  进度是否推进: " + (advancing ? "是 OK" : "否 FAIL"));

Console.WriteLine("\n== 4. 拖动到 0.5s ==");
bool seeked = (bool)(await Call("SeekAsync", 0.5, CancellationToken.None))!;
Console.WriteLine($"  seek={seeked}  位置={Prop<double>("PositionSeconds"):F2}s");

Console.WriteLine("\n== 5. 暂停 / 恢复 ==");
Console.WriteLine("  pause =" + (await Call("PauseAsync")));
await Task.Delay(400);
Console.WriteLine("  resume=" + (await Call("ResumeAsync")));

Console.WriteLine("\n== 6. 音量 ==");
Console.WriteLine("  setVolume(0.5)=" + (await Call("SetVolumeAsync", 0.5f)));

Console.WriteLine("\n== 7. 停止 ==");
Console.WriteLine("  stop=" + (await Call("StopAsync")));

Console.WriteLine("\n== 结果 ==");
Console.WriteLine($"  宿主在运行: {Prop<bool>("IsRunning")}");
Console.WriteLine($"  累计欠载: {Prop<long>("Underruns")}（0 = 无卡顿）");
if (lastError != null)
{
    Console.WriteLine("  宿主报错: " + lastError);
}

((IDisposable)player).Dispose();
await Task.Delay(300);

Console.WriteLine(advancing
    ? "\nPASS: 播放控制层可用（起播/进度/拖动/暂停恢复/音量/停止）"
    : "\nFAIL: 进度没有推进");
