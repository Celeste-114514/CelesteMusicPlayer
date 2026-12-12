using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// ECHO audio-host 的播放控制层（方案 A / 阶段 A2）。
    ///
    /// 把 <see cref="EchoHostTransport"/> 的原始 JSON-RPC 包成播放语义：
    /// 起播、拖动、暂停/恢复、停止、音量、时长与进度。宿主自己用 libav 解码，
    /// 所以这里**不需要** FFmpeg 转码，也不需要 <c>StreamingWaveReader</c>。
    ///
    /// 【进度换算】宿主推的 <c>audio.position.pos</c> 是**输出帧数**，
    /// 要除以输出采样率（<c>audio.openFile</c> 返回的 <c>sampleRate</c>）才是秒。
    ///
    /// 【健康指标】<c>audio.position.underrunCallbacks</c> 持续 &gt; 0 = 欠载（卡顿）。
    /// </summary>
    internal sealed class EchoHostPlayer : IDisposable
    {
        private readonly string _exePath;
        private readonly object _sync = new();
        private EchoHostTransport? _transport;
        private int _sampleRate;
        private double _durationSeconds;
        private double _positionSeconds;
        private long _underruns;
        private bool _disposed;

        /// <summary>播放进度变化（秒）。宿主约每 200ms 推一次。</summary>
        public event Action<double>? PositionChanged;

        /// <summary>自然播完。</summary>
        public event Action? Ended;

        /// <summary>宿主报错。</summary>
        public event Action<string>? ErrorOccurred;

        /// <summary>宿主进程断开（崩溃或被杀）。</summary>
        public event Action<string>? Disconnected;

        /// <summary>宿主日志行（排查用）。</summary>
        public event Action<string>? LogLine;

        internal EchoHostPlayer(string exePath)
        {
            _exePath = exePath;
        }

        /// <summary>当前播放时长（秒）；未起播为 0。</summary>
        public double DurationSeconds { get { lock (_sync) { return _durationSeconds; } } }

        /// <summary>当前播放位置（秒）。</summary>
        public double PositionSeconds { get { lock (_sync) { return _positionSeconds; } } }

        /// <summary>累计欠载次数（&gt;0 说明有卡顿）。</summary>
        public long Underruns => Interlocked.Read(ref _underruns);

        /// <summary>宿主是否在运行。</summary>
        public bool IsRunning => _transport?.IsRunning ?? false;

        /// <summary>确保宿主已启动并挂好事件。</summary>
        internal void EnsureStarted()
        {
            lock (_sync)
            {
                if (_disposed)
                {
                    throw new ObjectDisposedException(nameof(EchoHostPlayer));
                }

                if (_transport != null)
                {
                    return;
                }

                // ⚠ 必须用标准流 fd 0/1：Windows CRT 不会把继承管道变成 fd 3/4
                //   （详见 EchoHostTransport 类注释）。
                var transport = new EchoHostTransport(
                    _exePath,
                    "--defer-device-open --rpc-stdin-fd 0 --rpc-stdout-fd 1");

                transport.LogLine += line => LogLine?.Invoke(line);
                transport.Disconnected += reason => Disconnected?.Invoke(reason);
                transport.EventReceived += OnTransportEvent;
                transport.Start();
                _transport = transport;
            }
        }

        private void OnTransportEvent(string method, JsonElement payload)
        {
            // ⚠ 宿主的位置推送有**两种形态**（实测）：
            //   ① 带 method 的 audio.position；
            //   ② 不带 method 的裸对象，形如 {"pos":N,"bufferedFrames":N,"underrunCallbacks":N,...}
            //      （传输层把它归为 "__raw__"）。
            // 只认 ① 会导致「命令全成功但进度永远不动」——所以按"有没有 pos 字段"来判定。
            bool isPosition = method == "audio.position"
                || (payload.ValueKind == JsonValueKind.Object && payload.TryGetProperty("pos", out _));

            if (isPosition)
            {
                if (payload.TryGetProperty("pos", out JsonElement posEl) && posEl.TryGetDouble(out double frames))
                {
                    int rate;
                    lock (_sync) { rate = _sampleRate; }

                    double seconds = rate > 0 ? frames / rate : 0;
                    lock (_sync) { _positionSeconds = seconds; }

                    if (payload.TryGetProperty("underrunCallbacks", out JsonElement u) && u.TryGetInt64(out long under))
                    {
                        Interlocked.Exchange(ref _underruns, under);
                    }

                    PositionChanged?.Invoke(seconds);
                }

                return;
            }

            switch (method)
            {
                case "audio.ended":
                    Ended?.Invoke();
                    break;

                case "audio.error":
                {
                    string message = payload.TryGetProperty("message", out JsonElement m) && m.ValueKind == JsonValueKind.String
                        ? m.GetString() ?? "未知错误"
                        : payload.GetRawText();
                    ErrorOccurred?.Invoke(message);
                    break;
                }

                default:
                    // audio.firstPcm / audio.started / audio.levelMeter / audio.transitionCommitted / ready
                    break;
            }
        }

        /// <summary>
        /// 起播：<c>audio.openFile</c>。宿主自己 libav 解码，不等整首转码。
        /// </summary>
        /// <param name="path">音频文件绝对路径。</param>
        /// <param name="startSeconds">起始位置（CUE 分轨用）。</param>
        internal async Task<bool> OpenFileAsync(string path, double startSeconds = 0, CancellationToken cancellationToken = default)
        {
            EnsureStarted();
            EchoHostTransport transport = _transport ?? throw new InvalidOperationException("宿主未启动。");

            var parameters = new Dictionary<string, object?>
            {
                ["filePath"] = path,
                ["startSeconds"] = Math.Max(0, startSeconds),
            };

            JsonElement response = await transport.InvokeAsync("audio.openFile", parameters, 20000).ConfigureAwait(false);
            if (response.TryGetProperty("error", out JsonElement error))
            {
                ErrorOccurred?.Invoke("openFile 失败：" + error.GetRawText());
                return false;
            }

            if (!response.TryGetProperty("result", out JsonElement result) || result.ValueKind != JsonValueKind.Object)
            {
                return false;
            }

            lock (_sync)
            {
                _sampleRate = result.TryGetProperty("sampleRate", out JsonElement sr) && sr.TryGetInt32(out int rate) ? rate : 0;
                _durationSeconds = result.TryGetProperty("durationSeconds", out JsonElement d) && d.TryGetDouble(out double dur) ? dur : 0;
                _positionSeconds = Math.Max(0, startSeconds);
            }

            StartupLog.Write($"[ECHO宿主] 起播 {Path.GetFileName(path)} 时长={DurationSeconds:F1}s 输出率={_sampleRate}Hz");
            return true;
        }

        /// <summary>拖动到指定秒。</summary>
        internal async Task<bool> SeekAsync(double positionSeconds, CancellationToken cancellationToken = default)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            JsonElement response = await transport.InvokeAsync(
                "audio.seek",
                new Dictionary<string, object?> { ["positionSeconds"] = Math.Max(0, positionSeconds) },
                10000).ConfigureAwait(false);

            lock (_sync) { _positionSeconds = Math.Max(0, positionSeconds); }
            return !response.TryGetProperty("error", out _);
        }

        /// <summary>暂停。</summary>
        internal async Task<bool> PauseAsync()
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            JsonElement response = await transport.InvokeAsync("audio.pause", null, 5000).ConfigureAwait(false);
            return !response.TryGetProperty("error", out _);
        }

        /// <summary>恢复（与 <c>audio.play</c> 等价）。</summary>
        internal async Task<bool> ResumeAsync()
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            JsonElement response = await transport.InvokeAsync("audio.resume", null, 5000).ConfigureAwait(false);
            return !response.TryGetProperty("error", out _);
        }

        /// <summary>停止。</summary>
        internal async Task<bool> StopAsync()
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            JsonElement response = await transport.InvokeAsync("audio.stop", null, 5000).ConfigureAwait(false);
            lock (_sync) { _positionSeconds = 0; }
            return !response.TryGetProperty("error", out _);
        }

        /// <summary>音量 0..1（宿主自动夹紧）。</summary>
        internal async Task<bool> SetVolumeAsync(float volume)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            JsonElement response = await transport.InvokeAsync(
                "audio.setVolume",
                new Dictionary<string, object?> { ["volume"] = Math.Clamp(volume, 0f, 1f) },
                5000).ConfigureAwait(false);
            return !response.TryGetProperty("error", out _);
        }

        /// <summary>枚举输出设备。</summary>
        internal async Task<JsonElement> EnumerateDevicesAsync()
        {
            EnsureStarted();
            EchoHostTransport transport = _transport ?? throw new InvalidOperationException("宿主未启动。");
            return await transport.InvokeAsync("device.enumerate", null, 10000).ConfigureAwait(false);
        }

        /// <summary>切换输出模式：shared / exclusive / asio / system。⚠ 会真的切设备。</summary>
        internal async Task<bool> ConfigureDeviceAsync(string outputMode)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            JsonElement response = await transport.InvokeAsync(
                "device.configure",
                new Dictionary<string, object?> { ["outputMode"] = outputMode },
                15000).ConfigureAwait(false);
            return !response.TryGetProperty("error", out _);
        }

        public void Dispose()
        {
            EchoHostTransport? transport;
            lock (_sync)
            {
                if (_disposed)
                {
                    return;
                }

                _disposed = true;
                transport = _transport;
                _transport = null;
            }

            try { transport?.Dispose(); }
            catch (Exception caught) { StartupLog.WriteException("EchoHostPlayer.cs", caught); }
        }
    }
}
