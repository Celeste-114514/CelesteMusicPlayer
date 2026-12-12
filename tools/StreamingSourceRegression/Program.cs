using System.Diagnostics;
using System.Globalization;
using System.Reflection;
using System.Security.Cryptography;
using CelesteMusicPlayer;
using NAudio.Wave;

// 流式源自测（P1 验收）：定位、结束、取消、连切 —— 并用完整 PCM 哈希证明
// 流式源与整轨解码**逐字节一致**（否则流式就是悄悄改了声音）。
//
// 用法：dotnet run --project tools/StreamingSourceRegression -c Release -- <ffmpeg.exe>

string ffmpeg = args.Length > 0 && File.Exists(args[0])
    ? Path.GetFullPath(args[0])
    : throw new ArgumentException("用法: StreamingSourceRegression <ffmpeg.exe>");

Type readerType = typeof(HiFiOutputBackend).Assembly.GetType("CelesteMusicPlayer.StreamingWaveReader")
    ?? throw new InvalidOperationException("找不到 StreamingWaveReader。");

const int Rate = 48000, Channels = 2, Bits = 32;
var format = WaveFormat.CreateIeeeFloatWaveFormat(Rate, Channels);
long bytesPerSecond = (long)Rate * Channels * (Bits / 8);

using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(3));
CancellationToken token = timeout.Token;
using var temp = new FixtureDirectory();

string longTrack = Path.Combine(temp.Directory.FullName, "full track.m4a");
string shortTrack = Path.Combine(temp.Directory.FullName, "short.flac");
await GenerateAsync(ffmpeg, longTrack, "4", token);
await GenerateAsync(ffmpeg, shortTrack, "0.07", token);

await VerifyStreamAsync(longTrack, TimeSpan.Zero, token);
await VerifyStreamAsync(longTrack, TimeSpan.FromSeconds(2), token);
await VerifyStreamAsync(shortTrack, TimeSpan.Zero, token);
await VerifySeekAsync(longTrack, token);
await VerifyConsecutiveSwitchesAsync(longTrack, token);
await VerifyDisposeStopsFfmpegAsync(longTrack, token);

Console.WriteLine("PASS: 完整解码一致、起点定位一致、短音频结束、运行中 seek、连续切换、释放后 FFmpeg 已退出");

// ---------- 各项验证 ----------

async Task<object> OpenAsync(string path, TimeSpan start, CancellationToken ct)
{
    MethodInfo open = readerType.GetMethod("OpenAsync", BindingFlags.Static | BindingFlags.NonPublic | BindingFlags.Public)
        ?? throw new InvalidOperationException("找不到 OpenAsync。");
    var task = (Task)open.Invoke(null, [
        ffmpeg,
        (Func<TimeSpan, IEnumerable<string>>)(s => DecoderArguments(path, s)),
        format,
        bytesPerSecond * 4, // 探测时长 4 秒
        start,
        40, 12, 5, 3000,
        ct,
    ])!;
    await task.ConfigureAwait(false);
    return task.GetType().GetProperty("Result")!.GetValue(task)!;
}

static IEnumerable<string> DecoderArguments(string path, TimeSpan start)
{
    yield return "-hide_banner";
    yield return "-nostdin";
    yield return "-loglevel";
    yield return "error";
    if (start > TimeSpan.Zero)
    {
        yield return "-ss";
        yield return start.TotalSeconds.ToString("0.######", CultureInfo.InvariantCulture);
    }

    yield return "-i";
    yield return path;
    foreach (string arg in new[] { "-map", "0:a:0", "-vn", "-c:a", "pcm_f32le", "-ar", Rate.ToString(), "-ac", Channels.ToString(), "-f", "f32le", "pipe:1" })
    {
        yield return arg;
    }
}

// 完整读取 + 与参考解码器逐字节比对
async Task VerifyStreamAsync(string path, TimeSpan start, CancellationToken ct)
{
    byte[] expected = await ReferenceHashAsync(path, start, ct);
    object reader = await OpenAsync(path, start, ct);
    try
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[8192];
        MethodInfo readAvailable = readerType.GetMethod("ReadAvailable", BindingFlags.Instance | BindingFlags.NonPublic)
            ?? throw new InvalidOperationException("找不到 ReadAvailable。");
        PropertyInfo endOfStream = readerType.GetProperty("EndOfStream")!;

        while (!(bool)endOfStream.GetValue(reader)!)
        {
            ct.ThrowIfCancellationRequested();
            int count = (int)readAvailable.Invoke(reader, [buffer, 0, buffer.Length])!;
            if (count > 0)
            {
                hash.AppendData(buffer, 0, count);
            }
            else
            {
                await Task.Delay(1, ct);
            }
        }

        if (!hash.GetHashAndReset().SequenceEqual(expected))
        {
            throw new InvalidOperationException($"流式 PCM 与参考解码不一致（start={start}）。");
        }

        // 读尽后再读必须返回 0（EOF），且不得补静音伪装成还有数据
        MethodInfo read = readerType.GetMethod("Read", [typeof(byte[]), typeof(int), typeof(int)])!;
        if ((int)read.Invoke(reader, [buffer, 0, buffer.Length])! != 0)
        {
            throw new InvalidOperationException("已读尽的流必须返回 EOF。");
        }
    }
    finally
    {
        ((IDisposable)reader).Dispose();
    }
}

// 运行中 seek：拖动进度 = 重开管道，必须从新位置继续且数据正确
async Task VerifySeekAsync(string path, CancellationToken ct)
{
    object reader = await OpenAsync(path, TimeSpan.Zero, ct);
    try
    {
        var buffer = new byte[4096];
        MethodInfo read = readerType.GetMethod("Read", [typeof(byte[]), typeof(int), typeof(int)])!;
        read.Invoke(reader, [buffer, 0, buffer.Length]); // 先正常读一段

        readerType.GetProperty("Position")!.SetValue(reader, bytesPerSecond * 2); // 拖到 2 秒
        long afterSeek = (long)readerType.GetProperty("Position")!.GetValue(reader)!;
        if (afterSeek != bytesPerSecond * 2)
        {
            throw new InvalidOperationException($"seek 后位置应为 {bytesPerSecond * 2}，实际 {afterSeek}。");
        }

        // 重开后要能继续读到数据（不能卡死 / 不能返回 0 被当成播完）
        int got = 0;
        for (int attempt = 0; attempt < 200 && got == 0; attempt++)
        {
            got = (int)read.Invoke(reader, [buffer, 0, buffer.Length])!;
            if (got == 0)
            {
                await Task.Delay(10, ct);
            }
        }

        if (got <= 0)
        {
            throw new InvalidOperationException("seek 重开管道后读不到数据。");
        }
    }
    finally
    {
        ((IDisposable)reader).Dispose();
    }
}

// 连续切换：反复 seek，模拟用户连拖 / 连切
async Task VerifyConsecutiveSwitchesAsync(string path, CancellationToken ct)
{
    object reader = await OpenAsync(path, TimeSpan.Zero, ct);
    try
    {
        var buffer = new byte[2048];
        MethodInfo read = readerType.GetMethod("Read", [typeof(byte[]), typeof(int), typeof(int)])!;
        foreach (double seconds in new[] { 1.0, 3.0, 0.5, 2.5, 0.0 })
        {
            readerType.GetProperty("Position")!.SetValue(reader, (long)(bytesPerSecond * seconds));
            int got = 0;
            for (int attempt = 0; attempt < 200 && got == 0; attempt++)
            {
                got = (int)read.Invoke(reader, [buffer, 0, buffer.Length])!;
                if (got == 0)
                {
                    await Task.Delay(10, ct);
                }
            }

            if (got <= 0)
            {
                throw new InvalidOperationException($"连续切换到 {seconds}s 后读不到数据。");
            }
        }

        // 切换过程中不得有欠载被当成"读尽"
        if ((bool)readerType.GetProperty("EndOfStream")!.GetValue(reader)!)
        {
            throw new InvalidOperationException("连续切换不应把流标记为已读尽。");
        }
    }
    finally
    {
        ((IDisposable)reader).Dispose();
    }
}

// 释放必须真的杀掉 FFmpeg（否则每切一首歌漏一个进程）
async Task VerifyDisposeStopsFfmpegAsync(string path, CancellationToken ct)
{
    object reader = await OpenAsync(path, TimeSpan.Zero, ct);
    FieldInfo processField = readerType.GetField("_process", BindingFlags.Instance | BindingFlags.NonPublic)!;
    int pid = ((Process)processField.GetValue(reader)!).Id;
    ((IDisposable)reader).Dispose();

    try
    {
        using var process = Process.GetProcessById(pid);
        if (!process.HasExited)
        {
            throw new InvalidOperationException("释放后 FFmpeg 仍在运行。");
        }
    }
    catch (ArgumentException)
    {
        // 进程已退出且记录被回收：符合预期
    }

    await Task.CompletedTask;
}

// ---------- 参考实现 ----------

async Task<byte[]> ReferenceHashAsync(string path, TimeSpan start, CancellationToken ct)
{
    using Process process = StartProcess(ffmpeg, DecoderArguments(path, start), redirectOutput: true);
    using CancellationTokenRegistration registration = ct.Register(() => Terminate(process));
    byte[] hash = await SHA256.HashDataAsync(process.StandardOutput.BaseStream, ct);
    await process.WaitForExitAsync(ct);
    if (process.ExitCode != 0)
    {
        throw new IOException("参考解码失败。");
    }

    return hash;
}

async Task GenerateAsync(string ffmpegPath, string path, string seconds, CancellationToken ct)
{
    using Process process = StartProcess(ffmpegPath,
        ["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-f", "lavfi",
            "-i", $"sine=frequency=437:sample_rate=44100:duration={seconds}", "-ac", "2", path]);
    using CancellationTokenRegistration registration = ct.Register(() => Terminate(process));
    await process.WaitForExitAsync(ct);
    if (process.ExitCode != 0)
    {
        throw new IOException("无法生成测试音频。");
    }
}

static Process StartProcess(string ffmpegPath, IEnumerable<string> arguments, bool redirectOutput = false)
{
    var info = new ProcessStartInfo(ffmpegPath)
    {
        UseShellExecute = false,
        CreateNoWindow = true,
        RedirectStandardOutput = redirectOutput,
    };
    foreach (string argument in arguments)
    {
        info.ArgumentList.Add(argument);
    }

    return Process.Start(info) ?? throw new IOException("FFmpeg 未能启动。");
}

static void Terminate(Process process)
{
    try
    {
        if (!process.HasExited)
        {
            process.Kill(entireProcessTree: true);
        }
    }
    catch (InvalidOperationException)
    {
        // 已退出
    }
}

// 只清理本测试自己建的临时目录
sealed class FixtureDirectory : IDisposable
{
    internal DirectoryInfo Directory { get; } = System.IO.Directory.CreateTempSubdirectory("celeste-stream-src-");

    public void Dispose()
    {
        string tempRoot = Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
        if (!string.Equals(Directory.Parent?.FullName, tempRoot, StringComparison.OrdinalIgnoreCase) ||
            !Directory.Name.StartsWith("celeste-stream-src-", StringComparison.Ordinal))
        {
            throw new IOException("意外的临时目录，拒绝删除。");
        }

        Directory.Delete(recursive: true);
    }
}
