using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using NAudio.Wave;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 流式 PCM 源（P1）：FFmpeg 管道 + 有界缓冲，**不等整首转成 WAV 就出声**。
    ///
    /// 【为什么是 WaveFileReader 的子类】
    /// 播放链路（SeamlessWaveProvider / HiFiOutputBackend）有 50 处直接依赖
    /// <see cref="WaveFileReader"/> 这个具体类型（Position / Length / CurrentTime / Read / Dispose）。
    /// NAudio 的 WaveFileReader 非 sealed，且 Read / Position / Length / WaveFormat / Dispose
    /// 全部可重写 —— 所以本类用「合成 WAV 头喂基类构造器 + 重写全部读取成员」的方式，
    /// 让上层**一行都不用改**就能把整轨 WAV 源换成流式源。
    /// 基类只负责解析头格式（我们合成的），真实数据一个字节都不走基类。
    ///
    /// 【语义承诺（上层依赖，必须保持）】
    /// - Read：阻塞语义同 WaveFileReader —— 读满 count 或源尽返回；**只有真到源尽才返回 0**。
    ///   数据暂时没到（欠载）时补静音并计数，绝不返回 0（否则会被当成"播完"而误切歌）。
    /// - Position / CurrentTime：可读可写；写 = 重开管道（-ss），不是随机访问。
    /// - Length / TotalTime：未到源尽时返回探测时长换算值；到源尽后收敛为真实总长，
    ///   保证上层 `Position >= Length - 8` 的"已读尽"判定在流式下同样成立。
    ///
    /// 【seek 的代价】管道不能随机定位，拖动进度 = 杀掉旧 FFmpeg + 带 -ss 重开 + 等首批数据。
    /// 这是流式的固有成本，AB 循环每次回绕也会走这条路。
    /// </summary>
    internal sealed class StreamingWaveReader : WaveFileReader
    {
        private readonly object _sync = new();
        private readonly string _ffmpeg;
        private readonly Func<TimeSpan, IEnumerable<string>> _argsFactory;
        private readonly int _blockBytes;
        private readonly long _probedLength;
        private readonly WaveFormat? _format;

        private Channel<byte[]>? _blocks;
        private Process? _process;
        private CancellationTokenSource? _shutdown;
        private Task? _pump;
        private byte[]? _current;
        private int _offset;
        private long _baseOffset;   // 当前管道起点（字节）
        private long _consumed;     // 本段管道已交给调用方的字节
        private bool _eof;
        private Exception? _error;
        private long _underruns;
        private long _startTimeouts;
        /// <summary>管道代数：每重开一次 +1。用来识别"已作废的旧管道"，
        /// 防止它的迟到失败/数据污染当前会话（借鉴 ECHO 的 generation 闸）。</summary>
        private long _generation;
        private bool _disposed;

        private StreamingWaveReader(
            string ffmpeg,
            Func<TimeSpan, IEnumerable<string>> argsFactory,
            WaveFormat format,
            long probedLength,
            int blockDurationMs)
            : base(CreateHeaderStream(format, probedLength))
        {
            _format = format;
            _ffmpeg = ffmpeg;
            _argsFactory = argsFactory;
            _probedLength = AlignDown(probedLength, format.BlockAlign);
            _blockBytes = Math.Max(format.BlockAlign, (int)AlignDown(format.AverageBytesPerSecond * blockDurationMs / 1000, format.BlockAlign));
        }

        /// <summary>
        /// 输出格式（与 FFmpeg 管道产出的原始 PCM 一致）。
        /// ⚠ 基类构造器解析头时就会读它，那时 _format 还没赋值 —— 此时必须回退给基类。
        /// </summary>
        public override WaveFormat WaveFormat => _format ?? base.WaveFormat;

        /// <summary>欠载次数（数据没跟上、补了静音）。诊断用，&gt;0 说明缓冲不够或解码跟不上。</summary>
        public long Underruns => Interlocked.Read(ref _underruns);

        /// <summary>起播预缓冲超时次数（攒不够也放行的次数）。诊断用，&gt;0 说明开头有欠载风险。</summary>
        public long StartTimeouts => Interlocked.Read(ref _startTimeouts);

        /// <summary>管道是否已读到源尽。</summary>
        public bool EndOfStream
        {
            get { lock (_sync) { return _eof && _current == null; } }
        }

        /// <summary>生产端（FFmpeg）失败原因；无错误时为 null。</summary>
        public Exception? Error
        {
            get { lock (_sync) { return _error; } }
        }

        /// <summary>当前管道起点对应的播放时间（秒）。诊断用。</summary>
        public double PipeStartSeconds
        {
            get { lock (_sync) { return BytesToSeconds(_baseOffset); } }
        }

        /// <summary>
        /// 打开流式源并等到首批 PCM 就绪。probedLength 必须是**探测到的总字节数**（时长 × 字节率）；
        /// 传 0 表示时长未知 —— 流式下无法给出 Length/已读尽判定，调用方应回退整轨 WAV 路径。
        /// </summary>
        internal static async Task<StreamingWaveReader> OpenAsync(
            string ffmpeg,
            Func<TimeSpan, IEnumerable<string>> argsFactory,
            WaveFormat format,
            long probedLength,
            TimeSpan start = default,
            int blockDurationMs = 40,
            int queuedBlocks = 12,
            int startBlocks = 5,
            int startTimeoutMs = 3000,
            CancellationToken cancellationToken = default)
        {
            ArgumentException.ThrowIfNullOrWhiteSpace(ffmpeg);
            ArgumentNullException.ThrowIfNull(argsFactory);
            ArgumentNullException.ThrowIfNull(format);
            if (probedLength <= 0)
            {
                throw new ArgumentOutOfRangeException(nameof(probedLength), "流式源需要已知的总长度；未知时请回退整轨 WAV 路径。");
            }

            if (format.BlockAlign <= 0)
            {
                throw new ArgumentException("WaveFormat.BlockAlign 必须为正。", nameof(format));
            }

            var reader = new StreamingWaveReader(ffmpeg, argsFactory, format, probedLength, blockDurationMs);
            try
            {
                await reader.StartPipeAsync(start, queuedBlocks, startBlocks, startTimeoutMs, cancellationToken).ConfigureAwait(false);
                return reader;
            }
            catch
            {
                reader.Dispose();
                throw;
            }
        }

        // ---------- 位置 / 长度 ----------

        /// <summary>当前读取位置（字节）。</summary>
        public override long Position
        {
            get
            {
                lock (_sync)
                {
                    return _baseOffset + _consumed;
                }
            }
            set
            {
                // ⚠ 基类构造器（WaveFileReader..ctor）内部就会写 Position，那时本类字段尚未初始化
                //   （_sync 还是 null）。这种调用必须原样交给基类处理，不能碰我们的状态。
                if (_sync == null)
                {
                    base.Position = value;
                    return;
                }

                long target = value < 0 ? 0 : value;
                int block = WaveFormat.BlockAlign;
                if (block > 0)
                {
                    target -= target % block; // 整帧对齐：DoP 标记 / 淡化都按帧算
                }

                lock (_sync)
                {
                    if (_disposed)
                    {
                        return;
                    }

                    if (target == _baseOffset + _consumed)
                    {
                        return; // 原地不动：不重开管道
                    }

                    // 管道不能随机定位：重开一段从 target 起的管道。
                    // 这里不等待首批数据（可能跑在 render 线程上）—— 没到之前 Read 补静音。
                    StopPipeUnsafe();
                    _baseOffset = target;
                    _consumed = 0;
                    _eof = false;
                    _error = null;
                    StartPipeUnsafe(TimeSpan.FromSeconds(BytesToSeconds(target)), queuedBlocks: 12, startBlocks: 0);
                }
            }
        }

        /// <summary>源总长（字节）。未到源尽时用探测值；到源尽后收敛为真实值。</summary>
        public override long Length
        {
            get
            {
                // 基类构造期会读 Length：此时 _sync 尚未就绪，交给基类
                if (_sync == null)
                {
                    return base.Length;
                }

                lock (_sync)
                {
                    long produced = _baseOffset + _consumed;
                    // 到源尽才信真实长度；之前用探测值，但绝不让 Position 超过 Length
                    // （否则上层"已读尽"判定会提前触发 → 误判播完 / 误切歌）。
                    return _eof ? produced : Math.Max(_probedLength, produced);
                }
            }
        }

        /// <summary>是否还有数据可读（NAudio 某些输出器会问）。</summary>
        public override bool HasData(int count)
        {
            if (_sync == null)
            {
                return base.HasData(count);
            }

            lock (_sync)
            {
                return !_eof || _current != null;
            }
        }

        // ---------- 读取 ----------

        /// <summary>
        /// 读 PCM。语义对齐 WaveFileReader：读满返回 count；**只有源真到头才返回短读/0**。
        /// 数据暂时没到时补静音（欠载），绝不返回 0 —— 返回 0 会被上层当成"当前曲读尽"而切歌。
        /// </summary>
        public override int Read(byte[] buffer, int offset, int count)
        {
            if (buffer == null)
            {
                throw new ArgumentNullException(nameof(buffer));
            }

            int filled = ReadAvailable(buffer, offset, count);
            if (filled == count)
            {
                return filled;
            }

            lock (_sync)
            {
                if (_eof)
                {
                    return filled; // 真到头了：短读/0 就是结束信号
                }
            }

            // 欠载：补静音，保持时间轴不塌（render 线程绝不阻塞等 FFmpeg）
            Array.Clear(buffer, offset + filled, count - filled);
            Interlocked.Increment(ref _underruns);
            return count;
        }

        /// <summary>只取已经到货的数据，不补静音。返回实际字节数（0 = 暂时没有或已到头）。</summary>
        internal int ReadAvailable(byte[] buffer, int offset, int count)
        {
            int copied = 0;
            lock (_sync)
            {
                while (copied < count)
                {
                    if (_current == null)
                    {
                        if (_blocks == null || !_blocks.Reader.TryRead(out byte[]? next))
                        {
                            break;
                        }

                        _current = next;
                        _offset = 0;
                    }

                    int length = Math.Min(count - copied, _current.Length - _offset);
                    Buffer.BlockCopy(_current, _offset, buffer, offset + copied, length);
                    copied += length;
                    _offset += length;
                    _consumed += length;
                    if (_offset == _current.Length)
                    {
                        _current = null;
                        _offset = 0;
                    }
                }

                if (copied == 0 && _blocks != null && _blocks.Reader.Completion.IsCompleted)
                {
                    _eof = true; // 管道读尽且缓冲已空
                }

                return copied;
            }
        }

        // ---------- 管道生命周期 ----------

        private async Task StartPipeAsync(TimeSpan start, int queuedBlocks, int startBlocks, int startTimeoutMs, CancellationToken cancellationToken)
        {
            TaskCompletionSource? ready = null;
            lock (_sync)
            {
                if (_disposed)
                {
                    throw new ObjectDisposedException(nameof(StreamingWaveReader));
                }

                ready = StartPipeUnsafe(start, queuedBlocks, startBlocks);
            }

            if (startBlocks <= 0)
            {
                return;
            }

            // 预缓冲 + 超时放行（借鉴 ECHO PcmRingAudioSource::shouldHoldForStartupPrebuffer）：
            // 攒够 startBlocks 就立刻起播；攒不够也**不卡死**——超时后照样放行，
            // 缺口由 Read 的欠载补静音兜底并计数。
            // 旧写法是硬超时抛异常：慢盘/高规格源会直接起播失败，而 ECHO 的做法是
            // "宁可开头略有欠载，也绝不让起播卡住"。真失败（FFmpeg 退出码非 0 /
            // 区间内无音频）仍由 ready 的异常上抛，不会被这里吞掉。
            using CancellationTokenRegistration registration = cancellationToken.Register(() => ready.TrySetCanceled(cancellationToken));
            try
            {
                await ready.Task.WaitAsync(TimeSpan.FromMilliseconds(startTimeoutMs), cancellationToken).ConfigureAwait(false);
            }
            catch (TimeoutException)
            {
                Interlocked.Increment(ref _startTimeouts);
                StartupLog.Write("[流式] 起播预缓冲超时（" + startTimeoutMs + "ms），先放行，缺口走欠载补静音");
            }
        }

        /// <summary>启动一段新管道。调用方须持 _sync。返回"首批就绪"信号（startBlocks≤0 时不置位）。</summary>
        private TaskCompletionSource? StartPipeUnsafe(TimeSpan start, int queuedBlocks, int startBlocks)
        {
            var channel = Channel.CreateBounded<byte[]>(new BoundedChannelOptions(queuedBlocks)
            {
                SingleReader = true,
                SingleWriter = true,
            });
            var shutdown = new CancellationTokenSource();
            var info = new ProcessStartInfo(_ffmpeg)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            foreach (string arg in _argsFactory(start))
            {
                info.ArgumentList.Add(arg);
            }

            Process process = Process.Start(info) ?? throw new IOException("FFmpeg 未能启动。");
            try
            {
                // 解码很吃 CPU；降优先级，避免抢独占渲染线程（与整轨转码同一口径）
                process.PriorityClass = ProcessPriorityClass.BelowNormal;
            }
            catch (Exception caught) { StartupLog.WriteException("StreamingWaveReader.cs", caught); }

            TaskCompletionSource? ready = startBlocks > 0
                ? new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously)
                : null;

            _blocks = channel;
            _process = process;
            _shutdown = shutdown;
            _current = null;
            _offset = 0;
            _generation++; // 新管道 = 新一代：此前所有 pump 的迟到结果一律作废
            _pump = PumpAsync(process, channel.Writer, shutdown.Token, ready, startBlocks);

            // 生产端失败不能只在没人看的地方炸：挂上续延，把原因落到 _error。
            // ⚠ generation 闸（借鉴 ECHO CachePcmProducer 的 operationId+generation 双闸）：
            //   seek/切歌会重开管道，旧管道的 pump 此时才失败的话，绝不能把错误算到新会话头上
            //   （否则用户拖一下进度，就看到上一段管道早已无关的报错 / 误判起播失败）。
            long pumpGeneration = _generation;
            _ = _pump.ContinueWith(t =>
            {
                if (!t.IsFaulted)
                {
                    return;
                }

                lock (_sync)
                {
                    if (pumpGeneration != _generation)
                    {
                        return; // 旧管道：已经与当前会话无关，丢弃
                    }

                    _error ??= t.Exception?.GetBaseException();
                }

                StartupLog.Write("[流式] 生产端异常：" + (t.Exception?.GetBaseException().Message ?? "未知"));
            }, TaskScheduler.Default);

            return ready;
        }

        /// <summary>停掉当前管道（杀 FFmpeg + 结束通道）。调用方须持 _sync。</summary>
        private void StopPipeUnsafe()
        {
            CancellationTokenSource? shutdown = _shutdown;
            Process? process = _process;
            Channel<byte[], byte[]>? blocks = _blocks;
            _shutdown = null;
            _process = null;
            _blocks = null;
            _pump = null;
            _generation++; // 作废当前管道：它此后的任何迟到结果都不再属于本会话

            try { shutdown?.Cancel(); } catch (Exception caught) { StartupLog.WriteException("StreamingWaveReader.cs", caught); }
            try
            {
                if (process != null && !process.HasExited)
                {
                    process.Kill(entireProcessTree: true);
                }
            }
            catch (Exception caught) { StartupLog.WriteException("StreamingWaveReader.cs", caught); }

            try { blocks?.Writer.TryComplete(); } catch (Exception caught) { StartupLog.WriteException("StreamingWaveReader.cs", caught); }
            try { process?.Dispose(); } catch (Exception caught) { StartupLog.WriteException("StreamingWaveReader.cs", caught); }
            try { shutdown?.Dispose(); } catch (Exception caught) { StartupLog.WriteException("StreamingWaveReader.cs", caught); }
        }

        private async Task PumpAsync(
            Process process,
            ChannelWriter<byte[]> writer,
            CancellationToken cancellationToken,
            TaskCompletionSource? ready,
            int startBlocks)
        {
            Task<string> diagnostic = process.StandardError.ReadToEndAsync();
            int blocks = 0;
            try
            {
                Stream stdout = process.StandardOutput.BaseStream;
                while (await writer.WaitToWriteAsync(cancellationToken).ConfigureAwait(false))
                {
                    var data = new byte[_blockBytes];
                    int count = await stdout.ReadAtLeastAsync(data, _blockBytes, false, cancellationToken).ConfigureAwait(false);
                    if (count == 0)
                    {
                        break;
                    }

                    int blockAlign = WaveFormat.BlockAlign;
                    if (blockAlign > 0 && count % blockAlign != 0)
                    {
                        throw new IOException("FFmpeg 在不完整的 PCM 帧上结束了输出。");
                    }

                    if (count != _blockBytes)
                    {
                        Array.Resize(ref data, count);
                    }

                    await writer.WriteAsync(data, cancellationToken).ConfigureAwait(false);
                    if (ready != null && ++blocks == startBlocks)
                    {
                        ready.TrySetResult();
                    }
                }

                await process.WaitForExitAsync(cancellationToken).ConfigureAwait(false);
                string error = await diagnostic.ConfigureAwait(false);
                if (process.ExitCode != 0)
                {
                    throw new IOException($"FFmpeg 退出码 {_process?.ExitCode ?? process.ExitCode}。{error.Trim()}");
                }

                if (blocks == 0 && ready != null)
                {
                    throw new EndOfStreamException("请求的区间内没有音频数据。");
                }

                ready?.TrySetResult();
            }
            catch (OperationCanceledException)
            {
                ready?.TrySetCanceled();
                throw;
            }
            catch (Exception error)
            {
                ready?.TrySetException(error);
                throw;
            }
            finally
            {
                writer.TryComplete();
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                lock (_sync)
                {
                    if (_disposed)
                    {
                        return;
                    }

                    _disposed = true;
                    StopPipeUnsafe();
                    _current = null;
                    _eof = true;
                }
            }

            base.Dispose(disposing);
        }

        // ---------- 工具 ----------

        private double BytesToSeconds(long bytes)
        {
            int rate = WaveFormat.AverageBytesPerSecond;
            return rate > 0 ? (double)bytes / rate : 0;
        }

        private static long AlignDown(long value, int align)
            => align > 0 ? value - (value % align) : value;

        /// <summary>
        /// 合成一个只含头的 WAV 流喂给基类构造器。基类只用它解析格式，
        /// 真实数据一个字节都不走基类（Read/Position/Length 全部被重写）。
        /// data 长度字段按 int32 上限夹紧 —— 超长 PCM 用我们重写的 Length，不依赖头里的值。
        /// </summary>
        private static MemoryStream CreateHeaderStream(WaveFormat format, long dataBytes)
        {
            int blockAlign = format.BlockAlign > 0 ? format.BlockAlign : format.BitsPerSample / 8 * format.Channels;
            long clamped = Math.Clamp(dataBytes, 0, int.MaxValue - 64);
            var stream = new MemoryStream();
            var writer = new BinaryWriter(stream, Encoding.ASCII, leaveOpen: true);

            short formatTag = format.Encoding == WaveFormatEncoding.IeeeFloat ? (short)3 : (short)1;
            writer.Write(Encoding.ASCII.GetBytes("RIFF"));
            writer.Write((int)Math.Clamp(36 + clamped, 0, int.MaxValue));
            writer.Write(Encoding.ASCII.GetBytes("WAVE"));
            writer.Write(Encoding.ASCII.GetBytes("fmt "));
            writer.Write(16);
            writer.Write(formatTag);
            writer.Write((short)format.Channels);
            writer.Write(format.SampleRate);
            writer.Write(format.SampleRate * blockAlign);
            writer.Write((short)blockAlign);
            writer.Write((short)format.BitsPerSample);
            writer.Write(Encoding.ASCII.GetBytes("data"));
            writer.Write((int)clamped);
            writer.Flush();
            stream.Position = 0;
            return stream;
        }
    }
}
