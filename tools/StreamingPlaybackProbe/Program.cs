using System.Diagnostics;
using System.Globalization;
using System.Security.Cryptography;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace StreamingPlaybackProbe;

internal static class Program
{
    private static async Task<int> Main(string[] args)
    {
        if (args.Length is < 1 or > 3 || !File.Exists(args[0]))
        {
            Console.Error.WriteLine("Usage: StreamingPlaybackProbe <ffmpeg.exe> [audio-file [start-seconds]]");
            return 2;
        }

        try
        {
            string ffmpeg = Path.GetFullPath(args[0]);
            if (args.Length == 1)
                await SelfTestAsync(ffmpeg);
            else
                await ListenAsync(ffmpeg, Path.GetFullPath(args[1]),
                    args.Length == 3 ? TimeSpan.FromSeconds(double.Parse(args[2], CultureInfo.InvariantCulture)) : TimeSpan.Zero);
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error.Message);
            return 1;
        }
    }

    private static async Task ListenAsync(string ffmpeg, string path, TimeSpan start)
    {
        using var userCancellation = new CancellationTokenSource();
        Console.CancelKeyPress += (_, e) => { e.Cancel = true; userCancellation.Cancel(); };
        var timer = Stopwatch.StartNew();
        await using var stream = await FfmpegPcmStream.OpenAsync(ffmpeg, path, start, userCancellation.Token);
        Console.WriteLine($"First PCM ready in {timer.ElapsedMilliseconds} ms.");
        using var output = new WasapiOut(AudioClientShareMode.Shared, 100);
        var stopped = new TaskCompletionSource<StoppedEventArgs>(TaskCreationOptions.RunContinuationsAsynchronously);
        output.PlaybackStopped += (_, e) => stopped.TrySetResult(e);
        output.Init(stream);
        output.Play();
        Console.WriteLine($"WASAPI Play returned in {timer.ElapsedMilliseconds} ms.");
        try
        {
            var result = await stopped.Task.WaitAsync(userCancellation.Token);
            if (result.Exception != null) throw result.Exception;
            await stream.Completion;
        }
        catch (OperationCanceledException) when (userCancellation.IsCancellationRequested) { output.Stop(); }
        Console.WriteLine($"Output requests with underruns: {stream.Underruns}");
    }

    private static async Task SelfTestAsync(string ffmpeg)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(40));
        var cancellationToken = timeout.Token;
        using var temp = new FixtureDirectory();
        string longTrack = Path.Combine(temp.Directory.FullName, "full track.m4a");
        string shortTrack = Path.Combine(temp.Directory.FullName, "short.flac");
        await GenerateAsync(ffmpeg, longTrack, "4", cancellationToken);
        await GenerateAsync(ffmpeg, shortTrack, "0.07", cancellationToken);

        await VerifyStreamAsync(ffmpeg, longTrack, TimeSpan.Zero, cancellationToken);
        await VerifyStreamAsync(ffmpeg, longTrack, TimeSpan.FromSeconds(2), cancellationToken);
        await VerifyStreamAsync(ffmpeg, shortTrack, TimeSpan.Zero, cancellationToken);
        await VerifyBoundedCancellationAsync(ffmpeg, longTrack, cancellationToken);
        try
        {
            await using var bad = await FfmpegPcmStream.OpenAsync(ffmpeg, shortTrack + ".missing", TimeSpan.Zero, cancellationToken);
            throw new InvalidOperationException("Missing input unexpectedly opened.");
        }
        catch (IOException error) when (error.Message.Contains("FFmpeg exited", StringComparison.Ordinal)) { }

        Console.WriteLine("Passed: complete PCM, starting from a seek target, short-track EOF, bounded backpressure, stop, invalid input.");
    }

    private static async Task VerifyStreamAsync(string ffmpeg, string path, TimeSpan start, CancellationToken cancellationToken)
    {
        byte[] expected = await ReferenceHashAsync(ffmpeg, path, start, cancellationToken);
        await using var stream = await FfmpegPcmStream.OpenAsync(ffmpeg, path, start, cancellationToken);
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[8192];
        while (!stream.EndOfStream)
        {
            cancellationToken.ThrowIfCancellationRequested();
            int count = stream.ReadAvailable(buffer, 0, buffer.Length);
            if (count > 0) hash.AppendData(buffer, 0, count);
            else await Task.Delay(1, cancellationToken);
        }
        await stream.Completion;
        if (!hash.GetHashAndReset().SequenceEqual(expected))
            throw new InvalidOperationException("Buffered PCM does not match the reference decoder output.");
        if (stream.Read(buffer, 0, buffer.Length) != 0)
            throw new InvalidOperationException("A drained stream must return EOF.");
    }

    private static async Task VerifyBoundedCancellationAsync(string ffmpeg, string path, CancellationToken cancellationToken)
    {
        var stream = await FfmpegPcmStream.OpenAsync(ffmpeg, path, TimeSpan.Zero, cancellationToken);
        int pid = stream.ProcessId;
        try
        {
            while (stream.BufferedBlocks < 12) await Task.Delay(5, cancellationToken);
            if (stream.Completion.IsCompleted)
                throw new InvalidOperationException("The producer should wait when the playback buffer fills.");
        }
        finally { await stream.DisposeAsync(); }
        if (!stream.Completion.IsCompleted)
            throw new InvalidOperationException("The producer still runs after disposal.");
        try
        {
            using var process = Process.GetProcessById(pid);
            if (!process.HasExited) throw new InvalidOperationException("FFmpeg still runs after disposal.");
        }
        catch (ArgumentException) { /* An exited process may no longer have a process record. */ }
    }

    private static async Task<byte[]> ReferenceHashAsync(
        string ffmpeg, string path, TimeSpan start, CancellationToken cancellationToken)
    {
        using var process = StartProcess(ffmpeg, FfmpegPcmStream.DecoderArguments(path, start), redirectOutput: true);
        using var cancel = cancellationToken.Register(() => Terminate(process));
        byte[] hash = await SHA256.HashDataAsync(process.StandardOutput.BaseStream, cancellationToken);
        await process.WaitForExitAsync(cancellationToken);
        if (process.ExitCode != 0) throw new IOException("Reference decoder failed.");
        return hash;
    }

    private static async Task GenerateAsync(string ffmpeg, string path, string seconds, CancellationToken cancellationToken)
    {
        using var process = StartProcess(ffmpeg,
            ["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-f", "lavfi",
                "-i", $"sine=frequency=437:sample_rate=44100:duration={seconds}", "-ac", "2", path]);
        using var cancel = cancellationToken.Register(() => Terminate(process));
        await process.WaitForExitAsync(cancellationToken);
        if (process.ExitCode != 0) throw new IOException("Could not generate the audio fixture.");
    }

    private static Process StartProcess(string ffmpeg, IEnumerable<string> arguments, bool redirectOutput = false)
    {
        var info = new ProcessStartInfo(ffmpeg)
        {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = redirectOutput
        };
        foreach (string argument in arguments) info.ArgumentList.Add(argument);
        return Process.Start(info) ?? throw new IOException("FFmpeg did not start.");
    }

    private static void Terminate(Process process)
    {
        try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
        catch (InvalidOperationException) { /* FFmpeg already exited. */ }
    }

    // Limit cleanup to the unique directory created for generated fixtures.
    private sealed class FixtureDirectory : IDisposable
    {
        internal DirectoryInfo Directory { get; } = System.IO.Directory.CreateTempSubdirectory("celeste-stream-");
        public void Dispose()
        {
            string tempRoot = Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
            if (!string.Equals(Directory.Parent?.FullName, tempRoot, StringComparison.OrdinalIgnoreCase) ||
                !Directory.Name.StartsWith("celeste-stream-", StringComparison.Ordinal))
                throw new IOException("Unexpected fixture directory.");
            Directory.Delete(recursive: true);
        }
    }
}
