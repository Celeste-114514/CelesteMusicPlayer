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
    /// <c>audio.position.framesPlayed</c> 从本次起播或定位的起点计数。
    /// 曲内进度为起点加上帧数除以输出采样率。
    ///
    /// 【健康指标】<c>audio.position.underrunCallbacks</c> 持续 &gt; 0 = 欠载（卡顿）。
    /// </summary>
    internal sealed class EchoHostPlayer : IDisposable
    {
        private readonly string _exePath;
        private readonly object _sync = new();
        private EchoHostTransport? _transport;
        private int _sampleRate;
        private long _operationId;
        private double _positionBaseSeconds;
        private double _durationSeconds;
        private double _positionSeconds;
        private long _underruns;
        private int _irTapCount;
        private int _irLatencySamples;
        private bool _irClippingRisk;
        private bool _disposed;

        /// <summary>播放进度变化（秒）。宿主约每 200ms 推一次。</summary>
        public event Action<double>? PositionChanged;

        /// <summary>自然播完。</summary>
        public event Action? Ended;

        /// <summary>无缝续接到下一首（参数：下一首文件路径，下一首时长秒数）。</summary>
        public event Action<string, double>? GaplessTrackChanged;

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

        internal int SampleRate { get { lock (_sync) { return _sampleRate; } } }
        internal int IrTapCount { get { lock (_sync) { return _irTapCount; } } }
        internal int IrLatencySamples { get { lock (_sync) { return _irLatencySamples; } } }
        internal bool IrClippingRisk { get { lock (_sync) { return _irClippingRisk; } } }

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
                try
                {
                    transport.Start();
                    _transport = transport;
                }
                catch
                {
                    transport.Dispose();
                    throw;
                }
            }
        }

        private void OnTransportEvent(string method, JsonElement payload)
        {
            if (payload.ValueKind != JsonValueKind.Object) return;

            // With RPC on fd 1, the host's stdout telemetry arrives on the same
            // pipe. Use it for underruns only; it has no operationId.
            if (method == "__raw__")
            {
                if (payload.TryGetProperty("underrunCallbacks", out var counter)
                    && counter.TryGetInt64(out long value))
                {
                    Interlocked.Exchange(ref _underruns, value);
                }
                return;
            }

            if (!TryReadOperationId(payload, out long operationId)) return;
            switch (method)
            {
                case "audio.position":
                    if (!payload.TryGetProperty("framesPlayed", out var frames) || !frames.TryGetInt64(out long count))
                        return;
                    double seconds;
                    lock (_sync)
                    {
                        if (operationId != _operationId || _sampleRate <= 0) return;
                        seconds = _positionBaseSeconds + count / (double)_sampleRate;
                        _positionSeconds = seconds;
                    }
                    PositionChanged?.Invoke(seconds);
                    break;

                case "audio.ended":
                    if (payload.TryGetProperty("gaplessAdvance", out var gaplessFlag)
                        && gaplessFlag.ValueKind == JsonValueKind.True)
                    {
                        string nextPath = payload.TryGetProperty("nextFilePath", out var np) && np.ValueKind == JsonValueKind.String
                            ? np.GetString() ?? string.Empty : string.Empty;
                        double nextDuration = payload.TryGetProperty("nextDurationSeconds", out var nd) && nd.TryGetDouble(out double d) && double.IsFinite(d) && d > 0
                            ? d : 0;
                        int nextRate = payload.TryGetProperty("nextSampleRate", out var nsr) && nsr.TryGetInt32(out int sr) && sr > 0
                            ? sr : 0;
                        lock (_sync)
                        {
                            if (operationId <= _operationId) return;
                            _operationId = operationId;
                            if (nextRate > 0) _sampleRate = nextRate;
                            if (nextDuration > 0) _durationSeconds = nextDuration;
                            _positionBaseSeconds = 0;
                            _positionSeconds = 0;
                        }
                        StartupLog.Write($"[ECHO宿主] 无缝切到下一首 {Path.GetFileName(nextPath)} 时长={nextDuration:F1}s");
                        GaplessTrackChanged?.Invoke(nextPath, nextDuration);
                        break;
                    }
                    lock (_sync)
                    {
                        if (operationId != _operationId) return;
                        _operationId = 0;
                    }
                    Ended?.Invoke();
                    break;

                case "audio.error":
                    lock (_sync)
                    {
                        if (operationId != _operationId) return;
                    }
                    string message = payload.TryGetProperty("message", out var error) && error.ValueKind == JsonValueKind.String
                        ? error.GetString() ?? "未知错误"
                        : payload.GetRawText();
                    ErrorOccurred?.Invoke(message);
                    break;
            }
        }

        private static bool TryReadOperationId(JsonElement payload, out long operationId)
        {
            operationId = 0;
            return payload.ValueKind == JsonValueKind.Object
                && payload.TryGetProperty("operationId", out var value)
                && value.ValueKind == JsonValueKind.Number
                && value.TryGetInt64(out operationId) && operationId > 0;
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

            // In deferred mode audio.openFile starts decoding. audio.sessionBegin opens the output
            // device and starts a fresh native session, as in ECHO's DaemonAudioBackend.
            cancellationToken.ThrowIfCancellationRequested();
            lock (_sync) { _operationId = 0; }
            Interlocked.Exchange(ref _underruns, 0);
            JsonElement session = await transport.InvokeAsync("audio.sessionBegin", new { }, 15000).ConfigureAwait(false);
            if (!session.TryGetProperty("result", out var sessionResult)
                || sessionResult.ValueKind != JsonValueKind.Object
                || !sessionResult.TryGetProperty("accepted", out var accepted)
                || accepted.ValueKind != JsonValueKind.True
                || !sessionResult.TryGetProperty("sessionId", out var sessionId)
                || !sessionId.TryGetInt64(out var generation)
                || generation <= 0)
            {
                ErrorOccurred?.Invoke("audio.sessionBegin 失败：" + session.GetRawText());
                return false;
            }

            var parameters = new Dictionary<string, object?>
            {
                ["filePath"] = path,
                ["startSeconds"] = Math.Max(0, startSeconds),
            };
            if (sessionResult.TryGetProperty("ready", out var ready) && ready.ValueKind == JsonValueKind.Object
                && ready.TryGetProperty("sampleRate", out var sampleRate) && sampleRate.TryGetInt32(out int actualRate)
                && actualRate > 0)
            {
                parameters["sampleRate"] = actualRate;
            }

            JsonElement response = await transport.InvokeAsync("audio.openFile", parameters, 20000).ConfigureAwait(false);
            if (response.TryGetProperty("error", out JsonElement error))
            {
                ErrorOccurred?.Invoke("openFile 失败：" + error.GetRawText());
                return false;
            }

            if (!response.TryGetProperty("result", out JsonElement result)
                || !TryReadOperationId(result, out long operationId)
                || !result.TryGetProperty("sampleRate", out var sr) || !sr.TryGetInt32(out int rate) || rate <= 0)
            {
                return false;
            }

            lock (_sync)
            {
                _operationId = operationId;
                _sampleRate = rate;
                _durationSeconds = result.TryGetProperty("durationSeconds", out JsonElement d) && d.TryGetDouble(out double dur) ? dur : 0;
                _positionBaseSeconds = result.TryGetProperty("startSeconds", out var start) && start.TryGetDouble(out double normalizedStart)
                    ? normalizedStart : Math.Max(0, startSeconds);
                _positionSeconds = _positionBaseSeconds;
            }

            StartupLog.Write($"[ECHO宿主] 起播 {Path.GetFileName(path)} 时长={DurationSeconds:F1}s 输出率={_sampleRate}Hz");
            return true;
        }

        /// <summary>预解码并挂载下一首到 ECHO 无缝缓冲（同会话零缝隙续接）。</summary>
        internal async Task<bool> PrepareGaplessAsync(string nextFilePath, CancellationToken cancellationToken = default)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null || string.IsNullOrWhiteSpace(nextFilePath) || !File.Exists(nextFilePath))
            {
                return false;
            }

            cancellationToken.ThrowIfCancellationRequested();
            var parameters = new Dictionary<string, object?>
            {
                ["filePath"] = nextFilePath,
                ["sampleRate"] = 0
            };
            JsonElement response = await transport.InvokeAsync("audio.gaplessPrepare", parameters, 15000).ConfigureAwait(false);
            if (response.TryGetProperty("error", out var err))
            {
                string msg = "[ECHO宿主] gaplessPrepare 失败：" + err.GetRawText();
                StartupLog.Write(msg);
                LogLine?.Invoke(msg);
                return false;
            }
            bool ok = response.TryGetProperty("result", out var result)
                && result.ValueKind == JsonValueKind.Object
                && result.TryGetProperty("prepared", out var prepared)
                && prepared.ValueKind == JsonValueKind.True;
            if (!ok)
            {
                LogLine?.Invoke("[ECHO宿主] gaplessPrepare 响应异常：" + response.GetRawText());
            }
            return ok;
        }

        /// <summary>拖动到指定秒。</summary>
        internal async Task<bool> SeekAsync(double positionSeconds, CancellationToken cancellationToken = default)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            cancellationToken.ThrowIfCancellationRequested();
            var target = Math.Max(0, positionSeconds);
            JsonElement response = await transport.InvokeAsync(
                "audio.seek",
                new Dictionary<string, object?> { ["positionSeconds"] = target },
                10000).ConfigureAwait(false);
            if (!response.TryGetProperty("result", out var result) || !TryReadOperationId(result, out long operationId))
                return false;

            lock (_sync)
            {
                _operationId = operationId;
                _positionBaseSeconds = target;
                _positionSeconds = target;
            }
            return true;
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
            return response.TryGetProperty("result", out var result) && result.ValueKind == JsonValueKind.True;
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
            return response.TryGetProperty("result", out var result) && result.ValueKind == JsonValueKind.True;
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
            if (!response.TryGetProperty("result", out var result) || !TryReadOperationId(result, out _))
                return false;
            lock (_sync)
            {
                _operationId = 0;
                _positionBaseSeconds = 0;
                _positionSeconds = 0;
            }
            return true;
        }

        /// <summary>音量 0..1（宿主自动夹紧）。</summary>
        internal async Task<bool> SetVolumeAsync(float volume)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            float target = Math.Clamp(volume, 0f, 1f);
            JsonElement response = await transport.InvokeAsync(
                "audio.setVolume",
                new Dictionary<string, object?> { ["volume"] = target },
                5000).ConfigureAwait(false);
            return response.TryGetProperty("result", out var result)
                && result.ValueKind == JsonValueKind.Object
                && result.TryGetProperty("volume", out var applied)
                && applied.TryGetSingle(out float actual)
                && Math.Abs(target - actual) <= 0.0001f;
        }

        internal async Task<bool> SetReplayGainAsync(ReplayGainState settings,
            (double TrackGainDb, double AlbumGainDb, double Peak) tags)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null) return false;

            int mode = settings.Mode switch
            {
                ReplayGainMode.Track => 1,
                ReplayGainMode.Album => 2,
                _ => 0
            };
            float peak = FiniteGain(tags.Peak);
            JsonElement response = await transport.InvokeAsync("replayGain.setConfig", new
            {
                mode,
                trackGainDb = FiniteGain(tags.TrackGainDb),
                albumGainDb = FiniteGain(tags.AlbumGainDb),
                peak = mode != 0 && peak > 0 ? peak : 1f,
                preampDb = mode == 0 ? 0f : FiniteGain(settings.PreampDb),
                preventClipping = settings.PreventClipping
            }, 5000).ConfigureAwait(false);

            return response.TryGetProperty("result", out var result)
                && result.ValueKind == JsonValueKind.Object
                && result.TryGetProperty("mode", out var appliedMode) && appliedMode.TryGetInt32(out int actual)
                && actual == mode && result.TryGetProperty("active", out var active)
                && active.ValueKind == (mode == 0 ? JsonValueKind.False : JsonValueKind.True);
        }

        private static float FiniteGain(double value) => float.IsFinite((float)value) ? (float)value : 0f;

        internal async Task<bool> SetEqAsync(EqCurveState curve)
        {
            var transport = _transport;
            if (transport == null) return false;
            var bands = new object[DspCoreInterop.EqBandCount];
            string[] filterTypes = { "peaking", "lowShelf", "highShelf", "lowPass", "highPass", "notch" };
            for (int i = 0; i < bands.Length; i++)
            {
                var band = i < curve.Bands.Count ? curve.Bands[i] : null;
                bands[i] = new
                {
                    enabled = band?.Enabled ?? false,
                    frequencyHz = Math.Clamp(band?.FrequencyHz ?? 1000, 20, 20000),
                    gainDb = Math.Clamp(band?.GainDb ?? 0, -12, 12),
                    q = Math.Clamp(band?.Q ?? 1, 0.1, 12),
                    filterType = filterTypes[Math.Clamp((int)(band?.FilterType ?? EqFilterType.Peaking), 0, 5)]
                };
            }
            bool enabled = curve.HasEffect();
            var response = await transport.InvokeAsync("eq.setState", new
            {
                enabled,
                preampDb = ManagedDspSourceProvider.GetEqPreampDb(curve),
                bands
            }, 5000).ConfigureAwait(false);
            return response.TryGetProperty("result", out var result)
                && result.TryGetProperty("enabled", out var actual) && actual.GetBoolean() == enabled;
        }

        internal async Task<bool> SetSafetyAsync(DspSafetyState settings)
        {
            var transport = _transport;
            if (transport == null) return false;
            double headroom = Math.Clamp(settings.HeadroomDb, -12, 0);
            var response = await transport.InvokeAsync("dsp.setHeadroom", headroom, 5000).ConfigureAwait(false);
            if (!response.TryGetProperty("result", out var result)
                || !result.TryGetProperty("headroomDb", out var actual)
                || Math.Abs(actual.GetDouble() - headroom) > 0.001) return false;
            response = await transport.InvokeAsync("dsp.setSafetyLimiter", settings.EnableLimiter, 5000).ConfigureAwait(false);
            return response.TryGetProperty("result", out result)
                && result.TryGetProperty("safetyLimiterEnabled", out actual)
                && actual.GetBoolean() == settings.EnableLimiter;
        }

        internal async Task<bool> SetChannelBalanceAsync(ChannelBalanceState settings)
        {
            var transport = _transport;
            if (transport == null) return false;

            var clean = settings.Clone();
            clean.Normalize();
            var zeroBand = new { leftGainDb = 0.0, rightGainDb = 0.0 };
            var bandGains = new { low = zeroBand, mid = zeroBand, high = zeroBand };

            if (clean.Enabled)
            {
                bool xfOn = clean.CrossfeedEnabled && clean.CrossfeedLevel > 0;
                double xfAmount = xfOn ? Math.Clamp(clean.CrossfeedLevel / 100.0, 0.0, 1.0) : 0.0;
                double xfCutoff = Math.Clamp(clean.CrossfeedCutoffHz, 100.0, 4000.0);

                var balanceResp = await transport.InvokeAsync("channelBalance.setState", new
                {
                    enabled = true,
                    balance = clean.Balance,
                    leftGainDb = clean.LeftGainDb,
                    rightGainDb = clean.RightGainDb,
                    bandGains,
                    leftDelayMs = clean.LeftDelayMs,
                    rightDelayMs = clean.RightDelayMs,
                    swapLeftRight = clean.SwapChannels,
                    monoMode = clean.MonoMode,
                    invertLeft = clean.InvertLeft,
                    invertRight = clean.InvertRight,
                    constantPower = true
                }, 5000).ConfigureAwait(false);
                if (!balanceResp.TryGetProperty("result", out var balanceResult)
                    || !balanceResult.TryGetProperty("enabled", out var balanceEnabled)
                    || !balanceEnabled.GetBoolean())
                {
                    return false;
                }

                var xfResp = await transport.InvokeAsync("crossfeed.setState", new
                {
                    enabled = xfOn,
                    amount = xfAmount,
                    cutoffHz = xfCutoff
                }, 5000).ConfigureAwait(false);
                return xfResp.TryGetProperty("result", out var xfResult)
                    && xfResult.TryGetProperty("enabled", out var xfActual)
                    && xfActual.GetBoolean() == xfOn;
            }
            else
            {
                var xfResp = await transport.InvokeAsync("crossfeed.setState", new
                {
                    enabled = false,
                    amount = 0.0,
                    cutoffHz = 700.0
                }, 5000).ConfigureAwait(false);
                if (!xfResp.TryGetProperty("result", out var xfResult)
                    || !xfResult.TryGetProperty("enabled", out var xfActual)
                    || xfActual.GetBoolean())
                {
                    return false;
                }

                var balanceResp = await transport.InvokeAsync("channelBalance.setState", new
                {
                    enabled = false,
                    balance = 0.0,
                    leftGainDb = 0.0,
                    rightGainDb = 0.0,
                    bandGains,
                    leftDelayMs = 0.0,
                    rightDelayMs = 0.0,
                    swapLeftRight = false,
                    monoMode = "off",
                    invertLeft = false,
                    invertRight = false,
                    constantPower = true
                }, 5000).ConfigureAwait(false);
                return balanceResp.TryGetProperty("result", out var balanceResult)
                    && balanceResult.TryGetProperty("enabled", out var balanceEnabled)
                    && !balanceEnabled.GetBoolean();
            }
        }

        internal async Task<bool> SetRackAsync(RackState rack)
        {
            var transport = _transport;
            if (transport == null) return false;

            var clean = rack.Clone();
            clean.Normalize();
            string[] moduleNames =
            {
                "equalizer", "convolution", "replayGain", "compressor",
                "crossfeed", "stereoField", "channelMatrix", "channelBalance"
            };
            var order = new string[DspCoreInterop.RackModuleCount];
            for (int i = 0; i < order.Length; i++)
            {
                int id = clean.RackOrder[i];
                order[i] = moduleNames[Math.Clamp(id, 0, moduleNames.Length - 1)];
            }

            var rackResp = await transport.InvokeAsync("dspRack.setState", new { order }, 5000).ConfigureAwait(false);
            if (!rackResp.TryGetProperty("result", out var rackResult)
                || !rackResult.TryGetProperty("order", out var appliedOrder)
                || appliedOrder.ValueKind != JsonValueKind.Array
                || appliedOrder.GetArrayLength() != order.Length)
            {
                return false;
            }

            var comp = clean.Compressor;
            var compResp = await transport.InvokeAsync("compressor.setState", new
            {
                enabled = comp.Enabled,
                thresholdDb = comp.ThresholdDb,
                ratio = comp.Ratio,
                attackMs = comp.AttackMs,
                releaseMs = comp.ReleaseMs,
                kneeDb = comp.KneeDb,
                makeupDb = comp.MakeupDb,
                mix = comp.Mix
            }, 5000).ConfigureAwait(false);
            if (!compResp.TryGetProperty("result", out var compResult)
                || !compResult.TryGetProperty("enabled", out var compEnabled)
                || compEnabled.GetBoolean() != comp.Enabled)
            {
                return false;
            }

            var field = clean.StereoField;
            var fieldResp = await transport.InvokeAsync("stereoField.setState", new
            {
                enabled = field.Enabled,
                width = field.Width,
                centerGainDb = field.CenterGainDb,
                sideGainDb = field.SideGainDb
            }, 5000).ConfigureAwait(false);
            if (!fieldResp.TryGetProperty("result", out var fieldResult)
                || !fieldResult.TryGetProperty("enabled", out var fieldEnabled)
                || fieldEnabled.GetBoolean() != field.Enabled)
            {
                return false;
            }

            var matrix = clean.Matrix;
            var matrixResp = await transport.InvokeAsync("channelMatrix.setState", new
            {
                enabled = matrix.Enabled,
                leftToLeft = matrix.LeftToLeft,
                rightToLeft = matrix.RightToLeft,
                leftToRight = matrix.LeftToRight,
                rightToRight = matrix.RightToRight
            }, 5000).ConfigureAwait(false);
            return matrixResp.TryGetProperty("result", out var matrixResult)
                && matrixResult.TryGetProperty("enabled", out var matrixEnabled)
                && matrixEnabled.GetBoolean() == matrix.Enabled;
        }

        internal async Task<bool> SetRoomCorrectionAsync(RoomCorrectionState? settings, int targetSampleRate)
        {
            var transport = _transport;
            if (transport == null) return false;

            if (settings == null || !settings.Enabled || string.IsNullOrWhiteSpace(settings.IrPath))
            {
                var disableResp = await transport.InvokeAsync("roomCorrection.setEnabled", false, 5000).ConfigureAwait(false);
                if (!disableResp.TryGetProperty("result", out var disableResult)
                    || !disableResult.TryGetProperty("enabled", out var disableFlag)
                    || disableFlag.GetBoolean())
                {
                    return false;
                }

                var clearResp = await transport.InvokeAsync("roomCorrection.clear", null, 5000).ConfigureAwait(false);
                lock (_sync)
                {
                    _irTapCount = 0;
                    _irLatencySamples = 0;
                    _irClippingRisk = false;
                }
                return clearResp.TryGetProperty("result", out var clearResult)
                    && clearResult.TryGetProperty("enabled", out var clearFlag)
                    && !clearFlag.GetBoolean();
            }

            int rate = targetSampleRate > 0 ? targetSampleRate : (SampleRate > 0 ? SampleRate : 48000);
            string? asciiWav = PrepareResampledAsciiIrWav(settings.IrPath, rate, out string irId);
            if (string.IsNullOrEmpty(asciiWav))
            {
                return false;
            }

            string irName = string.IsNullOrWhiteSpace(settings.IrName)
                ? Path.GetFileName(settings.IrPath)
                : settings.IrName;
            var loadResp = await transport.InvokeAsync("roomCorrection.loadIr", new
            {
                path = asciiWav,
                irId,
                irName
            }, 10000).ConfigureAwait(false);
            if (!loadResp.TryGetProperty("result", out var loadResult)
                || !loadResult.TryGetProperty("tapCount", out var tapsProp)
                || !tapsProp.TryGetInt32(out int tapCount) || tapCount <= 0)
            {
                return false;
            }

            double trimDb = Math.Clamp(settings.GainDb + settings.TrimDb, -24.0, 6.0);
            var trimResp = await transport.InvokeAsync("roomCorrection.setTrim", trimDb, 5000).ConfigureAwait(false);
            if (!trimResp.TryGetProperty("result", out var trimResult)
                || !trimResult.TryGetProperty("trimDb", out var trimActual)
                || Math.Abs(trimActual.GetDouble() - trimDb) > 0.05)
            {
                return false;
            }

            var enableResp = await transport.InvokeAsync("roomCorrection.setEnabled", true, 5000).ConfigureAwait(false);
            if (!enableResp.TryGetProperty("result", out var enableResult)
                || !enableResult.TryGetProperty("enabled", out var enabledActual)
                || !enabledActual.GetBoolean())
            {
                return false;
            }

            int latency = enableResult.TryGetProperty("latencySamples", out var latProp) && latProp.TryGetInt32(out int latVal)
                ? latVal : 0;
            bool clipRisk = enableResult.TryGetProperty("clippingRisk", out var clipProp) && clipProp.ValueKind == JsonValueKind.True;
            lock (_sync)
            {
                _irTapCount = tapCount;
                _irLatencySamples = latency;
                _irClippingRisk = clipRisk;
            }
            return true;
        }

        /// <summary>
        /// 用 Celeste 现成的 IR 加载与重采样缓存读取脉冲文件（支持任意中文路径与异采样率），
        /// 落盘为纯 ASCII 路径的 32-bit float WAV 供 ECHO 原生 ConvolutionProcessor 读取。
        /// </summary>
        private static string? PrepareResampledAsciiIrWav(string sourceIrPath, int sampleRate, out string irId)
        {
            irId = string.Empty;
            if (sampleRate <= 0 || !File.Exists(sourceIrPath)) return null;

            float[][]? ir = RoomCorrectionIrCache.GetOrLoad(sourceIrPath, sampleRate);
            if (ir == null || ir.Length == 0 || ir.Length > 2 || ir[0] == null) return null;

            int taps = Math.Min(ir[0].Length, DspCoreInterop.MaxIrTaps);
            if (taps <= 0) return null;
            if (ir.Length == 2 && (ir[1] == null || ir[1].Length < taps)) return null;

            string dir = GetAsciiIrCacheDirectory();
            Directory.CreateDirectory(dir);
            var info = new FileInfo(sourceIrPath);
            string keyText = $"{Path.GetFullPath(sourceIrPath)}|{info.Length}|{info.LastWriteTimeUtc.Ticks}|{sampleRate}|{ir.Length}|{taps}";
            byte[] hash = System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(keyText));
            irId = Convert.ToHexString(hash, 0, 8).ToLowerInvariant();
            string wavPath = Path.Combine(dir, $"ir_{irId}_{sampleRate}.wav");
            if (File.Exists(wavPath) && new FileInfo(wavPath).Length > 44) return wavPath;

            string tmpPath = Path.Combine(dir, $"ir_{irId}_{sampleRate}_{Environment.ProcessId}_{Guid.NewGuid():N}.tmp");
            try
            {
                WriteFloat32Wav(tmpPath, ir, taps, sampleRate);
                File.Move(tmpPath, wavPath, overwrite: true);
                return wavPath;
            }
            catch
            {
                try { if (File.Exists(tmpPath)) File.Delete(tmpPath); } catch { }
                return File.Exists(wavPath) ? wavPath : null;
            }
        }

        private static string GetAsciiIrCacheDirectory()
        {
            string temp = Path.GetTempPath();
            if (IsAscii(temp)) return Path.Combine(temp, "celeste-echo-ir");
            string programData = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
            if (!string.IsNullOrEmpty(programData) && IsAscii(programData))
                return Path.Combine(programData, "CelesteMusicPlayer", "echo-ir");
            return Path.Combine(temp, "celeste-echo-ir");
        }

        private static bool IsAscii(string text)
        {
            for (int i = 0; i < text.Length; i++)
                if (text[i] > 127) return false;
            return true;
        }

        private static void WriteFloat32Wav(string path, float[][] channels, int taps, int sampleRate)
        {
            short ch = (short)channels.Length;
            int bytesPerSample = 4;
            int dataBytes = taps * ch * bytesPerSample;
            using var fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None);
            using var bw = new BinaryWriter(fs);
            bw.Write("RIFF"u8);
            bw.Write(36 + dataBytes);
            bw.Write("WAVE"u8);
            bw.Write("fmt "u8);
            bw.Write(16);
            bw.Write((short)3); // WAVE_FORMAT_IEEE_FLOAT
            bw.Write(ch);
            bw.Write(sampleRate);
            bw.Write(sampleRate * ch * bytesPerSample);
            bw.Write((short)(ch * bytesPerSample));
            bw.Write((short)32);
            bw.Write("data"u8);
            bw.Write(dataBytes);
            for (int i = 0; i < taps; i++)
            {
                for (int c = 0; c < ch; c++)
                {
                    float v = channels[c][i];
                    bw.Write(float.IsFinite(v) ? v : 0f);
                }
            }
        }

        /// <summary>枚举输出设备。</summary>
        internal async Task<JsonElement> EnumerateDevicesAsync()
        {
            EnsureStarted();
            EchoHostTransport transport = _transport ?? throw new InvalidOperationException("宿主未启动。");
            return await transport.InvokeAsync("device.enumerate", null, 10000).ConfigureAwait(false);
        }

        /// <summary>切换输出模式与目标设备：shared / exclusive / asio / system。⚠ 独占与 ASIO 会真的切设备。</summary>
        internal async Task<bool> ConfigureDeviceAsync(string outputMode, string? deviceId = null, string? deviceName = null, int sampleRate = 0)
        {
            EchoHostTransport? transport = _transport;
            if (transport == null)
            {
                return false;
            }

            var parameters = new Dictionary<string, object?> { ["outputMode"] = outputMode };
            if (!string.IsNullOrWhiteSpace(deviceId)) parameters["deviceId"] = deviceId;
            if (!string.IsNullOrWhiteSpace(deviceName)) parameters["deviceName"] = deviceName;
            if (sampleRate > 0) parameters["sampleRate"] = sampleRate;

            JsonElement response = await transport.InvokeAsync(
                "device.configure",
                parameters,
                15000).ConfigureAwait(false);
            return response.TryGetProperty("result", out var result)
                && result.ValueKind == JsonValueKind.Object
                && result.TryGetProperty("accepted", out var accepted)
                && accepted.ValueKind == JsonValueKind.True;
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
