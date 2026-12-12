using System.Diagnostics;
using System.Globalization;
using System.Threading.Channels;
using NAudio.Wave;

namespace StreamingPlaybackProbe;

// One producer decodes PCM. One output consumer reads without waiting for disk or FFmpeg.
internal sealed class FfmpegPcmStream : IWaveProvider, IAsyncDisposable
{
    private const int BlockDurationMs = 40;
    private const int QueuedBlocks = 12;
    private const int StartBlocks = 5;
    private readonly Channel<byte[]> _blocks = Channel.CreateBounded<byte[]>(
        new BoundedChannelOptions(QueuedBlocks) { SingleReader = true, SingleWriter = true });
    private readonly TaskCompletionSource _ready = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private readonly CancellationTokenSource _shutdown = new();
    private readonly Process _process;
    private byte[]? _current;
    private int _offset;
    private long _underruns;

    private FfmpegPcmStream(Process process)
    {
        _process = process;
        Completion = FillAsync();
    }

    public WaveFormat WaveFormat { get; } = WaveFormat.CreateIeeeFloatWaveFormat(48000, 2);
    public Task Completion { get; }
    public long Underruns => Interlocked.Read(ref _underruns);
    public bool EndOfStream => _current == null && _blocks.Reader.Completion.IsCompleted;
    public int ProcessId => _process.Id;
    public int BufferedBlocks => _blocks.Reader.Count;

    internal static IEnumerable<string> DecoderArguments(string path, TimeSpan start)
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
        foreach (string arg in new[] { "-map", "0:a:0", "-vn", "-c:a", "pcm_f32le", "-ar", "48000", "-ac", "2", "-f", "f32le", "pipe:1" })
            yield return arg;
    }

    public static async Task<FfmpegPcmStream> OpenAsync(
        string ffmpeg, string path, TimeSpan start, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        ArgumentOutOfRangeException.ThrowIfLessThan(start, TimeSpan.Zero);
        var info = new ProcessStartInfo(ffmpeg)
        {
            UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true
        };
        foreach (string arg in DecoderArguments(path, start)) info.ArgumentList.Add(arg);
        var source = new FfmpegPcmStream(Process.Start(info) ?? throw new IOException("FFmpeg did not start."));
        try
        {
            await source._ready.Task.WaitAsync(TimeSpan.FromSeconds(5), cancellationToken).ConfigureAwait(false);
            return source;
        }
        catch
        {
            await source.DisposeAsync().ConfigureAwait(false);
            throw;
        }
    }

    private async Task FillAsync()
    {
        var cancellationToken = _shutdown.Token;
        Task<string> diagnostic = _process.StandardError.ReadToEndAsync();
        try
        {
            int blocks = 0;
            int blockBytes = WaveFormat.AverageBytesPerSecond * BlockDurationMs / 1000;
            Stream stdout = _process.StandardOutput.BaseStream;
            while (await _blocks.Writer.WaitToWriteAsync(cancellationToken).ConfigureAwait(false))
            {
                var data = new byte[blockBytes];
                int count = await stdout.ReadAtLeastAsync(data, blockBytes, false, cancellationToken).ConfigureAwait(false);
                if (count == 0) break;
                if (count % WaveFormat.BlockAlign != 0) throw new IOException("FFmpeg ended on an incomplete PCM frame.");
                if (count != blockBytes) Array.Resize(ref data, count);
                await _blocks.Writer.WriteAsync(data, cancellationToken).ConfigureAwait(false);
                if (++blocks == StartBlocks) _ready.TrySetResult();
            }
            await _process.WaitForExitAsync(cancellationToken).ConfigureAwait(false);
            string error = await diagnostic.ConfigureAwait(false);
            if (_process.ExitCode != 0) throw new IOException($"FFmpeg exited with {_process.ExitCode}. {error.Trim()}");
            if (blocks == 0) throw new EndOfStreamException("The requested range contains no audio.");
            _ready.TrySetResult();
        }
        catch (Exception error)
        {
            _ready.TrySetException(error);
            throw;
        }
        finally { _blocks.Writer.TryComplete(); }
    }

    internal int ReadAvailable(byte[] buffer, int offset, int count)
    {
        int copied = 0;
        while (copied < count)
        {
            if (_current == null && !_blocks.Reader.TryRead(out _current)) break;
            int length = Math.Min(count - copied, _current!.Length - _offset);
            Buffer.BlockCopy(_current, _offset, buffer, offset + copied, length);
            copied += length;
            _offset += length;
            if (_offset != _current.Length) continue;
            _current = null;
            _offset = 0;
        }
        return copied;
    }

    public int Read(byte[] buffer, int offset, int count)
    {
        int filled = ReadAvailable(buffer, offset, count);
        if (filled == count || EndOfStream) return filled;
        Array.Clear(buffer, offset + filled, count - filled);
        Interlocked.Increment(ref _underruns);
        return count;
    }

    public async ValueTask DisposeAsync()
    {
        _shutdown.Cancel();
        try
        {
            try { if (!_process.HasExited) _process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { /* FFmpeg exited between HasExited and Kill. */ }
            try { await Completion.ConfigureAwait(false); }
            catch when (_shutdown.IsCancellationRequested) { /* Completion is observed by the owner during playback. */ }
            await _process.WaitForExitAsync().ConfigureAwait(false);
        }
        finally
        {
            _process.Dispose();
            _shutdown.Dispose();
        }
    }
}
