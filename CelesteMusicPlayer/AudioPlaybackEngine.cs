using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 自建音频播放引擎：FFmpeg 解码 → PCM WAV → HiFiOutputBackend（NAudio / WASAPI 独占 / ASIO + 统一 DSP 链）。
    /// 2026-09-24：移除阶段 1 的 AudioGraph 旧输出路径（IsHiFiMode 恒 true 后该路径本就不可达，
    /// 仅存「音频引擎预览」后门，随 PreviewWithEngineAsync 一并删除）。
    /// </summary>
    public sealed partial class AudioPlaybackEngine : IDisposable, IDspParameterTarget
    {
        private bool _isPlaying;
        private bool _disposed;
        private System.Threading.CancellationToken _startCancellation;

        /// <summary>当前输出设备 ID（null = 系统默认）。</summary>
        public string? OutputDeviceId { get; private set; }

        /// <summary>HiFi 输出时实际协商的输出格式（WASAPI 设备端），否则 null。</summary>
        public string? ActualOutputFormat => EchoActive ? EchoActualOutputFormat : _nativeDsd?.FormatDescription ?? _hifiOut?.ActualOutputFormat;

        /// <summary>输出安全监控：本次会话输出峰值（dBFS；无数据为负无穷）。</summary>
        public float OutputPeakDbfs => _hifiOut?.OutputPeakDbfs ?? float.NegativeInfinity;

        /// <summary>输出安全监控：本次会话达到满刻度的样本数（削波计数）。</summary>
        public int OutputClipCount => _hifiOut?.OutputClipCount ?? 0;

        /// <summary>清零输出峰值与削波计数。</summary>
        public void ResetOutputStats() => _hifiOut?.ResetOutputStats();

        /// <summary>卷积输出是否出现过削波（房间校正页提示用）。</summary>
        public bool ConvolutionClippingRisk => Volatile.Read(ref _echo) is { Ready: true } echo
            ? echo.Player.IrClippingRisk : _hifiOut?.ConvolutionClippingRisk ?? false;

        /// <summary>已加载 IR 的 taps 数（未加载为 0）。</summary>
        public int ConvolutionIrTaps => Volatile.Read(ref _echo) is { Ready: true } echo
            ? echo.Player.IrTapCount : _hifiOut?.ConvolutionIrTaps ?? 0;

        /// <summary>卷积引入的延迟帧数。</summary>
        public int ConvolutionLatencyFrames => Volatile.Read(ref _echo) is { Ready: true } echo
            ? echo.Player.IrLatencySamples : _hifiOut?.ConvolutionLatencyFrames ?? 0;

        /// <summary>当前播放源的原始格式描述（WAV 直通源）。</summary>
        public string? SourceFormatDescription => EchoActive ? null : _hifiOut?.SourceFormatDescription;

        /// <summary>当前是否正处于 DSD/DoP 直出（结构化标志位，守卫拒绝回退 PCM 时为 false）。</summary>
        public bool IsDsdDirectOut => _nativeDsd != null || (_hifiOut?.IsDsdDirectOut ?? false);

        /// <summary>
        /// 转码前探测到的「源文件原始格式」（如 "44100hz / 24bit / 2声道"），即未经任何转码的源本身规格。
        /// 与 <see cref="SourceFormatDescription"/>（实际送链路的 WAV 格式）比对，可识别"转码悄悄降级"：
        /// 探测失败回退 16bit、设备不认时的重采样回退，都会让两者不一致——此时链路显示必须标注"转码已降级"、
        /// bit-perfect 徽标必须报"转码降位/重采样"，不允许拿降级后的格式自称直通。
        /// 非 ffmpeg 路径（WAV 直通 / DSD DoP）或探测失败时为 null。
        /// </summary>
        public string? OriginalSourceFormatDescription => EchoActive ? null : FfmpegDecoderBackend.LastOriginalSourceDescription;

        /// <summary>
        /// 链路结构化格式状态（2026-09-22 音频链路重写阶段一）：源文件 / 转码 WAV / 设备端
        /// 三段真实值 + bit-perfect 判定标志位。UI 链路面板与徽标只判这里的标志，
        /// 不反解析 <see cref="SourceFormatDescription"/> / <see cref="ActualOutputFormat"/> 描述串。
        /// 未播放时 HasSession=false、各段为 null。
        /// </summary>
        public ChainFormatState? ChainFormat => Volatile.Read(ref _echo)?.Format
            ?? (_nativeDsd != null ? _nativeChainFormat : _hifiOut?.ChainFormat);

        /// <summary>读取实时电平快照（post-DSP 信号）到调用方数组。返回是否取到
        /// （未播放或 DSD 直出时为 false）。UI 线程调用。</summary>
        public bool TryGetLevels(float[] peakOut, float[] rmsOut) => _hifiOut?.TryGetLevels(peakOut, rmsOut) ?? false;

        /// <summary>电平表声道数（0 = 当前无可测电平）。</summary>
        public int LevelMeterChannels => _hifiOut?.LevelMeterChannels ?? 0;

        /// <summary>读取实时频谱（真 FFT，对数分频）到调用方数组，返回是否取到。
        /// false = 未播放 / DSD 直出 / 样本不足，UI 应回退到装饰性动画。UI 线程调用。</summary>
        public bool TryGetDetailedSpectrum(float[] bands, out int sampleRate)
        {
            sampleRate = 0;
            return _hifiOut != null && _hifiOut.TryGetDetailedSpectrum(bands, out sampleRate);
        }

        public bool TryGetSpectrum(float[] bandsOut) => _hifiOut?.TryGetSpectrum(bandsOut) ?? false;

        /// <summary>读取最近实时样本（post-DSP，旧→新），供示波器。false = 暂无数据。UI 线程调用。</summary>
        public bool TryGetSamples(float[] outSamples) => _hifiOut?.TryGetSamples(outSamples) ?? false;

        /// <summary>开关双声道样本捕获（李萨如用）。不用时关闭（零开销）。</summary>
        public void SetStereoCapture(bool enabled) => _hifiOut?.SetStereoCapture(enabled);

        /// <summary>读取最近 L/R 样本对（旧→新），供李萨如图形。false = 无数据。UI 线程调用。</summary>
        public bool TryGetStereoSamples(float[] leftOut, float[] rightOut) => _hifiOut?.TryGetStereoSamples(leftOut, rightOut) ?? false;

        /// <summary>设置交叉淡化时长（毫秒），0 = 关闭（无缝硬切）。播放中调用立即生效。</summary>
        public void SetCrossfade(int milliseconds)
        {
            _hifiOut?.SetCrossfade(milliseconds);
            if (milliseconds != 0) ExitEchoForSettingChange();
        }

        /// <summary>设置输出缓冲区大小（毫秒，20~500）。越小越跟手，越大越抗卡顿。下次开播生效。</summary>
        public void SetOutputBufferMs(int ms)
        {
        }

        /// <summary>当前输出缓冲区大小（毫秒）。</summary>
        public int OutputBufferMs => _hifiOut?.OutputBufferMs ?? 0;

        /// <summary>当前实际输出模式（共享 / WASAPI 独占 / ASIO）。null = 还没开过播。</summary>
        // 原生 DSD 会话会 Dispose 掉 _hifiOut，音频设置面板读这两个属性就会得到空值
        // 而显示「尚未建立输出链路」。原生会话也必须如实报出实际模式与驱动名。
        public HiFiOutputBackend.OutputMode? CurrentOutputMode
            => EchoActive ? EchoOutputMode
                : _nativeDsd != null ? HiFiOutputBackend.OutputMode.Asio : _hifiOut?.CurrentMode;

        /// <summary>当前输出设备描述（声卡名 / ASIO 驱动名）。null = 未知或系统默认。</summary>
        public string? OutputDeviceName => Volatile.Read(ref _echo) is { Ready: true } echo
            ? echo.Format.DeviceEndpointName : _nativeDsd?.DriverName ?? _hifiOut?.OutputDeviceName;

        // 注：链路结构化状态 `ChainFormat` 本类已有（文件上方），极客顶栏读数直接复用它。

        /// <summary>设置采样率升频目标（Hz，0=关闭）。播放中调用只保存，下次开播生效。</summary>
        public void SetResampleTargetRate(int hz) => _hifiOut?.SetResampleTargetRate(hz);

        /// <summary>当前升频目标采样率（Hz，0=关闭）。</summary>
        public int ResampleTargetHz => _hifiOut?.ResampleTargetHz ?? 0;

        /// <summary>设置 SRC 质量档位（lowlatency/balanced/transparent）。下次开播生效。</summary>
        public void SetSrcQuality(string quality) => _hifiOut?.SetSrcQuality(quality);

        /// <summary>设置 SRC 量化前抖动（off/tpdf/highpass/ns5）。下次开播生效。</summary>
        public void SetSrcDither(string dither) => _hifiOut?.SetSrcDither(dither);

        /// <summary>最近一次播放的 SRC 实际状态描述（如 "44.1k→96k" / "设备不支持 96k → 未升频"）。</summary>
        public string SrcStateDescription => _hifiOut?.SrcStateDescription ?? "";

        /// <summary>当前交叉淡化时长（毫秒，0 = 关闭）。</summary>
        public int CrossfadeMs => _hifiOut?.CrossfadeMs ?? 0;

        /// <summary>DSP 总旁路（A/B 对比）：开 = 跳过全部 DSP 使输出 bit-perfect，设置保留。
        /// 播放中实时切换。</summary>
        public void SetBypassAll(bool bypass)
        {
            _hifiOut?.SetBypassAll(bypass);
            if (bypass) ExitEchoForSettingChange();
        }

        /// <summary>当前是否处于 DSP 总旁路。</summary>
        public bool IsBypassAll => _hifiOut?.IsBypassAll ?? false;

        /// <summary>
        /// 实时变速（2026-10-15）：倍率 + 是否保调。播放中下一个音频块生效，不重载不断音。
        /// 倍率会由 HiFiOutputBackend 记住，播放会话重建时自动重新灌入。
        /// </summary>
        public void SetPlaybackSpeed(double rate, bool preservePitch)
        {
            _hifiOut?.SetPlaybackSpeed(rate, preservePitch);
            if (Math.Abs(rate - 1) > 0.001) ExitEchoForSettingChange();
        }

        /// <summary>变速是否正接管取数（倍率≠1 或正在排空 FIFO）。</summary>
        public bool SpeedActive => _hifiOut?.SpeedActive == true;

        /// <summary>
        /// AB 循环（2026-10-16）：A/B 两点（秒）+ 开关。在数据源里回绕，采样级精确，
        /// 共享/独占/ASIO 全覆盖。激活期间上层会自动跳过无缝预载（循环里不切下一首）。
        /// </summary>
        public void SetAbLoop(double startSec, double endSec, bool active)
        {
            if (_nativeDsd != null)
            {
                _nativeDsd.SetAbLoop(startSec, endSec, active);
                return;
            }

            _hifiOut?.SetAbLoop(startSec, endSec, active);
            if (active) ExitEchoForSettingChange();
        }

        /// <summary>AB 循环是否激活。</summary>
        public bool IsAbLoopActive => _hifiOut?.IsAbLoopActive == true;

        private string? _devicePreference;
        private HiFiOutputBackend? _hifiOut;
        private HiFiOutputBackend.OutputMode _outputMode = HiFiOutputBackend.OutputMode.WasapiShared;

        /// <summary>是否为 HiFi 输出后端主导播放（三模式统一走 NAudio/HiFi DSP 链）。
        /// 恒为 true：共享 / WASAPI 独占 / ASIO 都经 HiFiOutputBackend 输出，使曲线 EQ / 声道 / 限幅实时生效。</summary>
        public bool IsHiFiMode => true;

        /// <summary>设置输出模式：独占模式（WASAPI Exclusive / ASIO）时全部曲目经 NAudio 输出。</summary>
        public void SetOutputMode(HiFiOutputBackend.OutputMode mode)
        {
            _outputMode = mode;
        }

        /// <summary>记录用户偏好的输出设备 ID（下次起播时应用）。</summary>
        public void SetOutputDevicePreference(string? deviceId)
        {
            _devicePreference = string.IsNullOrWhiteSpace(deviceId) ? null : deviceId;
        }

        /// <summary>播放位置变化（约 250ms 一次）。</summary>
        public event Action<TimeSpan>? PositionChanged;

        /// <summary>文件播放结束。</summary>
        public event Action? PlaybackEnded;

        /// <summary>共享/ASIO 无缝切到下一首（上层更新标题/时长并继续预加载下下首）。</summary>
        public event Action? SeamlessTrackChanged;
        /// <summary>失败（初始化/打开文件/设置均衡器等）。</summary>
        public event Action<Exception>? Failed;

        /// <summary>记录 LastError 并触发失败事件。</summary>
        private void RaiseFailed(Exception ex)
        {
            LastError = ex.Message;
            Failed?.Invoke(ex);
        }

        public bool IsPlaying => _isPlaying;

        public TimeSpan Duration { get; private set; }

        public TimeSpan Position { get; private set; }

        /// <summary>最近一次失败的具体原因（用于 UI 提示）。</summary>
        public string? LastError { get; private set; }

        private string? _lastTempWav;
        // 原生 DSD（ASIO 2.3）专用会话：与 _hifiOut 的 PCM/DoP 链路互斥，同一时刻只可能有一个在播。
        private DsdNativePlaybackSession? _nativeDsd;
        private string? _lastNativeDsdError;
        // 原生 DSD 会话的结构化链路状态：给极客读数等「只看 ChainFormat」的旧调用方用，
        // 网页链路面板另走 AudioSignalPath.CaptureNativeDsd 的专用快照。
        private readonly ChainFormatState _nativeChainFormat = new();
        internal DsdNativePlaybackSession? NativeDsdSession => _nativeDsd;

        // 播放请求串行闸：连点播放/快速切歌时排队执行，杜绝两个并发播放链互相
        // StopCore + 抢 fallback.wav（2026-09-23 15:50 失败风暴+进度回跳事故）。
        private readonly SemaphoreSlim _playGate = new(1, 1);
        // 最近一次 HiFi Init 失败时 native2 的 start 返回码（0=未取到/成功；-1=设备忙；-2=容器不支持）。
        private int _lastNativeStartRc;

        /// <summary>解码后端（阶段 A：默认 FFmpeg；路线二后续可按设置切换为精简 FFmpeg）。</summary>
        private readonly IDecoderBackend _decoder;
        private readonly Func<HiFiOutputBackend> _backendFactory;

        public AudioPlaybackEngine() : this(new FfmpegDecoderBackend(), () => new HiFiOutputBackend()) {}
        internal AudioPlaybackEngine(IDecoderBackend decoder, Func<HiFiOutputBackend> backendFactory)
        {
            _backendFactory = backendFactory;
            _decoder = decoder;
            _decoder.FailureHandler = ex => RaiseFailed(ex);
        }

        /// <summary>内置 ffmpeg.exe 路径（路线二：轻量/HiFi 双口味）。
        /// 优先完整版（Assets\ffmpeg\ffmpeg.exe，HiFi 口味，默认），完整版不存在时回退精简版
        /// （Assets\ffmpeg-slim\ffmpeg.exe，轻量口味）。当前仅发布完整版，故默认行为与旧版一致；
        /// 轻量发布包只需把精简 ffmpeg 放到 Assets\ffmpeg-slim\ 即可自动启用，无需改代码。</summary>
        public static string? FindFfmpeg()
        {
            string[] candidates =
            {
                Path.Combine(AppContext.BaseDirectory, "Assets", "ffmpeg", "ffmpeg.exe"),    // 完整版（HiFi 口味，默认）
                Path.Combine(AppContext.BaseDirectory, "ffmpeg.exe"),
                Path.Combine(AppContext.BaseDirectory, "Assets", "ffmpeg-slim", "ffmpeg.exe") // 精简版（轻量口味，路线二）
            };
            foreach (string c in candidates)
            {
                if (File.Exists(c))
                {
                    return c;
                }
            }

            return null;
        }

        /// <summary>精简版 ffmpeg 路径（Assets\ffmpeg-slim\ffmpeg.exe）。轻量发布口味使用；不存在返回 null。</summary>
        public static string? FindSlimFfmpeg()
        {
            string p = Path.Combine(AppContext.BaseDirectory, "Assets", "ffmpeg-slim", "ffmpeg.exe");
            return File.Exists(p) ? p : null;
        }

        /// <summary>系统 Media Foundation 不支持、需要 FFmpeg 转码的扩展名。</summary>
        public static bool NeedsFfmpeg(string path)
        {
            if (string.IsNullOrWhiteSpace(path))
            {
                return false;
            }

            return Path.GetExtension(path).ToLowerInvariant() is
                ".ape" or ".wv" or ".tta" or ".mpc" or ".tak" or
                ".dsf" or ".dff" or
                ".opus" or ".mp2" or ".amr" or ".au" or ".cda" or ".mod" or ".s3m" or ".xm";
        }

        /// <summary>用内置 FFmpeg 把文件转成临时 WAV 后播放（支持 APE/WavPack/TTA 等系统不支持的格式）。
        /// 串行入口：播放请求（用户连点/自动切歌/无缝预加载竞态）一律排队，绝不并发起链——
        /// 2026-09-23 15:50 事故：并发请求互相顶掉 WASAPI 独占会话 + 抢 fallback.wav 文件，
        /// 表现为"失败风暴+进度条回跳"。</summary>
        public async Task<bool> PlayFileWithFfmpegAsync(string path, Action<string>? status = null, double startSeconds = 0, double lengthSeconds = 0, System.Threading.CancellationToken cancellationToken = default)
            => await PlayWithGateAsync(path, status, startSeconds, lengthSeconds, cancellationToken, allowEcho: false).ConfigureAwait(false);

        private async Task<bool> PlayWithGateAsync(string path, Action<string>? status, double startSeconds,
            double lengthSeconds, CancellationToken cancellationToken, bool allowEcho,
            (double TrackGainDb, double AlbumGainDb, double Peak)? replayGainTags = null)
        {
            allowEcho = allowEcho && EchoRequested && !FluidEqService.Enabled;
            int request = CancelEchoRecovery();
            await _playGate.WaitAsync(cancellationToken).ConfigureAwait(false);
            try
            {
                cancellationToken.ThrowIfCancellationRequested();
                if (_disposed || (allowEcho && request != Volatile.Read(ref _echoStopGeneration))) return false;
                _startCancellation = cancellationToken;
                CloseEcho();
                if (allowEcho && replayGainTags is { } echoTags
                    && await TryPlayEchoAsync(path, request, ReplayGainStore.Load(), echoTags, cancellationToken).ConfigureAwait(false))
                    return true;
                cancellationToken.ThrowIfCancellationRequested();
                if (_disposed || (allowEcho && request != Volatile.Read(ref _echoStopGeneration))) return false;
                if (replayGainTags is { } legacyTags)
                {
                    try { ApplyTrackReplayGain(ReplayGainStore.Load(), legacyTags); }
                    catch (Exception ex) { StartupLog.WriteException("AudioPlaybackEngine.PlayWithGateAsync", ex); }
                }
                return await PlayFileWithFfmpegCoreAsync(path, status, startSeconds, lengthSeconds).ConfigureAwait(false);
            }
            finally
            {
                _startCancellation = default;
                _playGate.Release();
            }
        }

        private async Task<bool> PlayFileWithFfmpegCoreAsync(string path, Action<string>? status = null, double startSeconds = 0,
            double lengthSeconds = 0, TimeSpan? resumeAt = null)
        {
            // DSD（DSF/DFF）输出策略（ECHO 方案）：
            //   - 设置「DSD 输出模式 = DoP 直出」且当前为 WASAPI 独占 / ASIO 时，走 DoP 原生直出
            //     （DSD 1-bit 封进 176.4k/352.8k/705.6k DoP 容器直通 DAC，bit-perfect，不经 DSP/转码）。
            //     守卫（任一不满足即自动降级，带原因写日志，绝不静默）：
            //       仅 DSF；仅 DSD64/128/256；仅 1-2 声道；DSP 全关。
            //     DFF/DST 压缩/DSD512/多声道/共享模式 → 回退 PCM。
            //   - 其余情况（共享模式、或用户选了转 PCM、或守卫拒绝）走 ffmpeg 转 PCM：
            //     · 共享模式：16bit/44100Hz（系统可播，可听优先）；
            //     · WASAPI 独占 / ASIO：高质量 pcm_s32le @ 352800Hz。

            // ── 原生 DSD（ASIO 2.3 DSD 扩展）──────────────────────────────
            // 走完全独立的播放会话：DSF 1-bit 码流不装箱、不经 DSP，直接送 ASIO 驱动。
            // 守卫不满足或驱动不支持就在这里安静回退到下面的 DoP / PCM 链路，日志写明原因，绝不静默。
            // 分轨（CUE）也走原生路径：会话起播时 seek 到 startSeconds，按 lengthSeconds 结束。
            var dsdSettings = AppSettingsStore.Load();
            bool preferNative = string.Equals(dsdSettings.DsdOutputMode, "Native", StringComparison.OrdinalIgnoreCase);
            if (preferNative && IsDsdFile(path))
            {
                if (TryStartNativeDsd(path, status, startSeconds, lengthSeconds)) return true;
                StartupLog.Write("[DSD原生] 已回退到 DoP / PCM，原因=" + (_lastNativeDsdError ?? "未知"));
                status?.Invoke("原生 DSD 不可用，已自动回退…");
            }

            bool preferDop = string.Equals(dsdSettings.DsdOutputMode, "Dop", StringComparison.OrdinalIgnoreCase);

            // ── DSD「整轨 DoP WAV 直读」（2026-09-24 FiiO KA13 实测定案）──────────────────────
            // 旧链路是"边播边装箱"（DsdBitstream 读源 → 装箱线程 → 32MB 环 → 渲染线程），在固定位置卡顿；
            // 同一份字节内容先整轨落成一个标准 PCM WAV（内容就是 DoP 帧流），再用普通播放通路原样播这个文件
            // = 绿灯且不卡，等价于把缓存 WAV 导入媒体库播放，但曲名/封面/标签一律沿用原 DSF。
            //   · 已预加载     → 直接读缓存，秒播
            //   · 没预加载     → 当场把整首转完再播（约 5 秒），转完同样落缓存，之后就是秒播
            // dopPayload=true：独占下绕过 DSP / SRC / 降混，但**允许输出器协商容器**
            // （24bit → PCM24-in-32 是样本值逐位一致的换装，DoP 标记不受影响）。
            // 这里绝不能用 requireExact=true：native2 原生内核会直接拒绝起播
            // （实测报"暂不支持 DSD/DoP 精确直出"），反而落回卡顿的旧链路。
            // 失败一律回落旧链路（DoP 实时装箱 → PCM 转码），保证永远能出声。
            // 分轨（startSeconds > 0）不走 DoP 整轨直读：区间由转码层 -ss/-t 保证，
            // 整轨 DoP 路径会把整个文件原样播出，与分轨语义冲突。
            if (preferDop && startSeconds <= 0 && DsdPreloadService.Enabled && IsDsdFile(path)
                && _outputMode == HiFiOutputBackend.OutputMode.WasapiExclusive)
            {
                string? dopWav = await EnsureDsdDopWavAsync(path, status).ConfigureAwait(false);
                if (!string.IsNullOrEmpty(dopWav))
                {
                    CleanupTempWav();
                    _lastTempWav = null; // 缓存文件归缓存管理，不随临时 WAV 清理
                    if (PlayWavHiFi(dopWav!, sourceIsDsd: true, dopPayload: true))
                    {
                        StartupLog.Write("[DSD整轨] 播放 DoP WAV（独占原样直通，标签沿用原曲）: " + dopWav
                            + " | 原曲=" + Path.GetFileName(path));
                        return true;
                    }

                    // 设备不认该容器（如 352.8k/24bit）→ 落回下面的 DoP 实时装箱 / PCM 转码
                    StartupLog.Write("[DSD整轨] DoP WAV 播放失败，回落旧链路: " + (_hifiOut?.LastError ?? "?"));
                }
            }

            if (preferDop && startSeconds <= 0 && _outputMode != HiFiOutputBackend.OutputMode.WasapiShared && IsDsdFile(path))
            {
                bool dopOk = await TryPlayDsdPreloadAsync(path, status).ConfigureAwait(false);
                if (dopOk)
                {
                    return true;
                }

                // DoP 直出失败（守卫拒绝/设备无法协商等，具体原因见 [DSD] DoP 回退 PCM 日志）：
                // 降级转 PCM，保证可播。
                StartupLog.Write("DSD DoP 直出失败，降级转 PCM: " + path + " err=" + (LastError ?? ""));
                status?.Invoke("DoP 直出不可用，转 PCM…");
            }

            // ── 流式解码起播（P1）──────────────────────────────
            // 普通格式不等整首转成 WAV，直接用 FFmpeg 管道出声。
            // 开关默认关；任何一步失败都**回退到下面的整轨 WAV 路径**，绝不静默没声。
            // DSD 路径在上面已各自返回/降级，不会走到这里。
            if (resumeAt == null && TryStartStreamingPlayback(path, startSeconds, lengthSeconds, status))
            {
                return true;
            }

            string? targetWav = await _decoder.TranscodeToWavAsync(path, _outputMode, _devicePreference, status, startSeconds, lengthSeconds).ConfigureAwait(false);
            if (string.IsNullOrEmpty(targetWav))
            {
                // 失败原因已由后端经 FailureHandler 设置到 LastError 并触发 Failed 事件
                return false;
            }

            // 变速生效判定：紧跟本次转码读取（"最近一次"语义，本条调用链上是准的），
            // 显式传给 PlayWavHiFi → ChainFormat.TempoShifted，不走静态值 stale。
            bool tempoApplied = FfmpegDecoderBackend.LastTranscodeTempoApplied;

            // targetWav 形如 <cacheDir>/<key>.wav：下面的设备兼容回退分支要用 cacheDir 与 key
            // 构造同目录的备用 WAV 文件名（与原实现保持一致）。
            string cacheDir = Path.GetDirectoryName(targetWav) ?? string.Empty;
            string key = Path.GetFileNameWithoutExtension(targetWav) ?? string.Empty;

            CleanupTempWav();
            _lastTempWav = null; // 缓存文件不随临时清理

            // HiFi 独占模式：转码后的 PCM WAV 直接经 NAudio 输出（WASAPI 独占 / ASIO）
            if (IsHiFiMode)
            {
                bool dsdSrc = IsDsdFile(path); // DSD 转 PCM：链路标注"1-bit 原生（已转 PCM）"，不算"源未探测"
                bool ok = PlayWavHiFi(targetWav, sourceIsDsd: dsdSrc, tempoShifted: tempoApplied, seekTo: resumeAt);
                if (!ok)
                {
                    // 源格式（尤其是 DSD 转出的高采样率 PCM，如 DSD128→705.6kHz）设备不认时，
                    // 做重采样回退以保证可播。ASIO 驱动常不支持 705.6kHz，直接降到 44.1k 损失过大；
                    // 改为按 44.1k 家族候选采样率从高到低尝试，尽量用最高受支持档位（如 352.8/176.4/88.2k）。
                    // 仅 DSD 转 PCM 源（如 DSD128→705.6kHz）设备不认时才走 352.8/176.4/88.2/44.1k 回退；
                    // 普通 PCM（如 44.1kHz m4a/flac）在 ASIO 失败时不应误入 DSD 升频回退。
                    if (_outputMode == HiFiOutputBackend.OutputMode.Asio && dsdSrc)
                    {
                        // 按源文件的实际采样家族与 DSD 级别生成候选（从高到低）：
                        // 既适配 48k 家族的 DSD，也不再对 DSD64 白试一次 352.8k 的无谓上采样。
                        int[] cands = BuildPcmFallbackRates(path);
                        StartupLog.Write("[DSD回退] 候选采样率=" + string.Join(",", cands) + " 源=" + path);
                        foreach (int rate in cands)
                        {
                            string fallback = Path.Combine(Path.GetDirectoryName(targetWav) ?? cacheDir, $"{key}.{rate}f.wav");
                            string args2 = string.Format("-y -i \"{0}\" -vn -c:a pcm_s32le -ar {1} -ac 2 \"{2}\"", path, rate, fallback);
                            if (!await _decoder.RunFfmpegAsync(args2, status) || !File.Exists(fallback))
                            {
                                continue;
                            }

                            if (PlayWavHiFi(fallback, sourceIsDsd: dsdSrc))
                            {
                                CleanupTempWav();
                                _lastTempWav = fallback;
                                ok = true;
                                break;
                            }

                            try { File.Delete(fallback); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("AudioPlaybackEngine.cs", caught); }
                        }

                        if (!ok)
                        {
                            // 全部候选失败：退回设备 MixFormat 保底（可能为 16/32bit、常见采样率）
                            int devRate = 0, devCh = 0, devBits = 32; bool devFloat0 = false;
                            var mf0 = HiFiOutputBackend.GetDeviceMixFormat(null);
                            if (mf0 is (int r0, int c0, int b0, bool f0) && r0 > 0 && (c0 == 1 || c0 == 2))
                            {
                                devRate = r0; devCh = c0; devBits = b0 > 0 ? b0 : devBits; devFloat0 = f0;
                            }

                            if (devRate > 0 && devCh > 0)
                            {
                                string fallback = Path.Combine(Path.GetDirectoryName(targetWav) ?? cacheDir, key + ".fallback.wav");
                                string enc2 = devFloat0 ? "pcm_f32le" : (devBits <= 16 ? "pcm_s16le" : "pcm_s32le");
                                string args2 = string.Format("-y -i \"{0}\" -vn -c:a {1} -ar {2} -ac {3} \"{4}\"", path, enc2, devRate, devCh, fallback);
                            if (await _decoder.RunFfmpegAsync(args2, status) && File.Exists(fallback))
                            {
                                CleanupTempWav();
                                _lastTempWav = fallback;
                                ok = PlayWavHiFi(fallback, sourceIsDsd: dsdSrc, seekTo: resumeAt);
                            }
                            }
                        }
                    }
                    else
                    {
                        // native2 已把「设备瞬时被占」原地重试过一次，若仍 rc=-1（设备忙），
                        // MixFormat 重转也救不了，只会制造 fallback.wav 转码-播放竞态
                        // （2026-09-23 15:50 事故的进度回跳来源）——直接报错让用户重试。
                        if (_lastNativeStartRc == -1)
                        {
                            LastError = "输出设备正忙（上一会话尚未释放或被其它程序占用），请再点一次播放。";
                            StartupLog.Write("[链路] 跳过 MixFormat 兜底：native2 startRc=-1 设备忙，重转无益且制造竞态");
                            RaiseFailed(new Exception(LastError));
                            return false;
                        }
                        // WASAPI 独占：按设备 MixFormat 重转一次（保证可播）
                        // 阶段二定位：这是「探测失败 / 设备确实不支持」的兜底路径，不再是常规路径——
                        // 常规路径由 ProbeExclusivePlan 在转码前协商好目标率，WAV 出盘即设备率，协商首候选即过。
                        StartupLog.Write("[链路] 设备协商失败，走 MixFormat 重采样兜底（探测失败或设备确实不支持源格式）");
                        int devRate = 0, devCh = 0, devBits = 0; bool devFloat = false;
                        var mf = HiFiOutputBackend.GetDeviceMixFormat(_devicePreference);
                        if (mf is (int r, int c, int b, bool fl) && r > 0 && c > 0)
                        {
                            devRate = r; devCh = c; devBits = b; devFloat = fl;
                        }

                        if (devRate > 0 && devCh > 0)
                        {
                            string fallback = Path.Combine(Path.GetDirectoryName(targetWav) ?? cacheDir, key + ".fallback.wav");
                            string enc2 = devFloat ? "pcm_f32le" : (devBits <= 16 ? "pcm_s16le" : "pcm_s32le");
                            string args2 = string.Format("-y -i \"{0}\" -vn -c:a {1} -ar {2} -ac {3} \"{4}\"", path, enc2, devRate, devCh, fallback);
                            if (await _decoder.RunFfmpegAsync(args2, status) && File.Exists(fallback))
                            {
                                CleanupTempWav();
                                _lastTempWav = fallback;
                                ok = PlayWavHiFi(fallback, sourceIsDsd: dsdSrc, seekTo: resumeAt);
                            }
                        }
                    }

                    if (!ok)
                    {
                        LastError ??= "HiFi 输出失败";
                        RaiseFailed(new Exception(LastError!));
                    }
                }

                return ok;
            }

            // IsHiFiMode 恒为 true：旧 AudioGraph 输出路径已移除，HiFi 失败即最终失败。
            return false;
        }

        /// <summary>
        /// 流式解码起播（P1）。成功返回 true；**任何失败都返回 false**，由调用方回退整轨 WAV 路径。
        ///
        /// 当前只覆盖「共享模式」这一条最安全的链路：共享模式本来就按设备混音格式重采样，
        /// 不涉及独占的采样率协商与 bit-perfect 判定，出错面最小。
        /// 独占 / ASIO 仍走整轨路径（等真机验证后再放开）。
        /// </summary>
        private bool TryStartStreamingPlayback(string path, double startSeconds, double lengthSeconds, Action<string>? status)
        {
            try
            {
                if (_disposed || _startCancellation.IsCancellationRequested) return false;

                AppSettingsState settings = AppSettingsStore.Load();
                if (!settings.StreamingPlayback)
                {
                    return false; // 开关默认关
                }

                // 只做共享模式：独占要采样率协商 + bit-perfect 判定，ASIO 驱动格式固定，
                // 这两条留到实机验证过共享模式之后再放开。
                if (_outputMode != HiFiOutputBackend.OutputMode.WasapiShared)
                {
                    return false;
                }

                if (IsDsdFile(path))
                {
                    return false; // DSD 走自己的原生 / DoP / PCM 路径
                }

                string? ffmpeg = FindFfmpeg();
                if (string.IsNullOrWhiteSpace(ffmpeg) || !File.Exists(path))
                {
                    return false;
                }

                // 流式源必须知道总长才能给出 Length / "已读尽"判定；探测不到就回退整轨。
                TimeSpan probed = _decoder.ProbeSourceDurationAsync(path).GetAwaiter().GetResult();
                if (probed <= TimeSpan.Zero)
                {
                    StartupLog.Write("[流式] 探测不到源时长，回退整轨路径：" + Path.GetFileName(path));
                    return false;
                }

                // 共享模式按设备混音格式出 PCM（与整轨 BuildSharedPcmArgs 同一口径）
                var mix = HiFiOutputBackend.GetDeviceMixFormat(_devicePreference);
                int rate = mix is (int deviceRate, _, _, _) && deviceRate > 0 ? deviceRate : 48000;
                var format = NAudio.Wave.WaveFormat.CreateIeeeFloatWaveFormat(rate, 2);
                long probedLength = (long)(probed.TotalSeconds * format.AverageBytesPerSecond);
                if (probedLength <= 0)
                {
                    return false;
                }

                Func<TimeSpan, IEnumerable<string>> argsFactory = start => StreamingDecoderArguments(path, start, lengthSeconds, rate);
                NAudio.Wave.WaveFileReader source;
                try
                {
                    source = StreamingWaveReader.OpenAsync(ffmpeg, argsFactory, format, probedLength, TimeSpan.FromSeconds(startSeconds))
                        .GetAwaiter().GetResult();
                }
                catch (Exception openError)
                {
                    StartupLog.Write("[流式] 打开管道失败，回退整轨路径：" + openError.Message);
                    return false;
                }

                StopCore();
                _hifiOut ??= _backendFactory();
                _hifiOut.PlaybackStopped -= Hifi_PlaybackStopped;
                _hifiOut.PlaybackStopped += Hifi_PlaybackStopped;
                _hifiOut.SeamlessTrackChanged -= Hifi_SeamlessTrackChanged;
                _hifiOut.SeamlessTrackChanged += Hifi_SeamlessTrackChanged;
                _hifiOut.PositionChanged -= Hifi_PositionChanged;
                _hifiOut.PositionChanged += Hifi_PositionChanged;
                _hifiOut.SetCrossfade(settings.CrossfadeMs);
                _hifiOut.SetResampleTargetRate(settings.SrcTargetHz);
                _hifiOut.SetSrcQuality(settings.SrcQuality);
                _hifiOut.SetSrcDither(settings.SrcDither);

                // 重开工厂：Resume / seek 时按新位置重开管道（管道不能随机定位）。
                // 同步等待首批数据，与整轨"起播前准备好"的时序一致。
                Func<TimeSpan, NAudio.Wave.WaveFileReader?> reopen = at =>
                {
                    try
                    {
                        return StreamingWaveReader.OpenAsync(ffmpeg, argsFactory, format, probedLength, at)
                            .GetAwaiter().GetResult();
                    }
                    catch (Exception reopenError)
                    {
                        StartupLog.Write("[流式] 重开管道失败：" + reopenError.Message);
                        return null;
                    }
                };

                bool ok = _hifiOut.PlayStreamSource(
                    source,
                    reopen,
                    _outputMode,
                    _devicePreference,
                    seekTo: startSeconds > 0 ? TimeSpan.FromSeconds(startSeconds) : null,
                    initialSharedGain: (float)_userVolume);

                if (!ok)
                {
                    StartupLog.Write("[流式] 输出启动失败，回退整轨路径：" + (_hifiOut.LastError ?? "未知"));
                    try { source.Dispose(); } catch (Exception caught) { StartupLog.WriteException("AudioPlaybackEngine.cs", caught); }
                    return false;
                }

                _lastNativeStartRc = 0;
                Duration = _hifiOut.Duration;
                Position = TimeSpan.Zero;
                _isPlaying = true;
                StartupLog.Write($"[流式] 起播成功 mode={_outputMode} 源={Path.GetFileName(path)} 格式={rate}Hz/32bit float/2ch 探测时长={probed.TotalSeconds:F1}s");
                return true;
            }
            catch (Exception ex)
            {
                // 流式是可选加速路径：任何意外都不许影响正常播放
                StartupLog.Write("[流式] 意外异常，回退整轨路径：" + ex.Message);
                return false;
            }
        }

        /// <summary>流式解码参数：与整轨共享模式同口径（设备混音格式、float32、立体声），
        /// 输出改走管道（pipe:1）而不是 WAV 文件。startSeconds>0 时带 -ss 重开。</summary>
        private static IEnumerable<string> StreamingDecoderArguments(string path, TimeSpan start, double lengthSeconds, int rate)
        {
            yield return "-hide_banner";
            yield return "-nostdin";
            yield return "-loglevel";
            yield return "error";
            if (start > TimeSpan.Zero)
            {
                yield return "-ss";
                yield return start.TotalSeconds.ToString("0.######", System.Globalization.CultureInfo.InvariantCulture);
            }

            yield return "-i";
            yield return path;
            if (lengthSeconds > 0)
            {
                yield return "-t";
                yield return lengthSeconds.ToString("0.######", System.Globalization.CultureInfo.InvariantCulture);
            }

            foreach (string arg in new[] { "-map", "0:a:0", "-vn", "-c:a", "pcm_f32le", "-ar", rate.ToString(System.Globalization.CultureInfo.InvariantCulture), "-ac", "2", "-f", "f32le", "pipe:1" })
            {
                yield return arg;
            }
        }

        /// <summary>用 HiFiOutputBackend 播放转码后的 PCM WAV（WASAPI 独占 / ASIO）。
        /// <paramref name="sourceIsDsd"/> 源文件是 DSD（转 PCM 输出）时置位，链路据此标注 DSD 路径。
        /// <paramref name="tempoShifted"/> 该 WAV 是否经过 atempo 变速（链路据此标注非 bit-perfect）。</summary>
        private bool PlayWavHiFi(string wavPath, bool requireExact = false, bool sourceIsDsd = false, bool dopPayload = false,
            bool tempoShifted = false, TimeSpan? seekTo = null)
        {
            try
            {
                if (_disposed || _startCancellation.IsCancellationRequested) return false;
                StopCore();
                _hifiOut ??= _backendFactory();
                _hifiOut.PlaybackStopped -= Hifi_PlaybackStopped;
                _hifiOut.PlaybackStopped += Hifi_PlaybackStopped;
                _hifiOut.SeamlessTrackChanged -= Hifi_SeamlessTrackChanged;
                _hifiOut.SeamlessTrackChanged += Hifi_SeamlessTrackChanged;
                _hifiOut.PositionChanged -= Hifi_PositionChanged;
                _hifiOut.PositionChanged += Hifi_PositionChanged;

                // 交叉淡化时长取自设置（0 = 无缝硬切，即加此功能前的原行为）
                _hifiOut.SetCrossfade(AppSettingsStore.Load().CrossfadeMs);
                // 采样率升频目标取自设置（0 = 关闭；仅独占模式生效，设备不支持时自动退回）
                AppSettingsState st = AppSettingsStore.Load();
                _hifiOut.SetResampleTargetRate(st.SrcTargetHz);
                _hifiOut.SetSrcQuality(st.SrcQuality);
                _hifiOut.SetSrcDither(st.SrcDither);
                if (_disposed || _startCancellation.IsCancellationRequested) return false;
                bool ok = _hifiOut.PlayWavAsync(wavPath, _outputMode, _devicePreference, seekTo: seekTo, requireExact: requireExact, sourceIsDsd: sourceIsDsd, dopPayload: dopPayload, tempoShifted: tempoShifted,
                    initialSharedGain: (float)_userVolume);
                StartupLog.Write("HiFi播放 mode=" + _outputMode + " 设备=" + (_hifiOut.OutputDeviceName ?? "?") + " (pref=" + (_devicePreference ?? "默认") + ") ok=" + ok + (ok ? "" : " err=" + (_hifiOut.LastError ?? "")));
                if (!ok)
                {
                    _lastNativeStartRc = _hifiOut.LastNativeStartRc;
                    LastError = _hifiOut.LastError ?? "HiFi 输出失败";
                    return false; // 交由上层尝试 MixFormat 回退；均失败时上层再报错。
                }
                _lastNativeStartRc = 0;

                Duration = _hifiOut.Duration;
                Position = _hifiOut.Position;
                _isPlaying = true;
                return true;
            }
            catch (Exception ex)
            {
                LastError = ex.Message;
                RaiseFailed(ex);
                return false;
            }
        }

        /// <summary>取该 DSD 的「整轨 DoP WAV」：命中缓存直接返回；没预加载过则当场把整首装箱完再返回
        /// （后台线程，约 5 秒，转完落进同一个缓存目录，之后就是秒播，可在设置里单独删）。
        /// 返回 null = 这条路不可用（生成失败/异常），调用方回落旧链路。播放侧始终用原 DSF 的曲名与标签。</summary>
        private async Task<string?> EnsureDsdDopWavAsync(string dsf, Action<string>? status)
        {
            try
            {
                if (DsdPreloadService.TryGetCached(dsf, out string cached))
                {
                    StartupLog.Write("[DSD整轨] 命中预加载缓存: " + cached);
                    return cached;
                }

                status?.Invoke("正在预生成 DSD（整轨转 DoP WAV）…");
                var built = await Task.Run(() =>
                {
                    bool ok = DsdPreloadService.Build(dsf, out string w, out string? e);
                    return (Ok: ok, Wav: w, Err: e);
                }).ConfigureAwait(false);

                if (!built.Ok || string.IsNullOrEmpty(built.Wav) || !File.Exists(built.Wav))
                {
                    StartupLog.Write("[DSD整轨] 生成失败，回落旧链路: " + (built.Err ?? "未知") + " | " + dsf);
                    return null;
                }

                StartupLog.Write("[DSD整轨] 已现场生成: " + built.Wav);
                return built.Wav;
            }
            catch (Exception caught)
            {
                StartupLog.WriteException("AudioPlaybackEngine.cs", caught);
                return null;
            }
        }

        private void Hifi_PlaybackStopped()
        {
            _isPlaying = false;
            Position = Duration;
            PlaybackEnded?.Invoke();
        }

        private void Hifi_SeamlessTrackChanged()
        {
            // 由 _hifiOut 无缝切到预加载的下一首；同步当前 Position/Duration 供上层
            Position = TimeSpan.Zero;
            if (_hifiOut != null)
            {
                Duration = _hifiOut.Duration; // 无缝续接后更新为下一首时长，供上层进度条/时长显示
            }

            SeamlessTrackChanged?.Invoke();
        }

        private void Hifi_PositionChanged(TimeSpan pos)
        {
            Position = pos;
            PositionChanged?.Invoke(pos);
        }

        /// <summary>是否为 DSD 文件（DSF/DFF）。会话起播后要用它判断"是直出还是转码"，所以是 internal。</summary>
        internal static bool IsDsdFile(string path)
        {
            string ext = System.IO.Path.GetExtension(path ?? string.Empty).ToLowerInvariant();
            return ext is ".dsf" or ".dff";
        }

        /// <summary>为「设备不认源格式」的重采样回退生成 PCM 采样率候选（从高到低）。
        /// <para>先看源文件真实采样率属于 44.1k 还是 48k 家族，再按 DSD 倍率决定最高档：
        /// DSD64 最高 176.4k、DSD128 最高 352.8k、DSD256 及以上最高 705.6k。
        /// 这样既不会漏掉 48k 家族的 DSD，也不会对 DSD64 白跑一次 352.8k 的整轨转码。</para></summary>
        private static int[] BuildPcmFallbackRates(string sourcePath)
        {
            int baseRate = 44100;
            int maxMult = 8; // 默认按 DSD128 档（352.8k / 384k）

            try
            {
                if (IsDsdFile(sourcePath))
                {
                    uint freq = DsdProbe.ProbeFreqHz(sourcePath);
                    if (freq > 0)
                    {
                        // 判断所属家族：与 48k 精确倍率吻合、且与 44.1k 倍率不吻合才算 48k 家族
                        double r48 = freq / 48000.0;
                        double r441 = freq / 44100.0;
                        bool is48 = Math.Abs(r48 - Math.Round(r48)) < 0.02
                                    && Math.Abs(r441 - Math.Round(r441)) >= 0.02;
                        double mult = is48 ? r48 : r441;
                        baseRate = is48 ? 48000 : 44100;

                        // DSD 倍率 → 合理的 PCM 最高倍率：64→4x、128→8x、256/512→16x
                        maxMult = mult >= 256 ? 16 : (mult >= 128 ? 8 : 4);
                    }
                }
            }
            catch (Exception caught)
            {
                StartupLog.WriteException("AudioPlaybackEngine.cs", caught);
            }

            System.Collections.Generic.List<int> list = new();
            for (int r = baseRate * maxMult; r >= baseRate; r /= 2)
            {
                list.Add(r);
            }

            if (list.Count == 0 || list[list.Count - 1] != baseRate)
            {
                list.Add(baseRate);
            }

            return list.ToArray();
        }

        /// <summary>DSD/DoP 原生直出（内存预读版，ECHO 方案）：后台装箱线程把 DSF 的 1-bit 数据
        /// 封装为 DoP 容器帧写入内存环形缓冲，独占 render 线程只从内存取帧原样直通 DAC（bit-perfect）。
        /// 不落盘、不走磁盘 I/O 实时读，杜绝"边播边从磁盘读/解 DSD"造成的电流音/卡顿。
        /// 守卫（DSF/DSD64-256/1-2 声道/独占或 ASIO/DSP 全关）在 HiFiOutputBackend.PlayDsdAsync 内，
        /// 任一不满足即返回 false，由上层转 PCM 回退。</summary>
        private async Task<bool> TryPlayDsdPreloadAsync(string dsdPath, Action<string>? status)
        {
            try
            {
                if (!File.Exists(dsdPath))
                {
                    RaiseFailed(new Exception("DSD 文件不存在：" + dsdPath));
                    return false;
                }

                status?.Invoke("DSD 缓冲直出：解析容器…");
                // 同步在调用线程初始化 WASAPI 独占 + DoP 内存源（与 PCM 路径一致，避免 MTA 线程跨线程用 COM 报错）；
                // 真正费时的 DSD 读取/封装由 DoP24LeSource 后台装箱线程承担，不阻塞 UI。
                bool played = PlayDsdHiFi(dsdPath, _devicePreference);
                // 播放已启动（含起播预缓冲就绪）→ 清除顶部"解析容器"占位提示，避免整曲残留误导"一直在边解边播"
                if (played)
                {
                    status?.Invoke("");
                }
                StartupLog.Write("DSD 内存预读→独占直通: " + dsdPath + " ok=" + played
                    + (played ? "" : " err=" + (LastError ?? "")));
                return played;
            }
            catch (Exception ex)
            {
                LastError = ex.Message;
                RaiseFailed(ex);
                return false;
            }
        }

        /// <summary>走 HiFiOutputBackend 的 DSD/DoP 内存预读直出（requireExact，禁降级）。
        /// 按当前输出模式分派：独占 = DoP 容器原样直通；ASIO = 专用 32bit 装箱。</summary>
        private bool PlayDsdHiFi(string dsdPath, string? deviceId)
        {
            try
            {
                if (_disposed || _startCancellation.IsCancellationRequested) return false;
                StopCore();
                _hifiOut ??= _backendFactory();
                _hifiOut.PlaybackStopped -= Hifi_PlaybackStopped;
                _hifiOut.PlaybackStopped += Hifi_PlaybackStopped;
                _hifiOut.SeamlessTrackChanged -= Hifi_SeamlessTrackChanged;
                _hifiOut.SeamlessTrackChanged += Hifi_SeamlessTrackChanged;
                _hifiOut.PositionChanged -= Hifi_PositionChanged;
                _hifiOut.PositionChanged += Hifi_PositionChanged;

                if (_disposed || _startCancellation.IsCancellationRequested) return false;
                bool ok = _hifiOut.PlayDsdAsync(dsdPath, deviceId, seekTo: null, mode: _outputMode);
                if (!ok)
                {
                    LastError = _hifiOut.LastError ?? "DSD 内存直出失败";
                    return false;
                }

                Duration = _hifiOut.Duration;
                Position = TimeSpan.Zero;
                _isPlaying = true;
                return true;
            }
            catch (Exception ex)
            {
                LastError = ex.Message;
                RaiseFailed(ex);
                return false;
            }
        }

        /// <summary>
        /// 尝试开一条 ASIO 原生 DSD 播放会话。失败一律返回 false 并把原因写进日志，
        /// 由调用方回退到 DoP / PCM；绝不半途留下占着设备的驱动。
        /// </summary>
        private bool TryStartNativeDsd(string path, Action<string>? status, double startSeconds = 0, double lengthSeconds = 0)
        {
            if (_outputMode != HiFiOutputBackend.OutputMode.Asio)
            {
                _lastNativeDsdError = "原生 DSD 只支持 ASIO 输出（请到音频设置把输出模式切到 ASIO）";
                return false;
            }

            string[] drivers;
            try { drivers = NAudio.Wave.Asio.AsioDriver.GetAsioDriverNames(); }
            catch (Exception ex) { _lastNativeDsdError = "枚举 ASIO 驱动失败：" + ex.Message; return false; }
            if (drivers.Length == 0)
            {
                _lastNativeDsdError = "本机没有注册 ASIO 驱动（请安装 DAC 厂商的 USB 驱动）";
                return false;
            }

            string driver = drivers.FirstOrDefault(n => string.Equals(n, _devicePreference, StringComparison.OrdinalIgnoreCase))
                ?? drivers.FirstOrDefault(n => n.IndexOf("FiiO", StringComparison.OrdinalIgnoreCase) >= 0)
                ?? drivers[0];

            // 同格式无缝：已有会话且新曲目的容器 / 倍率 / 声道 / 位序一致时直接换源，
            // ring 存货不清、驱动不重开，字节流首尾相接。不同倍率必须重开 ASIO，必然有间隙。
            if (_nativeDsd != null && !_disposed)
            {
                try
                {
                    var header = DsdNativeReader.Peek(path);
                    if (_nativeDsd.CanAcceptSeamless(header)
                        && _nativeDsd.ReplaceSource(path, startSeconds, lengthSeconds))
                    {
                        Duration = _nativeDsd.Duration;
                        Position = TimeSpan.Zero;
                        _isPlaying = true;
                        _nativeChainFormat.SourceFileDescription = _nativeDsd.FormatDescription;
                        StartupLog.Write("[DSD原生] 同格式续接（驱动未重开）: " + Path.GetFileName(path));
                        return true;
                    }
                }
                catch (Exception ex)
                {
                    StartupLog.Write("[DSD原生] 无缝判定失败，改走重建会话：" + ex.Message);
                }
            }

            // ASIO 驱动是独占的：必须先把现有 HiFi 输出整个释放，否则 native Open 会失败。
            // 退订事件，避免 Dispose 过程中的 PlaybackStopped 被误当成「播完」触发自动切歌。
            StopNativeDsd();
            StopCore();
            if (_hifiOut != null)
            {
                _hifiOut.PlaybackStopped -= Hifi_PlaybackStopped;
                _hifiOut.SeamlessTrackChanged -= Hifi_SeamlessTrackChanged;
                _hifiOut.PositionChanged -= Hifi_PositionChanged;
                _hifiOut.Dispose();
                _hifiOut = null;
            }

            status?.Invoke("正在以 ASIO 原生 DSD 输出…");
            var session = new DsdNativePlaybackSession();
            session.PositionChanged += pos => { Position = pos; PositionChanged?.Invoke(pos); };
            session.PlaybackEnded += () => { _isPlaying = false; Position = Duration; PlaybackEnded?.Invoke(); };
            session.TrackChanged += () =>
            {
                // 会话内部完成字节级换源（预载的下一首），驱动没重开。
                // 这里推进曲目状态，交给 PlaybackSession 消费 _preloadedItem 去更新界面。
                Duration = session.Duration;
                Position = TimeSpan.Zero;
                _isPlaying = true;
                _nativeChainFormat.SourceFileDescription = session.FormatDescription;
                SeamlessTrackChanged?.Invoke();
            };
            if (!session.Start(path, driver, startSeconds, lengthSeconds))
            {
                _lastNativeDsdError = session.LastError ?? "未知原因";
                session.Dispose();
                return false;
            }

            _nativeDsd = session;
            _lastNativeDsdError = null;
            _nativeChainFormat.Reset();
            _nativeChainFormat.HasSession = true;
            _nativeChainFormat.IsDsdPath = true;
            _nativeChainFormat.SharedMode = false;
            _nativeChainFormat.TempoShifted = false;
            _nativeChainFormat.DspChainActive = false;
            _nativeChainFormat.Outcome = TranscodeOutcome.SameFormat;
            _nativeChainFormat.Device = DevicePath.Lossless;
            _nativeChainFormat.SourceFileDescription = session.FormatDescription;
            _nativeChainFormat.DeviceEndpointName = driver;
            Duration = session.Duration;
            Position = TimeSpan.Zero;
            _isPlaying = true;
            return true;
        }

        private void StopNativeDsd()
        {
            var session = _nativeDsd;
            _nativeDsd = null;
            _nativeChainFormat.Reset();
            if (session == null) return;
            try { session.Stop(); session.Dispose(); }
            catch (Exception ex) { StartupLog.Write("[DSD原生] 清理会话失败：" + ex.Message); }
        }

        private void CleanupTempWav()
        {
            if (_lastTempWav != null)
            {
                try
                {
                    File.Delete(_lastTempWav);
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("AudioPlaybackEngine.cs", caught); }

                _lastTempWav = null;
            }
        }

        public void Pause()
        {
            if (QueueEchoCommand(player => player.PauseAsync(), playing: false)) return;
            if (_nativeDsd != null)
            {
                _nativeDsd.Pause();
                _isPlaying = false;
                return;
            }

            _hifiOut?.Pause();
            _isPlaying = false;
        }

        public void Resume()
        {
            if (QueueEchoCommand(player => player.ResumeAsync(), playing: true)) return;
            if (_nativeDsd != null)
            {
                _nativeDsd.Resume();
                _isPlaying = _nativeDsd.IsPlaying;
                return;
            }

            _hifiOut?.Resume();
            _isPlaying = _hifiOut?.IsPlaying == true;
        }

        public void Seek(TimeSpan position)
        {
            if (QueueEchoCommand(player => player.SeekAsync(position.TotalSeconds))) return;
            if (_nativeDsd != null)
            {
                _nativeDsd.Seek(position);
                Position = position;
                return;
            }

            _hifiOut?.Seek(position);
            Position = position;
        }

        public void Stop()
        {
            CancelEchoRecovery();
            CloseEcho();
            // 播完正在等同格式续接时别销毁会话：上层「播完 → 切下一首」常会先走一次 Stop，
            // 一销毁就只剩重建，DAC 会在 DSD→PCM→DSD 之间切换并发出异响。
            if (_nativeDsd == null || !_nativeDsd.IsAwaitingNext)
            {
                StopNativeDsd();
            }
            _hifiOut?.Stop();
            _isPlaying = false;
            Position = TimeSpan.Zero;
        }

        private double _userVolume = 1.0;

        // Save the software gain without touching the previous output or the device master volume.
        internal void SetSharedStartVolume(double volume)
        {
            if (_outputMode == HiFiOutputBackend.OutputMode.WasapiShared)
                _userVolume = Math.Clamp(volume, 0.0, 1.0);
        }

        /// <summary>音量 0..1：HiFi 输出走后端音量（软音量=DSP 采样级增益；否则端点音量）。</summary>
        public void SetVolume(double volume)
        {
            _userVolume = Math.Clamp(volume, 0.0, 1.0);
            if (EchoActive)
            {
                if (EchoOutputMode == HiFiOutputBackend.OutputMode.WasapiShared || SoftwareVolumeEnabled)
                    _ = QueueEchoCommand(player => player.SetVolumeAsync((float)_userVolume));
                return;
            }
            if (_nativeDsd != null)
            {
                // DSD 是 1-bit 码流，线性缩放等于破坏编码 → 满耳噪声。原生路径强制旁路软件音量。
                StartupLog.Write("[DSD原生] 软件音量在原生 DSD 下不可用，请调 DAC / 系统音量");
                return;
            }

            _hifiOut?.SetVolume((float)_userVolume);
        }

        /// <summary>HiFi 软件音量开关（设置页"HiFi 软件音量"）。开启后独占/ASIO 下滑块走 DSP 采样级衰减（失去 bit-perfect）。</summary>
        public bool SoftwareVolumeEnabled
        {
            get => _hifiOut?.SoftwareVolumeEnabled ?? false;
            set
            {
            }
        }

        /// <summary>软件音量是否真正生效中（开关开 + 独占/ASIO + 非 DSD 直出 + 音量≠100%）。直通徽标提示用。</summary>
        public bool IsSoftwareVolumeActive => EchoActive ? _userVolume < 1.0 : _hifiOut?.IsSoftwareVolumeActive ?? false;

        /// <summary>设置源音频实际时长（元数据/TagLib）。HiFi 引擎用它作为进度/播完上限，规避 DSD 转 PCM 尾部 padding 导致时长越界。</summary>
        public void SetSourceDuration(TimeSpan sourceDuration)
        {
            _hifiOut?.SetSourceDuration(sourceDuration);
        }

        /// <summary>预加载下一首到无缝源（HiFi 独占/ASIO/共享，同格式字节级续接）。返回是否采纳为无缝预加载。</summary>
        public Task<bool> PrepareNextSeamless(string nextWavPath)
            => Task.FromResult(_hifiOut?.PrepareNextSeamless(nextWavPath) ?? false);

        /// <summary>原生 DSD 专用无缝预载：不转 PCM WAV，直接把下一首 DSD 交给会话预打开。</summary>
        public bool IsNativeDsdActive => _nativeDsd != null;

        public Task<bool> PrepareNextDsdAsync(string path, double startSeconds = 0, double lengthSeconds = 0)
            => Task.FromResult(_nativeDsd?.PrepareNext(path, startSeconds, lengthSeconds) ?? false);

        /// <summary>用 ffmpeg 探测源文件真实音轨时长（秒）。失败返回 0。
        /// 用于 DSD 转 PCM 时长可能被转码 WAV 尾部 padding 拉长的可靠源时长。</summary>
        public async System.Threading.Tasks.Task<TimeSpan> ProbeSourceDurationAsync(string path)
        {
            return await _decoder.ProbeSourceDurationAsync(path).ConfigureAwait(false);
        }

        /// <summary>确保曲目已转码为缓存 WAV，返回缓存路径（供无缝预加载复用；失败返回 null）。</summary>
        public async Task<string?> EnsureCachedWavAsync(string path, Action<string>? status = null, double startSeconds = 0, double lengthSeconds = 0)
        {
            return await _decoder.EnsureCachedWavAsync(path, _outputMode, _devicePreference, status, startSeconds, lengthSeconds).ConfigureAwait(false);
        }

        /// <summary>设备主音量标量 0..1；未知返回 -1。</summary>
        public float GetDeviceVolume()
        {
            return IsHiFiMode ? (_hifiOut?.GetDeviceVolume() ?? -1f) : -1f;
        }

        /// <summary>暂停前记录的真实设备主音量（供恢复时回到该值）。</summary>
        public float GetPausedDeviceVolume()
        {
            return IsHiFiMode ? (_hifiOut?.GetPausedDeviceVolume() ?? -1f) : -1f;
        }

        /// <summary>应用 10 段均衡器增益（dB，-12..12）；null 表示旁路（移除 EQ 效果）。</summary>
        public void SetEqualizer(double[]? gainsDb)
        {
            // EQ 统一由 HiFi 后端的 DSP 链处理（ASIO/共享 NAudio/原生 WASAPI 独占均可，非 bit-perfect）。
            _hifiOut?.SetEqualizer(gainsDb);
        }

        /// <summary>应用动态 EQ 曲线状态（DSP 面板用，band 列表 + preamp）。null / 无效果表示直通。播放中实时生效。</summary>
        public void SetEqCurve(EqCurveState? curve)
        {
            _hifiOut?.SetEqCurve(curve);
            QueueEchoEq(curve);
        }

        /// <summary>设置声道平衡（HiFi 输出的统一 DSP 链；独占/共享/ASIO 均生效，非 bit-perfect）。</summary>
        public void SetChannelBalance(ChannelBalanceState? state)
        {
            _hifiOut?.SetChannelBalance(state);
            QueueEchoChannelBalance(state);
        }

        /// <summary>设置 DSP 机架（8 模块顺序 + 压缩器 / 立体声场 / 声道矩阵）。
        /// 持久化到 dsp-rack.json 并实时下发内核；未播放时仅存状态，下次播放会话应用。</summary>
        public void SetRack(RackState rack)
        {
            _hifiOut?.SetRack(rack);
            QueueEchoRack(rack);
        }

        /// <summary>压缩器当前增益衰减（dB，正数）。未播放 / 未接 DSP 链时返回 0。</summary>
        public float CompressorGainReductionDb => _hifiOut?.CompressorGainReductionDb ?? 0f;

        /// <summary>设置安全限幅/余量（HiFi 输出的统一 DSP 链）。</summary>
        public void SetSafety(DspSafetyState? state)
        {
            _hifiOut?.SetSafety(state);
            QueueEchoSafety(state);
        }

        /// <summary>设置房间校正（卷积 FIR）。播放中实时生效。</summary>
        public void SetRoomCorrection(RoomCorrectionState? state)
        {
            _hifiOut?.SetRoomCorrection(state);
            QueueEchoRoomCorrection(state);
        }

        /// <summary>设置 ReplayGain（响度归一化）。播放中实时生效（10ms 平滑渐变）。</summary>
        public void SetReplayGain(ReplayGainState? state, double trackGainDb, double albumGainDb, double peak)
        {
            if (!TrySetEchoReplayGain(state)) _hifiOut?.SetReplayGain(state, trackGainDb, albumGainDb, peak);
        }

        private void ApplyTrackReplayGain(ReplayGainState state, (double TrackGainDb, double AlbumGainDb, double Peak) tags)
        {
            if (_hifiOut == null && state.Mode != ReplayGainMode.Off) _hifiOut = _backendFactory();
            _hifiOut?.SetReplayGain(state, tags.TrackGainDb, tags.AlbumGainDb, tags.Peak);
        }

        private void StopCore()
        {
            StopNativeDsd();
            _isPlaying = false;
            Position = TimeSpan.Zero;
            Duration = TimeSpan.Zero;
        }

        public void Dispose()
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
            CancelEchoRecovery();
            CloseEcho();
            StopCore();
            _hifiOut?.Dispose();
            _hifiOut = null;
            CleanupTempWav();
        }
    }
}
