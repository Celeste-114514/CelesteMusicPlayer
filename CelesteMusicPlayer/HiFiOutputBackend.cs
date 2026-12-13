using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using NAudio.CoreAudioApi;
using NAudio.Wave;
using NAudio.Wave.SampleProviders;

namespace CelesteMusicPlayer
{
    /// <summary>HiFi 独占输出后端（NAudio）：WASAPI Exclusive / ASIO，从 PCM WAV 流式输出。</summary>
    public sealed partial class HiFiOutputBackend : IDisposable
    {
        /// <summary>输出模式。</summary>
        public enum OutputMode
        {
            /// <summary>WASAPI 共享模式（对照用，走系统混音器）。</summary>
            WasapiShared,

            /// <summary>WASAPI 独占模式（绕开系统混音器，HiFi 首选）。</summary>
            WasapiExclusive,

            /// <summary>ASIO（专有声卡驱动）。</summary>
            Asio,
        }

        private readonly IPlaybackPulse _positionTimer;
        private readonly Func<IWavePlayer>? _sharedOutputFactory;
        // 用 WaveFileReader（IWaveProvider）直出源 PCM，保证严格样本直通（bit-perfect），
        // 且不依赖 ACM（AudioFileReader 读 24bit 等需 ACM，缺 driver 会抛 "NoDriver calling acmFormatSuggest"）。
        private WaveFileReader? _waveFile;
        private IWavePlayer? _output; // WasapiOut 或 AsioOut
        // ---------- ASIO STA 宿主（2026-09-23）----------
        // ASIO 驱动 COM 铁律：FiiO ASIO Driver 这类 Apartment 线程模型的组件，
        // 激活（CoCreateInstance）线程必须是 STA。NAudio AsioOut 的构造函数
        // 就 Activator.CreateInstance 激活驱动 COM（GetAsioDriverByName），
        // 而播放链路全程 ConfigureAwait(false)，构造/Init/Play 实际都跑在
        // 线程池（MTA）→ 必报 "Unable to instantiate ASIO. Check if STAThread is set"。
        // 解法：常驻一条 STA 专线线程，AsioOut 全生命周期（构造/Init/Play/Stop/Dispose）
        // 都 post 到该线程串行执行；空闲时抽干 STA 消息队列
        // （COM 跨单元封送到本线程的调用、部分驱动的窗口消息都靠消息泵递送）。
        private System.Threading.Thread? _asioThread;
        private readonly object _asioLock = new();
        private readonly BlockingCollection<AsioJob?> _asioQueue = new(); // null = 毒丸（请求关停）
        private volatile bool _asioHostShutdown;
        private readonly System.Threading.ManualResetEventSlim _asioThreadStarted = new(false);
        // 本次 ASIO 会话喂源是否被 24-in-32 容器扩容（AsioSource 置位）：仅设备端诚实展示用
        private volatile bool _asioWiden24;
        private SeamlessWaveProvider? _seamless; // NAudio 输出（共享/ASIO）的无缝续接源（当前+下一首）
        private double[]? _eqGains; // (旧) 10 段 EQ 增益(dB)，独立 EQ 窗口用
        private EqCurveState? _eqCurve; // 动态 EQ 曲线状态（DSP 面板用）
        private ChannelBalanceState? _channelBalance; // 声道平衡状态
        private DspSafetyState? _safety; // 安全限幅/余量状态
        // DSP 机架状态（dsp-rack.json）：模块顺序 + 压缩器/立体声场/声道矩阵（Stage B/C）。
        // 启动时加载，播放会话构建时下发内核；播放中可实时改（原子接口，下一音频块生效）。
        private RackState _rack = DspRackStore.Load();
        private int _crossfadeMs; // 交叉淡化时长（毫秒），0 = 关闭（保持无缝硬切）
        private int _resampleTargetHz; // 采样率升频目标（Hz），0 = 关闭
        private string _srcQuality = ResamplingSourceProvider.QualityBalanced; // SRC 质量档位
        private string _srcDither = ResamplingSourceProvider.DitherOff; // SRC 量化前抖动
        private string _srcStateDescription = ""; // 最近一次播放的 SRC 实际状态描述（源率→目标率/未升频原因）
        // 输出缓冲区大小（毫秒）：越小越跟手，越大越抗卡顿。
        // 从已保存设置初始化（2026-09-23 修）：后端是"首次播放时才惰性创建"的，而音频面板在
        // 窗口加载前就完成了初始化并调用 SetOutputBufferMs——那时 _audioEngine 还是 null，
        // 空安全调用被静默跳过，导致用户设的 300/500ms 从未生效，DSD 独占一直跑在默认 100ms。
        private int _outputBufferMs = ReadSavedOutputBufferMs();

        private static int ReadSavedOutputBufferMs()
        {
            try
            {
                int v = AppSettingsStore.Load().OutputBufferMs;
                return v < 20 ? 20 : (v > 500 ? 500 : v);
            }
            catch
            {
                return 100;
            }
        }
        private ManagedDspSourceProvider? _dspProvider; // 统一 DSP 链（EQ→声道平衡→限幅），NAudio 与独占共用
        // ReplayGain 响度归一化（缓存到新建链，保证换歌/重播也生效）
        private ReplayGainState? _rgState;
        private double _rgTrackDb, _rgAlbumDb, _rgPeak = 1.0;
        private RoomCorrectionState? _roomCorrection; // 房间校正（卷积 FIR）状态
        private IExclusiveOutput? _native; // 独占输出器（WasapiExclusive 模式）：NativeCoreOutput（原生内核，唯一项；ECHO 内核选项 2026-10-16 已删）
        private bool _useNative; // 当前播放是否走原生独占输出
        private bool _isDsd;     // 当前是否 DSD/DoP 直出（独占 + 禁降级）
        private bool _isDopWav;  // 当前是否「整轨 DoP 容器 WAV」直读：内容是 DoP 帧流的 PCM WAV，独占下绕过 DSP 直通
                                 // （容器可协商为 24-in-32，样本值逐位一致，DoP 标记不受影响）。
                                 // 与 _isDsd 分开：本路径的源是普通 WAV 文件（走 OpenWaveSource/SeamlessWaveProvider），
                                 // 位置换算一律走通用帧计数，绝不能混进 _dsdSource 的 DoP 游标逻辑。
        private DoP24LeSource? _dsdSource; // DSD/DoP 数据源（仅向独占/ASIO 通道喂 DoP24 容器帧）
        private AsioFeederProvider? _asioFeeder; // ASIO 喂料器（复刻 foobar 架构：驱动回调只 memcpy、备货线程填 ring）；
                                                 // null=关设置或旧直读路径。详见 AsioFeederProvider 类注释。
        private double _lastDsdPrefillLogSec = double.NegativeInfinity; // 限频 DSD ring 欠载诊断日志
        private double _lastAsioUnderrunLogSec = double.NegativeInfinity; // 限频 ASIO 喂料器欠载诊断日志
        private MMDevice? _device;     // 用于调设备/系统主音量（WASAPI）；ASIO 无统一接口为 null
        private bool _isPlaying;

        // 立体声采样捕获（李萨如用）的"意图"。
        // 之前只有一次性命令：切到终端页时开的标志，只作用于当时存在的 _dspProvider；
        // 而 _dspProvider 是每次开播/切歌新建的（PlayWavAsync 里 BuildDspProvider），
        // 新建后标志丢失 → 李萨如永远取不到 L/R 样本，只能画"无信号"对角线。
        // 现在记住意图，建链后统一重放，任何先后顺序都能生效。
        private bool _stereoCaptureWanted;
        private TimeSpan _pausedPosition;
        private TimeSpan? _pendingSeekTarget; // DSD/native 播放中 seek 的待消费目标：防止 updatePosition/Pause 用旧的 FramesWritten 把它覆盖掉（否则选进度后进度条不变/从头重播）
        private float _resumeVolume = 1f;
        private bool _softVolumeEnabled; // HiFi 软件音量开关（设置页）：独占/ASIO 下滑条走 DSP 采样级衰减；DSD/DoP 直出时无效
        private float _pausedDeviceVol = -1f; // 暂停瞬间记录的真实设备主音量（供恢复回到该值，避免误用 0.02 防爆音残留）
        private string? _activeWavPath;
        private bool _activeRequireExact;
        private bool _activeSourceIsDsd;
        private bool _activeDopPayload;
        private bool _activeTempoShifted;
        private long _nativePosBaselineFrames; // 原生独占下当前曲目起始帧基准（用于按曲目换算相对进度，避免跨曲累加）
        private OutputMode _activeMode;
        private string? _activeDeviceId;

        /// <summary>当前是否正处于 DSD/DoP 直出（守卫全过且输出已起播）。
        /// 徽标/文案据此结构化标志位判断，不从设置反推——守卫拒绝（DFF/DST/DSD512/多声道/
        /// 共享模式/DSP 未关）回退 PCM 时此标志为 false。
        /// 「整轨 DoP 容器 WAV 直读」也算直出：字节内容同样是 DoP 帧流、同样独占原样直通。</summary>
        public bool IsDsdDirectOut => _isDsd || _isDopWav;

        /// <summary>播放位置变化（约 200ms 一次）。</summary>
        public event Action<TimeSpan>? PositionChanged;

        /// <summary>文件播放结束。</summary>
        public event Action? PlaybackStopped;

        /// <summary>共享/ASIO 无缝切到下一首（上层需更新标题/时长并继续预加载下下首）。</summary>
        public event Action? SeamlessTrackChanged;

        /// <summary>失败（初始化/打开/输出）。</summary>
        public event Action<Exception>? Failed;

        /// <summary>Creates the playback clock using the host adapter or a headless context clock.</summary>
        public HiFiOutputBackend() : this(null) {}
        internal HiFiOutputBackend(Func<IWavePlayer>? sharedOutputFactory)
        {
            _sharedOutputFactory = sharedOutputFactory;
            _positionTimer = PlaybackPulseFactory.Create(UpdatePosition);
        }

        public bool IsPlaying => _isPlaying;

        public TimeSpan Duration { get; private set; }

        public TimeSpan Position { get; private set; }

        // 源音频实际时长（来自元数据/TagLib）。非 0 时优先用它作为 Duration 上限，
        // 避免 DSD 转 PCM 后 WAV 尾部 padding 让进度条越过源时长。
        private TimeSpan _sourceDuration;

        /// <summary>设置源音频实际时长（可覆盖转码 WAV 计算出的更长时长，如 DSD 转 PCM 带尾部）。</summary>
        public void SetSourceDuration(TimeSpan duration)
        {
            _sourceDuration = duration > TimeSpan.Zero ? duration : TimeSpan.Zero;
            if (_sourceDuration > TimeSpan.Zero && (Duration <= TimeSpan.Zero || _sourceDuration < Duration))
            {
                Duration = _sourceDuration;
            }
        }

        /// <summary>设置 10 段 EQ 增益（dB，-12..12）。null / 全 0 表示直通（bit-perfect）。播放中实时生效。</summary>
        public void SetEqualizer(double[]? gainsDb)
        {
            _eqGains = gainsDb == null ? null : (double[])gainsDb.Clone();
            _eqCurve = null; // 旧窗口与 DSP 面板互斥占用 EQ
            _dspProvider?.UpdateEq(_eqGains);
        }

        /// <summary>设置动态 EQ 曲线状态（DSP 面板用，band 列表 + preamp）。null / 无效果表示直通。播放中实时生效（整数组原子替换）。</summary>
        public void SetEqCurve(EqCurveState? curve)
        {
            _eqCurve = curve?.Clone();
            _eqGains = null; // DSP 面板与旧窗口互斥占用 EQ
            _dspProvider?.UpdateEqCurve(_eqCurve);
        }

        /// <summary>设置声道平衡状态。null / 未启用表示直通。播放中实时生效。</summary>
        public void SetChannelBalance(ChannelBalanceState? state)
        {
            _channelBalance = state?.Clone();
            _dspProvider?.UpdateChannel(_channelBalance);
        }

        /// <summary>设置安全限幅/余量状态。播放中实时生效。</summary>
        public void SetSafety(DspSafetyState? state)
        {
            _safety = state?.Clone();
            _dspProvider?.UpdateSafety(_safety);
        }

        /// <summary>设置房间校正（卷积 FIR）。播放中实时生效（加载 IR 可能短暂卡顿一次）。</summary>
        public void SetRoomCorrection(RoomCorrectionState? state)
        {
            _roomCorrection = state?.Clone() ?? null;
            _dspProvider?.SetRoomCorrection(_roomCorrection);
        }

        /// <summary>设置 DSP 机架状态（模块顺序 + 压缩器/立体声场/声道矩阵）。持久化到
        /// dsp-rack.json 并实时下发内核（顺序/参数均为原子接口，下一音频块生效）。</summary>
        public void SetRack(RackState rack)
        {
            _rack = (rack ?? new RackState()).Clone();
            DspRackStore.Save(_rack);
            ApplyRack(_dspProvider);

            // B4：机架变化（压缩器 / 声场 / 矩阵 / 模块顺序）= 链路事件。
            // 后台线程调用：RecordEventDedup 自带 lock，线程安全；面板刷新靠它自己的节拍。
            AudioSignalPath.RecordEventDedup("rack", "dsp", "机架：" + DescribeRackForChain(_rack));
        }

        /// <summary>机架一句话摘要（给链路面板的输出记录用）。</summary>
        private static string DescribeRackForChain(RackState rack)
        {
            var parts = new System.Collections.Generic.List<string>();
            if (rack.Compressor.IsActive)
            {
                parts.Add("压缩器");
            }

            if (rack.StereoField.IsActive)
            {
                parts.Add("立体声场");
            }

            if (rack.Matrix.IsActive)
            {
                parts.Add("声道矩阵");
            }

            return parts.Count == 0 ? "三模块全部关闭" : string.Join("、", parts) + " 生效";
        }

        /// <summary>
        /// B4：设备端协商结果 = 链路事件。三条起播通路（原生独占 / 共享·ASIO / DSD）都调它。
        /// 后台线程调用；内容去重，重复起播同格式不会刷屏。
        /// </summary>
        private void NoteChainNegotiation()
        {
            try
            {
                string fmt = ChainFormat.DeviceOutput?.Describe() ?? "未拿到设备端格式";
                string path = ChainFormat.Device switch
                {
                    DevicePath.Lossless => "直通",
                    DevicePath.Degraded => "容器转换",
                    DevicePath.Resampled => "设备端转换",
                    _ => "未判定"
                };
                AudioSignalPath.RecordEventDedup("negotiate", "negotiate", $"设备端协商：{fmt}（{path}）");
            }
            catch (Exception caught)
            {
                StartupLog.WriteException("HiFiOutputBackend.NoteChainNegotiation", caught);
            }
        }

        /// <summary>压缩器当前增益衰减（dB，正数）。未播放 / DSP 链未构建时返回 0。</summary>
        public float CompressorGainReductionDb => _dspProvider?.CompressorGainReductionDb ?? 0f;

        /// <summary>把机架状态下发到内核（provider 存在时）。provider 为 null（未播放）时
        /// 仅保存状态，下次播放会话构建 BuildDspProvider 时应用。</summary>
        private void ApplyRack(ManagedDspSourceProvider? dsp)
        {
            if (dsp == null)
            {
                return;
            }

            dsp.ApplyRack(_rack);
        }

        /// <summary>设置交叉淡化时长（毫秒）。0 = 关闭（无缝硬切）。
        /// 仅对自动连续播放的自然换曲生效（手动切歌会重建会话，不淡化）。播放中调用立即生效。</summary>
        public void SetCrossfade(int milliseconds)
        {
            _crossfadeMs = milliseconds > 0 ? milliseconds : 0;
            _seamless?.SetCrossfade(_crossfadeMs);
        }

        /// <summary>当前交叉淡化时长（毫秒，0=关闭）。</summary>
        public int CrossfadeMs => _crossfadeMs;

        /// <summary>设置采样率升频目标（Hz）。0 = 关闭。
        /// 仅对独占模式生效（共享模式系统混音器会再重采样、ASIO 设备采样率固定无法查询）；
        /// 设备在独占下不支持目标采样率时自动退回不升频。播放中调用只保存，下次开播生效
        /// （SRC 改变输出格式，必须重建播放会话，无法实时切换）。</summary>
        public void SetResampleTargetRate(int hz)
        {
            _resampleTargetHz = hz > 0 ? hz : 0;
        }

        /// <summary>当前升频目标采样率（Hz，0=关闭）。</summary>
        public int ResampleTargetHz => _resampleTargetHz;

        /// <summary>输出缓冲区大小（毫秒）。共享模式（NAudio WasapiOut）与独占模式（原生 WASAPI 事件驱动）均生效，
        /// 下次开播生效。越小越跟手（低延迟），越大越抗卡顿/爆音；合法范围 20~500ms，越界自动夹回。</summary>
        public int OutputBufferMs
        {
            get => _outputBufferMs;
            set => _outputBufferMs = value < 20 ? 20 : (value > 500 ? 500 : value);
        }

        /// <summary>设置 SRC 质量档位（lowlatency/balanced/transparent）。下次开播生效。</summary>
        public void SetSrcQuality(string quality)
        {
            if (quality is ResamplingSourceProvider.QualityLowLatency
                or ResamplingSourceProvider.QualityBalanced
                or ResamplingSourceProvider.QualityTransparent)
            {
                _srcQuality = quality;
            }
        }

        /// <summary>设置 SRC 量化前抖动（off/tpdf/highpass/ns5）。下次开播生效。</summary>
        public void SetSrcDither(string dither)
        {
            if (dither is ResamplingSourceProvider.DitherOff
                or ResamplingSourceProvider.DitherTpdf
                or ResamplingSourceProvider.DitherHighpass
                or ResamplingSourceProvider.DitherNs5)
            {
                _srcDither = dither;
            }
        }

        /// <summary>最近一次播放的 SRC 实际状态描述（如 "44.1k→96k" / "未升频（目标低于源）" / "未升频（设备不支持 96k）" / "SRC 关闭"）。</summary>
        public string SrcStateDescription => _srcStateDescription;

        /// <summary>设置 ReplayGain（响度归一化）。播放中实时生效（10ms 平滑）。</summary>
        public void SetReplayGain(ReplayGainState? state, double trackGainDb, double albumGainDb, double peak)
        {
            _rgState = state?.Clone();
            _rgTrackDb = trackGainDb;
            _rgAlbumDb = albumGainDb;
            _rgPeak = peak;
            _dspProvider?.SetReplayGain(state, trackGainDb, albumGainDb, peak);
        }

        /// <summary>DSP 总旁路（A/B 对比）：开 = 跳过全部 DSP 使输出 bit-perfect，设置全部保留。
        /// 播放中实时切换（下一次 Read 生效）。</summary>
        public void SetBypassAll(bool bypass) => _dspProvider?.SetBypassAll(bypass);

        /// <summary>
        /// 实时变速（2026-10-15，用户拍板"拖动即时变声"）。UI 线程调；
        /// 播放中新倍率下一个音频块即生效——不重载、不重转码、不断音。
        /// 倍率记在本对象：播放会话会重建 provider，届时自动重新灌入。
        /// </summary>
        public void SetPlaybackSpeed(double rate, bool preservePitch)
        {
            _speedRate = Math.Clamp(rate, 0.5, 2.0);
            _speedPreservePitch = preservePitch;
            _dspProvider?.SetPlaybackSpeed(_speedRate, preservePitch);
        }

        /// <summary>变速是否正接管取数（倍率≠1 或正在排空 FIFO）。</summary>
        public bool SpeedActive => _dspProvider?.SpeedActive == true;

        /// <summary>
        /// AB 循环（2026-10-16）：A/B 两点（秒）+ 开关。范围记在本对象，播放会话重建时
        /// 自动重新灌给新的 SeamlessWaveProvider（和变速同一个套路）。
        /// 实现在数据源里回绕（采样级精确），共享/独占/ASIO 全覆盖。
        /// </summary>
        public void SetAbLoop(double startSec, double endSec, bool active)
        {
            _abLoopStartSec = startSec;
            _abLoopEndSec = endSec;
            _abLoopActive = active && endSec > startSec;
            _seamless?.SetLoopRange(_abLoopStartSec, _abLoopEndSec, _abLoopActive);
        }

        /// <summary>AB 循环是否激活（UI 用来跳过无缝预载——循环里不该切下一首）。</summary>
        public bool IsAbLoopActive => _abLoopActive;

        private double _abLoopStartSec;
        private double _abLoopEndSec;
        private bool _abLoopActive;

        /// <summary>当前变速倍率（1.0 = 不变速）。</summary>
        public double SpeedRate => _speedRate;

        /// <summary>当前是否保调。</summary>
        public bool SpeedPreservePitch => _speedPreservePitch;

        private double _speedRate = 1.0;
        private bool _speedPreservePitch = true;

        /// <summary>当前是否处于 DSP 总旁路。</summary>
        public bool IsBypassAll => _dspProvider?.IsBypassAll ?? false;

        /// <summary>输出安全监控：本次会话输出峰值（dBFS；无数据为负无穷）。</summary>
        public float OutputPeakDbfs => _dspProvider?.OutputPeakDbfs ?? float.NegativeInfinity;

        /// <summary>输出安全监控：本次会话达到满刻度的样本数（削波计数）。</summary>
        public int OutputClipCount => _dspProvider?.OutputClipCount ?? 0;

        /// <summary>清零输出峰值与削波计数。</summary>
        public void ResetOutputStats() => _dspProvider?.ResetOutputStats();

        /// <summary>卷积输出是否出现过削波（房间校正页提示用）。</summary>
        public bool ConvolutionClippingRisk => _dspProvider?.ConvolutionClippingRisk ?? false;

        /// <summary>已加载 IR 的 taps 数（未加载为 0）。</summary>
        public int ConvolutionIrTaps => _dspProvider?.ConvolutionIrTaps ?? 0;

        /// <summary>卷积引入的延迟帧数（分区块大小）。</summary>
        public int ConvolutionLatencyFrames => _dspProvider?.ConvolutionLatencyFrames ?? 0;

        /// <summary>读取实时电平快照（post-DSP 信号）到调用方数组。返回是否取到
        /// （未播放、或 DSD/DoP 直出不挂 DSP 链时为 false）。UI 线程调用。</summary>
        public bool TryGetLevels(float[] peakOut, float[] rmsOut)
        {
            LevelMeter? m = _dspProvider?.LevelMeter;
            if (m == null)
            {
                return false;
            }

            m.CopyTo(peakOut, rmsOut);
            return true;
        }

        /// <summary>电平表声道数（0 = 当前无可测电平，如未播放或 DSD 直出）。</summary>
        public int LevelMeterChannels => _dspProvider?.LevelMeter.Channels ?? 0;

        /// <summary>读取实时频谱（post-DSP 信号的真 FFT 对数分频结果）到调用方数组，返回是否取到。
        /// 返回 false 时 UI 应回退到装饰性动画（未播放 / DSD 直出 / 样本不足）。UI 线程调用。</summary>
        public bool TryGetDetailedSpectrum(float[] bands, out int sampleRate)
        {
            sampleRate = 0;
            var analyzer = _dspProvider?.Spectrum;
            return analyzer != null && analyzer.TryComputeDetailed(bands, out sampleRate);
        }

        public bool TryGetSpectrum(float[] bandsOut)
        {
            SpectrumAnalyzer? s = _dspProvider?.Spectrum;
            if (s == null)
            {
                return false;
            }

            return s.TryCompute(bandsOut);
        }

        /// <summary>读取最近的实时样本（post-DSP，旧→新），供示波器画波形线。
        /// 纯只读拷贝，与播放路径无关。返回 false = 暂无数据。UI 线程调用。</summary>
        public bool TryGetSamples(float[] outSamples)
        {
            SpectrumAnalyzer? s = _dspProvider?.Spectrum;
            return s != null && s.TryGetSamples(outSamples);
        }

        /// <summary>开关双声道样本捕获（李萨如模式用）。离开示波器时记得关掉（零开销原则）。</summary>
        public void SetStereoCapture(bool enabled)
        {
            _stereoCaptureWanted = enabled;
            _dspProvider?.Spectrum.SetStereoCapture(enabled);
        }

        /// <summary>读取最近的 L/R 样本对（旧→新），供李萨如图形。返回 false = 无数据。UI 线程调用。</summary>
        public bool TryGetStereoSamples(float[] leftOut, float[] rightOut)
        {
            SpectrumAnalyzer? s = _dspProvider?.Spectrum;
            return s != null && s.TryGetStereoSamples(leftOut, rightOut);
        }

        /// <summary>预加载下一首 WAV 到无缝源（共享/ASIO）。
        /// 与当前同格式未读及时可无缝续接；格式不同或未就绪则由上层走重建。返回是否采纳为无缝续接。</summary>
        public bool PrepareNextSeamless(string nextWavPath)
        {
            if (_seamless == null)
            {
                return false;
            }

            try
            {
                using var probe = File.Exists(nextWavPath) ? new WaveFileReader(nextWavPath) : null;
                if (probe == null)
                {
                    return false;
                }

                var curWf = _seamless.WaveFormat;
                if (curWf == null)
                {
                    return false; // 当前 reader 无有效格式（如 seek/暂停后状态未就绪），下次重试
                }

                bool same = probe.WaveFormat.SampleRate == curWf.SampleRate
                    && probe.WaveFormat.BitsPerSample == curWf.BitsPerSample
                    && probe.WaveFormat.Channels == curWf.Channels;
                if (!same)
                {
                    StartupLog.Write($"无缝预载 格式不符: next={probe.WaveFormat.SampleRate}/{probe.WaveFormat.BitsPerSample}bit/{probe.WaveFormat.Channels}ch cur={curWf.SampleRate}/{curWf.BitsPerSample}bit/{curWf.Channels}ch → 不采纳");
                    return false;
                }

                var next = OpenWaveSource(nextWavPath);
                _seamless.PrepareNext(next, nextWavPath);
                MemProbe.Log("无缝预载下一首后");
                return true;
            }
            catch
            {
                return false;
            }
        }

        /// <summary>超过此大小的 WAV 不再整体读入内存，改走带缓冲的顺序流，避免长音频整段 PCM 常驻 RAM。
        /// 2026-09-22 从 64MB 提到 192MB：
        /// 旧阈值按「16bit/44.1kHz 约 6.3 分钟」定，但高规格源转出的 WAV 远大于此——
        /// 24bit/44.1kHz 立体声约 15.9MB/分钟（6 分钟就 95MB）、24bit/96kHz 约 34.6MB/分钟（5 分钟 173MB），
        /// 实测缓存里 148MB 的 WAV 并不罕见。于是**绝大多数高规格曲目都掉进流式读盘分支**，
        /// 播放过程中每 12ms 打一次磁盘，这才是卡顿的持续来源（小 MP3 若被误判成 32bit 也会掉进来）。
        /// 192MB 覆盖 24bit/96kHz 的 5.5 分钟、24bit/44.1kHz 的 12 分钟，配合下面的内存安全阀使用。</summary>
        private const long WaveWholeFileInMemoryMaxBytes = 192L * 1024 * 1024;

        /// <summary>系统级安全阀：系统可用内存低于此值时不走「整首入内存」，退回流式。
        ///
        /// ⚠ 2026-10-07 补充：这个阀只看【系统】余量，在 16GB 机器上几乎永远满足，
        ///   单靠它挡不住进程自己涨到 4GB。真正起作用的是
        ///   <see cref="ProcessPrivateMemoryCapBytes"/>（进程自用量闸门），两个是并列条件。
        /// 取 1.5GB：留足两首 192MB 常驻 + ffmpeg 转码 + 常规 UI 的余量。</summary>
        private const long MinAvailableMemoryForWholeFileBytes = 1500L * 1024 * 1024;

        /// <summary>大文件流式读取的读缓冲（8MB）：顺序读 + 系统预读，使 render 实时线程几乎不会真正阻塞在磁盘上，
        /// 同时把内存占用从「整首 PCM」压成常量。</summary>
        private const int WaveStreamReadBufferBytes = 8 * 1024 * 1024;

        /// <summary>打开 WAV 源。
        /// 小文件（≤ WaveWholeFileInMemoryMaxBytes）：整体读入【非托管内存】后返回其 WaveFileReader，
        ///   使 render 实时线程只从内存读、磁盘 I/O 移到播放前/预载时 —— 用于根治低质量 PCM 卡顿
        ///   （此前 render 每填满一轮 WASAPI 缓冲都在实时线程内同步读盘：SeamlessWaveProvider.Read→WaveFileReader.Read）。
        ///   2026-09-22 C2：整读目标从 managed byte[] 换成 Marshal.AllocHGlobal（见
        ///   <see cref="UnmanagedMemoryFileStream"/>）——旧做法整首落 LOH，两首常驻 ~384MB，
        ///   gen2/LOH 回收 STW 冻渲染线程 = PCM 卡顿/内存暴涨根因；字节仍一次性驻留但 GC 完全看不见。
        /// 大文件：改用带 8MB 缓冲的 FileStream 顺序流，内存占用为常量。
        ///   【内存暴涨修复】1 小时立体声 16bit/44.1kHz 的解码 WAV 约 635MB，24bit/高码率更大。
        ///   旧实现无条件 File.ReadAllBytes 整段入内存；且无缝预载（PrepareNext）会再加载「下一首」一整份，
        ///   两首同时常驻即 1.3GB 起，叠加这些大数组位于大对象堆、回收滞后，
        ///   于是播放曲目越多内存越高（用户实测：单曲约 2GB，再放数曲约 3GB）。
        /// 两条路径下 reader 的 Position / CurrentTime / Length 语义完全一致
        ///   （进度显示、seek、无缝续接、播完判定均不受影响）。</summary>
        private static WaveFileReader OpenWaveSource(string path)
        {
            long size = 0;
            try { size = new FileInfo(path).Length; }
            catch { size = 0; }

            // 2026-09-22：走哪条分支现在打日志。播放卡顿排查时，
            // 只要某首歌走的是「流式」，它就还在播放过程中打磁盘——这是判断卡顿来源的关键信息。
            bool wholeInMemory = size > 0 && size <= WaveWholeFileInMemoryMaxBytes && HasEnoughMemoryForWholeFile();
            if (wholeInMemory)
            {
                var ms = UnmanagedMemoryFileStream.Open(path);
                StartupLog.Write(string.Format("[读源] 整读非托管内存 {0:F1}MB ← {1}",
                    size / (1024.0 * 1024.0), Path.GetFileName(path)));
                // 2026-10-07 内存排查：整读是非托管分配，GC 完全看不见，
                // 必须在分配点立刻报一次，才能看清「非托管」这一栏怎么涨上去的。
                MemProbe.Log("整读PCM后");
                return new WaveFileReader(ms);
            }

            StartupLog.Write(string.Format("[读源] 流式读盘 {0:F1}MB{1} ← {2}",
                size / (1024.0 * 1024.0),
                (size > WaveWholeFileInMemoryMaxBytes) ? "(超阈值)" : "(内存不足，安全阀退回)",
                Path.GetFileName(path)));

            // FileShare.Delete：允许缓存清理逻辑在流仍打开时删除该文件，避免删不掉导致磁盘缓存堆积。
            var fs = new FileStream(
                path,
                FileMode.Open,
                FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete,
                WaveStreamReadBufferBytes,
                FileOptions.SequentialScan);
            return new WaveFileReader(fs);
        }

        /// <summary>当前可用内存是否够把整首 WAV 读进内存（见 <see cref="MinAvailableMemoryForWholeFileBytes"/>）。
        /// 探测不到时保守放行（仍走整读），避免在老环境里退化成「所有歌都流式」。</summary>
        private static bool HasEnoughMemoryForWholeFile()
        {
            try
            {
                // 2026-10-07 修正：这个安全阀之前只看【系统可用内存】，在 16GB 机器上永远满足，
                //   等于形同虚设 —— 进程自己涨到 4G 它都还在放行，整读一首接一首地叠。
                // 现在加一道「进程自用量」闸门：不管系统还剩多少，本进程的非托管超过
                //   ProcessPrivateMemoryCapBytes 就拒绝整读，退回流式（内存占用是常量）。
                long priv = System.Diagnostics.Process.GetCurrentProcess().PrivateMemorySize64;
                if (priv > ProcessPrivateMemoryCapBytes)
                {
                    StartupLog.Write(string.Format(
                        "[读源] 进程非托管已 {0:F0}MB，超过上限 {1:F0}MB → 本次退回流式",
                        priv / 1048576.0, ProcessPrivateMemoryCapBytes / 1048576.0));
                    return false;
                }

                long available = GC.GetGCMemoryInfo().TotalAvailableMemoryBytes;
                return available <= 0 || available >= MinAvailableMemoryForWholeFileBytes;
            }
            catch
            {
                return true;
            }
        }

        /// <summary>
        /// 本进程非托管内存上限，超过就不再整读新歌，退回流式读盘。
        ///
        /// 2026-10-07：初版设 0.9GB，实测太保守 —— 触发时日志写「内存不足，安全阀退回」，
        /// 可那会儿实际才 1.2G，而 1.2G 里的绝大部分是【没被回收的垃圾】（GC 开着
        /// SustainedLowLatency，见 App.xaml.cs）。现在 GC 修好后内存基线降下来了，
        /// 阈值相应放宽到 1.5GB：既能容纳「整读一份 192MB + 无缝预载下一份」，
        ///   又留得住余量，不至于把正常的高规格曲目都逼成流式（流式会在播放中读盘，
        ///   有可闻卡顿风险）。
        /// 真正的第一道防线是释放修复（SeamlessWaveProvider / 视频背景），这道闸只是兜底。
        /// </summary>
        private const long ProcessPrivateMemoryCapBytes = 1500L * 1024 * 1024;

        /// <summary>最近一次失败原因。</summary>
        public string? LastError { get; private set; }

        /// <summary>最近一次独占 Init 失败时 native2 内核的 start 返回码（0=native2 未参与或未取到）。
        /// -1=设备被占/激活失败；-2=容器不支持。上层（AudioPlaybackEngine）据此决定是否值得走
        /// MixFormat 重转兜底：-1 是设备忙，重转救不了还制造转码竞态，只有 -2/0 才兜底。</summary>
        public int LastNativeStartRc { get; private set; }

        /// <summary>当前输出模式（只读，由 PlayWavAsync 决定并用 OutputDeviceName 记录）。</summary>
        public OutputMode? CurrentMode { get; private set; }

        /// <summary>当前输出设备描述（如声卡名 / ASIO 驱动名）。</summary>
        public string? OutputDeviceName { get; private set; }

        /// <summary>实际协商后的输出格式（WASAPI 设备端采样率/位深/声道），如 "176400 Hz / 24 bit / 2声道"。null=未知。</summary>
        public string? ActualOutputFormat { get; private set; }

        /// <summary>当前播放源的原始格式（WAV 直通源），如 "44100 Hz / 16 bit / 2声道"。</summary>
        public string? SourceFormatDescription { get; private set; }

        /// <summary>
        /// 链路结构化格式状态（2026-09-22 音频链路重写阶段一地基）：
        /// 源文件 / 转码 WAV / 设备端三段真实值 + 判定标志位，一条状态从解码器流到面板。
        /// bit-perfect 徽标只判这里的标志，绝不从 <see cref="ActualOutputFormat"/> 等描述串反解析
        /// （2026-09-22 用户实测：描述串嵌源位深，正则反解析导致徽标谎报绿灯）。
        /// 未播放时 <see cref="ChainFormatState.HasSession"/>=false，各段为 null。
        /// </summary>
        public ChainFormatState ChainFormat { get; } = new ChainFormatState();

        /// <summary>按 WAV 头与最近一次源探测值推算转码结果（阶段二起改由转码计划直接填充，此处保持同口径）。
        /// 规则：率不同=已重采样（含共享模式对齐 MixFormat）；位深被做低=已降级；
        /// 位深变高/浮点性与源不同=容器扩容（数值无损）；其余=同格式。</summary>
        private TranscodeOutcome ComputeTranscodeOutcome(AudioFormat wav)
        {
            // 探测失败兜底（16/44.1/2）：高于此规格的源被静默降级，必须现形
            if (FfmpegDecoderBackend.LastTranscodeWasFallback)
            {
                return TranscodeOutcome.FailedFallback;
            }

            var src = FfmpegDecoderBackend.LastProbedSourceFormat;
            if (src == null)
            {
                // DSD 直转 PCM 等设计路径（无 PCM 源探测值，也不该按降级算）
                return TranscodeOutcome.SameFormat;
            }

            if (wav.Rate != src.Value.Rate) return TranscodeOutcome.ResampledToDevice;
            if (wav.Bits < src.Value.Bits) return TranscodeOutcome.Downsampled;
            if (wav.Bits > src.Value.Bits || wav.IsFloat != src.Value.IsFloat) return TranscodeOutcome.ContainerWidened;
            return TranscodeOutcome.SameFormat;
        }

        /// <summary>格式层 bit-perfect 判定（[链路] 日志用；DSP 干预由 UI 徽标另行计入，两边口径一致）。
        /// 共享模式 / 转码降级·重采样·兜底 / 设备端数值有损或格式转换 / 设备率≠WAV 率 → false。</summary>
        private bool FormatLayerPure()
        {
            if (ChainFormat.SharedMode)
            {
                return false;
            }

            if (ChainFormat.IsDsdPath)
            {
                // DSD：输出 PCM 只是 1-bit 的封装载体，只要容器是直通/未捕获即视为格式层无损
                return ChainFormat.Device is DevicePath.Lossless or DevicePath.Unknown;
            }

            if (ChainFormat.Outcome is not (TranscodeOutcome.SameFormat or TranscodeOutcome.ContainerWidened))
            {
                return false;
            }

            if (ChainFormat.Device is DevicePath.Degraded or DevicePath.Resampled)
            {
                return false;
            }

            var dev = ChainFormat.DeviceOutput;
            var wav = ChainFormat.TranscodeWav;
            if (dev != null && wav != null && dev.Value.Rate != wav.Value.Rate)
            {
                return false;
            }

            return true;
        }

        /// <summary>播放后从 WasapiOut/AsioOut 读取实际输出格式并更新 <see cref="ActualOutputFormat"/>。</summary>
        private void CaptureActualOutputFormat()
        {
            ActualOutputFormat = null;
            if (_output == null)
            {
                return;
            }

            try
            {
                // WasapiOut 暴露 OutputWaveFormat（实际设备协商格式）；AsioOut 需其它途径，暂取未知
                var prop = _output.GetType().GetProperty("OutputWaveFormat");
                if (prop?.GetValue(_output) is NAudio.Wave.WaveFormat wf && wf != null)
                {
                    int bits = wf.BitsPerSample;
                    // 24bit 可能实际是 IeeeFloat/32；对 DoP/独占显示核心格式
                    ActualOutputFormat = wf.SampleRate + "hz / " + bits + "bit / " + wf.Channels + " 声道";
                    // ASIO 24-in-32 扩容会话：设备端显示的是 32bit 容器，据实标注容器性质
                    // （规格显示必须真实：源 24bit 左对齐装进 32bit，样本值逐位一致，非原生 32bit 音质）
                    if (_asioWiden24 && bits == 32)
                    {
                        ActualOutputFormat += "（24-in-32 容器：源 24bit 左对齐装入，样本值逐位一致）";
                    }
                    // 结构化：共享/ASIO 路径的设备端格式（NAudio WasapiOut.OutputWaveFormat）。
                    // 徽标对共享模式另有"系统混音器"一等判定；ASIO 取不到该属性时保持 null（待播放确认，不假设直通）。
                    ChainFormat.DeviceOutput = new AudioFormat(wf.SampleRate, wf.BitsPerSample, wf.Channels, wf.Encoding == WaveFormatEncoding.IeeeFloat);
                    ChainFormat.DeviceEndpointName = wf.Encoding == WaveFormatEncoding.IeeeFloat ? "float32" : "PCM" + wf.BitsPerSample;
                    NoteChainNegotiation();
                }
            }
            catch
            {
                ActualOutputFormat = null;
            }
        }

        /// <summary>枚举 WASAPI 渲染设备（NAudio MMDevice，返回 Id + 友好名）。</summary>
        public static IReadOnlyList<(string Id, string Name)> EnumerateWasapiDevices()
        {
            var list = new List<(string Id, string Name)>();
            try
            {
                using var mmde = new MMDeviceEnumerator();
                foreach (MMDevice dev in mmde.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
                {
                    list.Add((dev.ID, dev.DeviceFriendlyName));
                }
            }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

            return list;
        }

        /// <summary>按 MMDevice.ID 解析 WASAPI 渲染设备（找不到返回 null）。</summary>
        public static MMDevice? ResolveWasapiDevice(string id)
        {
            if (string.IsNullOrWhiteSpace(id))
            {
                return null;
            }

            try
            {
                using var mmde = new MMDeviceEnumerator();
                foreach (MMDevice d in mmde.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
                {
                    if (string.Equals(d.ID, id, StringComparison.OrdinalIgnoreCase))
                    {
                        return d;
                    }
                }

                return null;
            }
            catch
            {
                return null;
            }
        }

        /// <summary>系统默认渲染设备的 NAudio MMDevice.ID（获取失败返回空）。</summary>
        public static string GetDefaultWasapiDeviceId()
        {
            try
            {
                using var mmde = new MMDeviceEnumerator();
                return mmde.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia)?.ID ?? string.Empty;
            }
            catch
            {
                return string.Empty;
            }
        }

        /// <summary>读取 WASAPI 设备的 MixFormat（系统默认格式，设备必定支持）。返回 (采样率, 声道数, 位深)；失败返回 null。</summary>
        public static (int Rate, int Channels, int Bits, bool IsFloat)? GetDeviceMixFormat(string? deviceId)
        {
            try
            {
                MMDevice? dev = string.IsNullOrWhiteSpace(deviceId) ? null : ResolveWasapiDevice(deviceId);
                if (dev == null)
                {
                    using var mmde = new MMDeviceEnumerator();
                    dev = mmde.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                }

                using var ac = dev.AudioClient;
                WaveFormat mf = ac.MixFormat;
                return (mf.SampleRate, mf.Channels, mf.BitsPerSample, mf.Encoding == WaveFormatEncoding.IeeeFloat);
            }
            catch
            {
                return null;
            }
        }

        /// <summary>检测 WASAPI 独占模式下设备是否支持给定格式（无法检测时保守放行）。</summary>
        public static bool IsExclusiveFormatSupported(string? deviceId, WaveFormat format)
        {
            try
            {
                MMDevice? dev = string.IsNullOrWhiteSpace(deviceId) ? null : ResolveWasapiDevice(deviceId);
                if (dev == null)
                {
                    using var mmde = new MMDeviceEnumerator();
                    dev = mmde.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                }

                using var ac = dev.AudioClient;
                return ac.IsFormatSupported(AudioClientShareMode.Exclusive, format);
            }
            catch
            {
                return true;
            }
        }

        // ===== 阶段二：独占协商计划（"任意格式尽量 bit-perfect"的实体） =====

        /// <summary>采样率候选阶梯（降序）。352800/705600 属 DSD 转出分支，不纳入本阶梯。</summary>
        private static readonly int[] s_rateLadder = { 192000, 176400, 96000, 88200, 48000, 44100 };

        /// <summary>设备独占支持采样率探测缓存：key = 设备 ID（设备变更天然分离，无需手动清）。
        /// 值为 null = 探测失败（也缓存，避免每首歌都重试 COM）。</summary>
        private static readonly ConcurrentDictionary<string, int[]?> s_supportedRatesCache
            = new(StringComparer.OrdinalIgnoreCase);

        /// <summary>阶段二独占协商计划：目标采样率 + 选择理由 + 设备支持率列表。</summary>
        public sealed class ExclusivePlan
        {
            public int SourceRate { get; }
            public int TargetRate { get; }
            /// <summary>是否发生了重采样（目标率≠源率）。</summary>
            public bool Resampled => TargetRate != SourceRate;
            /// <summary>人话原因（面板/日志同文）。</summary>
            public string Reason { get; }
            /// <summary>本次探测到的设备独占支持率列表（首次运行日志打印，供核对）。</summary>
            public IReadOnlyList<int> SupportedRates { get; }

            public ExclusivePlan(int sourceRate, int targetRate, string reason, IReadOnlyList<int> supportedRates)
            {
                SourceRate = sourceRate;
                TargetRate = targetRate;
                Reason = reason;
                SupportedRates = supportedRates;
            }
        }

        /// <summary>
        /// 阶段二：起播/预加载时问 DAC「独占吃得下源采样率吗」，给出转码目标率。
        ///   - 吃得下 → 目标率 = 源率（同格式 WAV，bit-perfect；与阶段二前行为逐字节一致）
        ///   - 吃不下 → 目标率 = ≤源率 的最高支持档（绝不主动升频，升频是用户设置里的独立功能）；
        ///     仅当支持率全部 &gt; 源率（极罕见）时取最低支持档保底
        ///   - 探测失败（COM 异常）→ 返回 null，调用方保守放行源率，走现有兜底（AudioPlaybackEngine 的 MixFormat 重转）
        /// 探测按设备缓存（进程内），首次运行打印完整支持率列表；只在 WASAPI 独占模式调用。
        /// </summary>
        public static ExclusivePlan? ProbeExclusivePlan(string? deviceId, int sourceRate, int channels)
        {
            if (sourceRate <= 0)
            {
                return null;
            }

            int[]? rates = GetSupportedRatesCached(deviceId, sourceRate, channels);
            if (rates == null || rates.Length == 0)
            {
                return null; // 探测失败或设备不认任何候选率 → 保守放行源率
            }

            int target;
            if (rates.Contains(sourceRate))
            {
                target = sourceRate; // 正常路径：源率即支持（如用户 KA13），零变化
            }
            else
            {
                int? below = rates.Where(r => r < sourceRate).OrderByDescending(r => r).FirstOrDefault();
                target = below ?? rates.Min(); // 全都不低于源率（罕见）→ 取最低支持档保底
            }

            string reason = target == sourceRate
                ? "设备支持 " + sourceRate + "Hz（源率直通）"
                : "设备不支持 " + sourceRate + "Hz，已重采样到 " + target + "Hz";
            StartupLog.Write("[链路] 独占协商计划 源率=" + sourceRate + " 目标率=" + target
                + " 支持率=[" + string.Join(",", rates) + "] " + reason);
            return new ExclusivePlan(sourceRate, target, reason, rates);
        }

        private static int[]? GetSupportedRatesCached(string? deviceId, int sourceRate, int channels)
        {
            string key = string.IsNullOrWhiteSpace(deviceId) ? "<默认设备>" : deviceId;
            if (s_supportedRatesCache.TryGetValue(key, out var cached))
            {
                return cached;
            }

            int[]? probed = ProbeSupportedRates(deviceId, sourceRate, channels);
            if (probed != null && probed.Length > 0)
            {
                StartupLog.Write("[链路] 设备独占支持采样率（首次探测，供核对）：" + key + " → [" + string.Join(", ", probed) + "]");
            }

            // 首次探测可信度复核：USB DAC 枚举/驱动可能未就绪——首探测曾只报 [48000]，
            // 几分钟后同样探测报全列表。若首探测不含源率，300ms 后复核一次取并集，
            // 避免把"没枚举完"误判成"设备不支持源率"→ 无谓重采样劣化听感。
            if (probed != null && probed.Length > 0 && sourceRate > 0 && !probed.Contains(sourceRate))
            {
                StartupLog.Write("[链路] 独占支持率首探测不含源率 " + sourceRate + "Hz（USB DAC 枚举未就绪？），300ms 后复核一次取并集");
                System.Threading.Thread.Sleep(300);
                int[]? reprobe = ProbeSupportedRates(deviceId, sourceRate, channels);
                if (reprobe != null && reprobe.Length > 0)
                {
                    probed = probed.Union(reprobe).OrderByDescending(r => r).ToArray();
                    s_supportedRatesCache[key] = probed; // 以并集刷新缓存，后续歌曲不再重复等待
                    StartupLog.Write("[链路] 复核并集（最终采用）：[" + string.Join(", ", probed) + "]");
                }
            }

            s_supportedRatesCache[key] = probed; // null 也缓存：探测失败不应每首歌重试
            return probed;
        }

        /// <summary>对「源率 + 阶梯率」探测独占支持：pcm16 / float32 / pcm32 任一支持即算该率可用
        ///（三者覆盖自研与 ECHO 两条协商链的首选容器；探测说能吃，协商就一定过）。
        /// 源率总是第一个探测——正常路径只此一项命中，目标率=源率，参数与阶段二前逐字节一致。</summary>
        private static int[]? ProbeSupportedRates(string? deviceId, int sourceRate, int channels)
        {
            try
            {
                int ch = channels <= 0 ? 2 : channels;
                var probes = new List<int> { sourceRate };
                foreach (int rate in s_rateLadder)
                {
                    if (rate != sourceRate && !probes.Contains(rate))
                    {
                        probes.Add(rate);
                    }
                }

                var rates = new List<int>();
                foreach (int rate in probes)
                {
                    bool ok = IsExclusiveFormatSupported(deviceId, new WaveFormat(rate, 16, ch));
                    if (!ok) ok = IsExclusiveFormatSupported(deviceId, WaveFormat.CreateIeeeFloatWaveFormat(rate, ch));
                    if (!ok) ok = IsExclusiveFormatSupported(deviceId, new WaveFormat(rate, 32, ch));
                    if (ok) rates.Add(rate);
                }

                return rates.Count == 0 ? null : rates.ToArray();
            }
            catch
            {
                return null;
            }
        }

        /// <summary>清空设备支持率探测缓存（设备插拔/驱动变更后调用；进程内缓存按设备 ID 分离，通常无需手动清）。</summary>
        public static void ClearExclusivePlanCache()
        {
            s_supportedRatesCache.Clear();
        }

        /// <summary>解析用于调设备/系统音量的 MMDevice（失败返回 null → 不调设备音量）。</summary>
        private static MMDevice? ResolveDeviceForVolume(string? deviceId)
        {
            try
            {
                MMDevice? dev = string.IsNullOrWhiteSpace(deviceId) ? null : ResolveWasapiDevice(deviceId);
                if (dev == null)
                {
                    using var mmde = new MMDeviceEnumerator();
                    dev = mmde.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                }

                return dev;
            }
            catch
            {
                return null;
            }
        }

        /// <summary>创建 WasapiOut：有 deviceIdentifier 时输出到指定 MMDevice，否则系统默认。</summary>
        private static WasapiOut? CreateWasapiOut(AudioClientShareMode mode, string? deviceIdentifier, int latency)
        {
            try
            {
                if (!string.IsNullOrWhiteSpace(deviceIdentifier))
                {
                    MMDevice? dev = ResolveWasapiDevice(deviceIdentifier);
                    if (dev != null)
                    {
                        return new WasapiOut(dev, mode, true, latency);
                    }
                }

                return new WasapiOut(mode, true, latency);
            }
            catch
            {
                return null;
            }
        }

        /// <summary>枚举 ASIO 驱动名。</summary>
        public static IReadOnlyList<string> EnumerateAsioDrivers()
        {
            try
            {
                return AsioOut.GetDriverNames();
            }
            catch
            {
                return Array.Empty<string>();
            }
        }

        // ---------- ASIO STA 宿主实现 ----------

        /// <summary>post 到 STA 宿主线程的工作项：异常原样带回调用线程，保留上层重试/错误路径。</summary>
        private sealed class AsioJob
        {
            public required Func<object?> Work;
            public object? Result;
            public Exception? Error;
            public readonly System.Threading.ManualResetEventSlim Done = new(false);
        }

        /// <summary>确保 ASIO STA 宿主线程已就绪（幂等）；首次调用阻塞到线程进入 STA 消息循环。</summary>
        private void EnsureAsioThread()
        {
            if (_asioThread != null) return;
            lock (_asioLock)
            {
                if (_asioThread != null) return;
                _asioThreadStarted.Reset();
                _asioHostShutdown = false;
                var t = new System.Threading.Thread(AsioThreadMain)
                {
                    IsBackground = true,
                    Name = "ASIO STA Host",
                };
                try
                {
                    if (!t.TrySetApartmentState(System.Threading.ApartmentState.STA))
                    {
                        throw new InvalidOperationException("TrySetApartmentState(STA) 返回 false，ASIO 驱动无法激活。");
                    }
                }
                catch (Exception caught)
                {
                    global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught);
                    throw new InvalidOperationException("无法把 ASIO 宿主线程设为 STA，ASIO 驱动无法激活。", caught);
                }
                _asioThread = t;
                t.Start();
                // 等线程真正进入循环再放行：保证之后的 COM 激活一定落在这个 STA 上
                if (!_asioThreadStarted.Wait(System.TimeSpan.FromSeconds(5)))
                {
                    throw new TimeoutException("ASIO STA 宿主线程 5s 内未就绪。");
                }
            }
        }

        /// <summary>STA 宿主线程主循环：取活执行，空闲抽干消息队列（COM STA 没有消息泵会冻住跨单元调用/驱动回调）。</summary>
        private void AsioThreadMain()
        {
            _asioThreadStarted.Set();
            var idlePoll = System.TimeSpan.FromMilliseconds(50); // 50ms 空转：抽消息及时，开销可忽略
            while (!_asioHostShutdown)
            {
                try
                {
                    if (_asioQueue.TryTake(out AsioJob? job, idlePoll))
                    {
                        if (job == null) break; // 毒丸：请求关停
                        try
                        {
                            job.Result = job.Work();
                        }
                        catch (Exception ex)
                        {
                            job.Error = ex; // 原样带回，不吞
                        }
                        finally
                        {
                            job.Done.Set();
                        }
                    }
                    PumpStaMessages();
                }
                catch (Exception caught) when (caught is System.ObjectDisposedException or System.InvalidOperationException)
                {
                    // 队列被外部 Dispose（当前代码不会）：退出循环，宿主线程寿终
                    break;
                }
                catch (Exception caught)
                {
                    global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught);
                }
            }
        }

        /// <summary>是否正处在 STA 宿主线程上（防自投递自等待的死锁）。</summary>
        private bool IsOnAsioThread => _asioThread != null && System.Threading.Thread.CurrentThread == _asioThread;

        /// <summary>把工作 post 到 ASIO STA 宿主线程并等待完成；工作异常原样回抛（栈信息保留），超时抛 TimeoutException。</summary>
        private object? AsioPost(Func<object?> work, string what, int timeoutMs)
        {
            // 就在 STA 宿主线程上：直接执行（语义等价，且根除自投递死锁）
            if (IsOnAsioThread) return work();
            EnsureAsioThread();
            var job = new AsioJob { Work = work };
            _asioQueue.Add(job);
            if (!job.Done.Wait(timeoutMs))
            {
                throw new TimeoutException($"ASIO STA 线程未在 {timeoutMs}ms 内完成「{what}」（驱动可能卡死）");
            }
            if (job.Error != null)
            {
                System.Runtime.ExceptionServices.ExceptionDispatchInfo.Capture(job.Error).Throw();
            }
            return job.Result;
        }

        private T? AsioInvoke<T>(Func<T> work, string what, int timeoutMs = 10000) where T : class
            => (T?)AsioPost(() => (object?)work(), what, timeoutMs);

        private void AsioInvokeVoid(Action work, string what, int timeoutMs = 10000) => _ = AsioPost(() => { work(); return (object?)null; }, what, timeoutMs);

        /// <summary>按模式销毁 NAudio 输出实例：ASIO 必须回 STA 宿主线程执行（COM 家线程 + 防终结器线程碰驱动），内部吞异常。</summary>
        private void DisposeOutputQuiet(OutputMode mode)
        {
            var outp = _output;
            if (outp == null) return;
            try
            {
                if (mode == OutputMode.Asio) AsioInvokeVoid(() => outp.Dispose(), "AsioOut.Dispose");
                else outp.Dispose();
            }
            catch (Exception caught)
            {
                global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught);
            }

            if (mode == OutputMode.Asio) DisposeFeederQuiet(); // 驱动回调停了才停 feeder（防回调碰已释放的 ring）
        }

        /// <summary>抽干当前 STA 线程的 Windows 消息队列：COM 跨单元封送到本线程的调用、驱动自己的窗口消息都靠它递送。</summary>
        private static void PumpStaMessages()
        {
            while (PeekMessage(out TagMSG msg, IntPtr.Zero, 0, 0, PM_REMOVE))
            {
                TranslateMessage(ref msg);
                DispatchMessage(ref msg);
            }
        }

        private const uint PM_REMOVE = 1;

        [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]
        private struct TagMSG
        {
            public IntPtr hwnd;
            public uint message;
            public IntPtr wParam;
            public IntPtr lParam;
            public uint time;
            public int ptX;
            public int ptY;
        }

        [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Auto)]
        [return: System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)]
        private static extern bool PeekMessage(out TagMSG lpMsg, IntPtr hWnd, uint wMsgFilterMin, uint wMsgFilterMax, uint wRemoveMsg);

        [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Auto)]
        [return: System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)]
        private static extern bool TranslateMessage(ref TagMSG lpMsg);

        [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Auto)]
        private static extern IntPtr DispatchMessage(ref TagMSG lpMsg);

        /// <summary>关停 ASIO STA 宿主线程（仅 Dispose 调用；播放中途的 Cleanup 不杀线程，避免驱动反复加载/卸载）。</summary>
        private void ShutdownAsioHost()
        {
            var t = _asioThread;
            if (t == null) return;
            _asioHostShutdown = true;
            try { _asioQueue.Add(null); } // 毒丸叫醒阻塞中的宿主
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
            if (!t.Join(System.TimeSpan.FromSeconds(5)))
            {
                StartupLog.Write("[ASIO] STA 宿主线程 5s 未退出（驱动 Dispose 可能卡死）；后台线程不阻塞应用退出");
            }
            _asioThread = null;
        }

        /// <summary>初始化 NAudio 输出（共享/ASIO）。共享模式下 WASAPI 在快速 Stop→重建（如自动切歌）时，
        /// 旧的 IAudioClient 尚未被 COM 完全释放，紧接着的 AudioClient.Initialize 会偶发返回
        /// E_INVALIDARG（"Value does not fall within the expected range"），表现为"自动切歌必失败、手动重试才成功"。
        /// 这里对 Init 失败做带延迟的重试：等待旧会话释放后重建 WasapiOut 再 Init，最多重试 2 次。</summary>
        private void InitNaudioOutput(OutputMode mode, string? deviceIdentifier)
        {
            const int maxAttempts = 3;
            for (int attempt = 0; attempt < maxAttempts; attempt++)
            {
                try
                {
                    if (mode == OutputMode.Asio)
                    {
                        // ASIO：Init 里一排 COM 调用（Capabilities/SetSampleRate/CreateBuffers…），
                        // 驱动 COM 对象的"家"是 STA 宿主线程，必须回该线程执行。
                        // 喂源经 AsioSource()：24bit 源必须先扩成 24-in-32 容器（NAudio 硬伤，见其注释）。
                        var chain = AsioSource();
                        if (AsioFeederEnabled())
                        {
                            // 喂料器模式（2026-09-24）：NAudio 回调线程原样跑读链（持锁+同步磁盘读）是
                            // ASIO 卡顿的真凶。改由 feeder 线程备货填 ring，驱动回调只 memcpy，
                            // 与 foobar foo_out_asio / 自研独占内核同架构；出问题可一键关开关回退。
                            _asioFeeder?.Dispose();
                            _asioFeeder = new AsioFeederProvider(chain, identity: () => _seamless?.Current);
                            _asioFeeder.Start();
                            AsioInvokeVoid(() => _output!.Init(_asioFeeder), "AsioOut.Init(喂料器)");
                        }
                        else
                        {
                            _asioFeeder?.Dispose();
                            _asioFeeder = null;
                            AsioInvokeVoid(() => _output!.Init(chain), "AsioOut.Init");
                        }
                    }
                    else
                    {
                        _output!.Init(_dspProvider!);
                    }
                    return;
                }
                catch (Exception ex)
                {
                    // 记录每次失败的详细信息，便于排障
                    StartupLog.Write($"NAudio Init 失败(第{attempt + 1}次): {ex.GetType().Name}: {ex.Message}");
                    if (attempt >= maxAttempts - 1)
                    {
                        throw; // 重试耗尽，向上抛出（由 PlayWavAsync 的 catch 记录 LastError）
                    }

                    // 释放失败的输出实例（ASIO 回 STA 线程 Dispose），等待旧 WASAPI 会话释放后再重建
                    DisposeOutputQuiet(mode);
                    _output = null;
                    // 短暂等待让底层 AudioClient 完全释放（COM 释放 + WASAPI 内部清理）
                    System.Threading.Thread.Sleep(80);
                    // 重建输出实例（ASIO 的构造含驱动 COM 激活，同样必须落在 STA 宿主线程）
                    _output = mode switch
                    {
                        OutputMode.WasapiShared => CreateWasapiOut(AudioClientShareMode.Shared, deviceIdentifier, OutputBufferMs),
                        OutputMode.Asio => AsioInvoke(() => new AsioOut(deviceIdentifier ?? (AsioOut.GetDriverNames().Length > 0 ? AsioOut.GetDriverNames()[0] : string.Empty)), "重试重建 AsioOut"),
                        _ => CreateWasapiOut(AudioClientShareMode.Shared, deviceIdentifier, OutputBufferMs),
                    };
                    if (_output == null)
                    {
                        // 重建失败（如设备被移除），无法继续重试
                        throw new InvalidOperationException("无法重建 NAudio 输出实例。");
                    }
                }
            }
        }

        /// <summary>
        /// ASIO 专用喂源：24bit 源必须先扩成 24-in-32 容器 PCM32。
        /// 背景（2026-09-23 ASIO 双击播放必崩实锤，日志四连全部 24bit 源）：
        /// NAudio 2.2.1 的 AsioOut 只支持 16/32bit（含 float32）源——
        /// AsioSampleConvertor.SelectSampleConvertor 对 24bit 源没有任何分支，convertor=null；
        /// AsioOut.Init 不检查该 null 照常"成功"，driver.Start() 后驱动第一次
        /// BufferSwitchCallBack 调 convertor(...) 即 NullReferenceException，
        /// 且抛在 ASIO 驱动回调线程上 → AppDomain.UnhandledException → 进程直接崩。
        /// 本仓转码 WAV 主体就是 24bit，等于 ASIO 输出对所有 24bit 曲目必崩。
        /// 修复：喂 24-in-32 容器（样本值逐位一致，与 native2/ECHO 独占内核同一容器约定）。
        /// FiiO KA13 驱动报 Int32LSB → NAudio 选中 ConvertorIntToInt2Channels 原样直拷、
        /// 不做任何移位 → 端到端 bit-perfect。16/32bit/float32 源 NAudio 均有分支，原样返回。
        /// 注意：DSD/DoP 直出绝不经过本类——DoP 24bit 容器由 AsioDoPProvider 专用装箱
        /// （[lo][hi][marker][0] Int32LSB 右对齐），本类的 value&lt;&lt;8 扩容会把标记挤出数据字节。
        /// </summary>
        private IWaveProvider AsioSource()
        {
            _asioWiden24 = false;
            var src = _dspProvider;
            if (src == null)
            {
                throw new InvalidOperationException("DSP 链未就绪，无法初始化 ASIO 输出。");
            }

            if (src.WaveFormat.BitsPerSample == 24)
            {
                _asioWiden24 = true;
                StartupLog.Write("[ASIO] 源为 24bit：NAudio AsioOut 不支持 24bit 源（null 转换器→驱动回调 NPE 崩进程），已改喂 24-in-32 容器 PCM32（ConvertorIntToInt 原样直拷设备，样本值逐位一致，bit-perfect）");
                return new Widen24To32Provider(src);
            }

            return src;
        }

        /// <summary>ASIO 喂料器开关（设置项，默认 true）：开=驱动回调只 memcpy（feeder 线程备货填 ring，
        /// 复刻 foobar 架构，2026-09-24 用于治 ASIO 卡顿）；关=旧直读路径（回调线程跑整条读链）。
        /// 读取异常保守回退 true（新路径已实测前链路独立验证；真出问题用户可手动关）。</summary>
        private static bool AsioFeederEnabled()
        {
            try
            {
                return AppSettingsStore.Load().AsioFeederEnabled;
            }
            catch
            {
                return true;
            }
        }

        /// <summary>停并释放 ASIO 喂料器（在 AsioOut.Stop/Dispose 之后调用——驱动回调停了才停 feeder，
        /// 防回调读已释放的 ring）。纯托管、无 COM，任意线程可调。</summary>
        private void DisposeFeederQuiet()
        {
            try { _asioFeeder?.Dispose(); }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
            _asioFeeder = null;
        }

        /// <summary>限频记录 ASIO 喂料器欠载（ring 被抽干、补了静音）。>0 说明备货跟不上或 seek 冷启动，
        /// 与"一卡一卡"现象对照定位用；全 0 而仍卡则与 feeder 无关（转移阵地查驱动/USB）。</summary>
        private void LogAsioUnderrunThrottled()
        {
            if (_asioFeeder == null) return;
            double sec = Position.TotalSeconds;
            if (sec - _lastAsioUnderrunLogSec <= 3.0) return;
            long underBytes = _asioFeeder.UnderrunBytes;
            if (underBytes <= 0) return;
            _lastAsioUnderrunLogSec = sec;
            StartupLog.Write(string.Format(
                "[ASIO诊断] 喂料器欠载累计={0} 字节（补静音，{1:F2}s 音频量）；ring 水位={2} 字节",
                underBytes, underBytes / (double)Math.Max(1, _asioFeeder.WaveFormat.AverageBytesPerSecond),
                _asioFeeder.BufferedBytes));
        }

        // 2026-10-16：原 UseEchoCore()（ExclusiveEngine="echo" → EchoCoreOutput）已删——
        // 用户拍板程序只用原生内核（native2），ECHO 内核不再作为运行时可选项。
        // native/echo-core/ 的代码与 DLL 保留（用户以后要捡回来随时能接），只是这里不再分派。
        // 存量设置里的 "echo" 由 AppSettingsStore.Load 归一到 "native2"，老用户无感切换。

        /// <summary>是否使用自研原生内核独占输出（设置项 ExclusiveEngine="native2"，celeste_core.dll，唯一项）。
        /// C++ 原生渲染线程 + feeder 整数字节直喂（DSP 全关时端到端 bit-perfect）。
        /// 任一环境失败（DLL 缺失等）Init 返回 false，由上层回退托管渲染线程兜底。</summary>
        private static bool UseNativeCore()
        {
            try
            {
                return string.Equals(AppSettingsStore.Load().ExclusiveEngine, "native2", StringComparison.OrdinalIgnoreCase);
            }
            catch
            {
                return false;
            }
        }

        /// <summary>从 PCM WAV 文件以指定模式播放。<paramref name="requireExact"/> 为 true（DSD/DoP 容器 WAV）时独占只做源格式精确直通，禁止降级（保 bit-perfect）。
        /// <paramref name="sourceIsDsd"/> 标记源文件是 DSD（经 ffmpeg 转 PCM 输出）：链路据此标注 DSD 路径，显示"1-bit 原生（已转 PCM）"而非"源格式未探测"。
        /// <paramref name="dopPayload"/> 该 WAV 的字节内容就是 DoP 帧流（DSD 整轨预生成缓存）：必须绕过 DSP/SRC/降混，
        /// 但**允许输出器协商容器**（如 24bit→PCM24-in-32，样本值逐位一致，DoP 标记不受影响）。
        /// 2026-09-24 实测：native2 原生内核拒绝 requireExact（"暂不支持 DSD/DoP 精确直出"），
        /// 而"允许协商容器 + 绕过 DSP"正是把缓存 WAV 导入媒体库播放那条已验证绿灯不卡的路。</summary>
        /// <summary>
        /// 流式源重开工厂（P1）：当前会话是流式源时，Resume / seek 需要按新位置**重开管道**
        /// （管道不能随机定位）。为 null = 当前是普通整轨 WAV 源，走原有路径。
        /// 传入的 TimeSpan 是要从哪一秒开始；返回已就绪的新源（失败返回 null，由调用方回退）。
        /// </summary>
        private Func<TimeSpan, WaveFileReader?>? _streamSourceFactory;

        /// <summary>
        /// 流式源的"活跃路径"哨兵：流式源背后没有缓存 WAV 文件，但 Resume/日志/无缝切换
        /// 都拿 _activeWavPath 当会话身份。用固定哨兵值，Resume 见到它就改走流式重建。
        /// </summary>
        private const string StreamingSourceSentinel = "celeste://streaming-source";

        /// <summary>
        /// 用已打开的流式源起播（P1）。与 <see cref="PlayWavAsync"/> 共用同一段建链逻辑，
        /// 只是源不由 wavPath 打开。失败时由调用方回退整轨 WAV 路径。
        /// </summary>
        /// <param name="source">已就绪的流式源（<see cref="StreamingWaveReader"/>）。</param>
        /// <param name="reopen">按位置重开管道的工厂（Resume / seek 用）。</param>
        public bool PlayStreamSource(
            WaveFileReader source,
            Func<TimeSpan, WaveFileReader?> reopen,
            OutputMode mode,
            string? deviceIdentifier = null,
            TimeSpan? seekTo = null,
            float? initialSharedGain = null)
        {
            ArgumentNullException.ThrowIfNull(source);
            ArgumentNullException.ThrowIfNull(reopen);

            // ⚠ 顺序：必须先起播、后挂工厂。PlayWavAsync 第一行就是 StopCore()（清场），
            //   它会把 _streamSourceFactory 清成 null —— 先挂的话工厂会被自己的起播清掉，
            //   Resume 就再也拿不到"重开管道"的能力。
            bool ok = PlayWavAsync(
                StreamingSourceSentinel,
                mode,
                deviceIdentifier,
                seekTo,
                requireExact: false,
                sourceIsDsd: false,
                dopPayload: false,
                tempoShifted: false,
                initialSharedGain: initialSharedGain,
                preopenedSource: source);

            // 起播失败时源已被 StopCore 释放，这里只负责别把工厂留在半死状态。
            _streamSourceFactory = ok ? reopen : null;
            return ok;
        }

        public bool PlayWavAsync(string wavPath, OutputMode mode, string? deviceIdentifier = null, TimeSpan? seekTo = null, bool requireExact = false, bool sourceIsDsd = false, bool dopPayload = false, bool tempoShifted = false,
            float? initialSharedGain = null,
            WaveFileReader? preopenedSource = null)
        {
            try
            {
                LastNativeStartRc = 0; // 每次尝试归零；仅 native2 Init 失败时被写成真实 start 返回码
                StopCore();
                if (mode == OutputMode.WasapiShared && initialSharedGain.HasValue)
                    _resumeVolume = Math.Clamp(initialSharedGain.Value, 0f, 1f);

                // 2026-10-07 内存回收：切歌瞬间是安全窗口（StopCore 已把旧 reader 全部 Dispose，
                // 旧数据无人引用）。共享模式下 GC 是「按需回收」，不会主动把内存还给系统，
                // 于是这里补一次 Gen1 回收，把切歌产生的垃圾立刻清掉。
                // 正在播放时 MemProbe 内部会跳过（有 STW 断音风险）。
                try { MemProbe.CollectAfterTrackChange(_isPlaying); }
                catch (Exception caught) { StartupLog.WriteException("HiFiOutputBackend.CollectAfterTrackChange", caught); }

                // 流式源（P1）：源已由调用方打开，没有缓存 WAV 文件可查
                if (preopenedSource == null && !File.Exists(wavPath))
                {
                    LastError = "音频缓存文件不存在：\n" + wavPath;
                    return false;
                }

                _waveFile = preopenedSource ?? OpenWaveSource(wavPath);
                _activeWavPath = wavPath;
                _activeRequireExact = requireExact;
                _activeSourceIsDsd = sourceIsDsd;
                _activeDopPayload = dopPayload;
                _activeTempoShifted = tempoShifted;
                _activeMode = mode;
                _activeDeviceId = deviceIdentifier;
                MemProbe.Log("PlayWavAsync起播分配后");
                // 无缝源（当前+可预加载下一首）：共享/ASIO 走 NAudio wasapi/asio，独占走原生 WASAPI，
                // 均用同一份 SeamlessWaveProvider 做同格式字节级续接 → 单输出会话 gapless。
                _seamless = new SeamlessWaveProvider(_waveFile, wavPath);
                // 交叉淡化：0 = 关闭，行为与加此功能前一致（同格式字节级无缝续接）
                _seamless.SetCrossfade(_crossfadeMs);
                // AB 循环：provider 每会话重建，范围是持久状态，必须重新灌进去
                _seamless.SetLoopRange(_abLoopStartSec, _abLoopEndSec, _abLoopActive);
                // 采样率升频（SRC）：仅在独占模式下有意义（共享模式系统混音器会再重采样一次，
                // ASIO 设备采样率固定且无法预先查询）。设备在独占下不支持目标格式则自动退回不升频。
                // DoP 载荷（整轨预生成的缓存 WAV）与 requireExact 一样必须绕过 DSP/SRC/降混；
                // 但**不**禁止容器协商（requireExactFormat 仍按 requireExact 传），否则 native2 等
                // 原生内核会直接拒绝起播。
                bool bypassDsp = requireExact || dopPayload;
                IWaveSourceProvider srcOut = BuildSrcChain(_seamless, mode, deviceIdentifier, bypassDsp);
                // SRC 是否真正生效（BuildSrcChain 未启用时原样返回 _seamless）——DSP 上游有重采样
                bool srcActive = !ReferenceEquals(srcOut, _seamless);
                IWaveSourceProvider chainInput = srcOut;
                // 多声道（5.1/7.1 转码产物，6ch/8ch）→ 立体声降混：
                // 立体声设备的 WASAPI 共享模式下 IAudioClient::Initialize 会拒绝 6/8 声道格式，
                // 返回 E_INVALIDARG，.NET 侧表现为 "Value does not fall within the expected range"，
                // 整首歌直接播放失败（日志特征：仅多声道曲目失败，2ch 正常）。
                // 降混放在 DSP 链之前，使 EQ / 声道平衡 / 限幅 / 电平表 / 频谱全程按 2 声道工作。
                // requireExact（DSD / DoP 直出）容器本身是 2ch，不触发，保 bit-perfect。
                bool downmixActive = false;
                if (!bypassDsp && chainInput.WaveFormat.Channels > 2)
                {
                    int srcCh = chainInput.WaveFormat.Channels;
                    chainInput = new StereoDownmixSourceProvider(chainInput);
                    downmixActive = true;
                    StartupLog.Write($"多声道降混启用：{srcCh}ch → 2ch（设备为立体声，避免共享模式初始化被拒）");
                }
                // 统一 DSP 链（原生机架：EQ→卷积→RG→压缩→…→Headroom→限幅）：任一激活则包住上游源使
                // DSP 在 NAudio(ASIO/共享) 与原生 WASAPI 独占下都生效（非 bit-perfect）；全部关闭则
                // _dspProvider 内部短路直通。SRC/降混在 DSP 上游 → 限幅天花板收紧 1dB（ECHO 语义）。
                _dspProvider = BuildDspProvider(chainInput, srcActive || downmixActive, bypassDsp);
                // 开启实时电平测量（测量 post-DSP 信号；无 DSP 时只解码测量不改写输出，仍 bit-perfect）。
                // requireExact（DSD/DoP 直出）时独占通道直接读无缝源、不经 DSP 链，测不到也无需测 → 关闭。
                _dspProvider.SetMetering(!bypassDsp);
                // 开启实时频谱采样（与电平表共用同一批 post-DSP 样本；
                // requireExact 即 DSD/DoP 直出时同样测不到 → 关闭）。
                _dspProvider.SetSpectrum(!bypassDsp);
                // 立体声捕获意图重放：新建的 _dspProvider 不带这个标志，
                // 「先切终端页、再开播」或中途切歌都会丢，这里补回来。
                // DSD/DoP 直出时频谱整体关闭，描了也取不到样本，属预期。
                _dspProvider.Spectrum.SetStereoCapture(_stereoCaptureWanted);
                // 输出安全监控统计（峰值 / 削波计数）：同样只测 post-DSP 信号，
                // requireExact（DSD/DoP 直出）不经 DSP 链 → 关闭，保持 1-bit 直通。
                _dspProvider.SetOutputStats(!bypassDsp);
                // 实时变速（2026-10-15）：provider 每个播放会话重建，倍率是持久设置，
                // 必须在这里重新灌进去——否则切到下一首就悄悄回 1x（用户拖动白拖）。
                // 同时把值记住在本对象：UI 之后调 SetPlaybackSpeed 只改这里和当前 provider。
                _speedRate = Math.Clamp(AppSettingsStore.Load().PlaybackRate, 0.5, 2.0);
                _speedPreservePitch = AppSettingsStore.Load().PlaybackRatePreservePitch;
                _dspProvider.SetPlaybackSpeed(_speedRate, _speedPreservePitch);
                switch (mode)
                {
                    case OutputMode.WasapiShared:
                        _device = _sharedOutputFactory == null ? ResolveDeviceForVolume(deviceIdentifier) : null;
                        _output = _sharedOutputFactory?.Invoke() ?? CreateWasapiOut(AudioClientShareMode.Shared, deviceIdentifier, OutputBufferMs);
                        OutputDeviceName = "WASAPI 共享";
                        break;

                    case OutputMode.WasapiExclusive:
                        // 原生 WASAPI 独占（复刻 ECHO）：不经 NAudio sample 转换层，源 PCM 直通，
                        // 避免 "not a supported encoding"(Extensible)；设备不支持源格式时内部降级 FLOAT32。
                        _device = ResolveDeviceForVolume(deviceIdentifier);
                        var natDev = NativeWasapi.GetRenderDeviceById(deviceIdentifier);
                        if (natDev == null)
                        {
                            LastError = "无法解析输出设备。";
                            StartupLog.Write("WasapiExclusive 设备解析失败 id=" + (deviceIdentifier ?? "<默认>") + " diag=" + (NativeWasapi.LastEnumDiag ?? "?"));
                            Cleanup();
                            return false;
                        }

                        // 2026-10-16：只剩原生内核一条路（ECHO 内核选项已删，见 UseEchoCore 注释）。
                        // 设置读取失败时 UseNativeCore()=false，落到 NativeWasapiExclusiveOut 托管兜底。
                        IExclusiveOutput nat = UseNativeCore() ? new NativeCoreOutput()
                            : new NativeWasapiExclusiveOut();
                        nat.BufferMilliseconds = OutputBufferMs; // 事件驱动缓冲跟随设置（默认 100ms，可调低延迟/抗卡顿）
                        // DSP 链在独占下同样生效：传 _dspProvider（包住无缝源，内部短路直通）。
                        // requireExact（DSD/DoP 直出）强制用源原样，禁止 DSP 破坏 1-bit 容器。
                        var natProvider = bypassDsp ? (IWaveSourceProvider)_seamless : (IWaveSourceProvider)_dspProvider;
                        if (!nat.Init(natDev, natProvider, requireExactFormat: requireExact))
                        {
                            // native2 的 start 返回码（0=非 native2 路径/未取到；-1=设备忙；-2=容器不支持）。
                            // 上层只对 -2/0 走 MixFormat 重转兜底；-1 重转也白搭还制造 fallback.wav 竞态。
                            if (nat is NativeCoreOutput nco) LastNativeStartRc = nco.LastStartErrorCode;
                            LastError = nat.LastError ?? "原生 WASAPI 初始化失败";
                            StartupLog.Write("WasapiExclusive 原生初始化失败: " + (nat.LastError ?? "未知") + " | 源格式=" + (_waveFile?.WaveFormat.SampleRate) + "/" + (_waveFile?.WaveFormat.BitsPerSample) + "bit/" + (_waveFile?.WaveFormat.Channels) + "ch" + (LastNativeStartRc != 0 ? " startRc=" + LastNativeStartRc : ""));
                            try { Marshal.ReleaseComObject(natDev); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                            Cleanup();
                            return false;
                        }
                        try { Marshal.ReleaseComObject(natDev); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

                        _native = nat;
                        nat.Failed += Native_Failed; // C3：渲染线程致命错误（如设备静默丢弃护栏）要能停摆并留痕
                        _useNative = true;
                        OutputDeviceName = nat.ActualFormatDescription != null ? "WASAPI 独占（" + nat.ActualFormatDescription + "）" : "WASAPI 独占(原生)";
                        break;

                    case OutputMode.Asio:
                        string driver = deviceIdentifier ?? (AsioOut.GetDriverNames().Length > 0 ? AsioOut.GetDriverNames()[0] : string.Empty);
                        if (string.IsNullOrEmpty(driver))
                        {
                            LastError = "未检测到 ASIO 驱动。";
                            Cleanup();
                            return false;
                        }

                        _device = null; // ASIO 无统一端点音量，靠声卡硬件旋钮
                        // 构造即激活驱动 COM（GetAsioDriverByName），必须落在 STA 专线线程；
                        // 在 MTA 上必报 "Unable to instantiate ASIO. Check if STAThread is set"。
                        _output = AsioInvoke(
                            () =>
                            {
                                var o = new AsioOut(driver);
                                StartupLog.Write(string.Format(
                                    "[ASIO] 驱动已在 STA 宿主线程激活：{0}（宿主持久线程={1} 套间={2}）",
                                    driver, Environment.CurrentManagedThreadId,
                                    System.Threading.Thread.CurrentThread.GetApartmentState()));
                                return o;
                            },
                            "构造 AsioOut(" + driver + ")");
                        OutputDeviceName = "ASIO: " + driver;
                        break;

                    default:
                        LastError = "未知输出模式。";
                        Cleanup();
                        return false;
                }

                Duration = _waveFile.TotalTime;
                // 若调用了 SetSourceDuration（源元数据时长），优先用源时长，规避转码 WAV 尾部 padding 越界。
                // 变速（atempo）例外：此时 WAV 时长 = 原时长 / 倍率，就是真实播放时长，
                // 拿源元数据时长覆盖会让进度条走到 100% 时音频才播了一半 —— 按 WAV 自己的来。
                if (!tempoShifted && _sourceDuration > TimeSpan.Zero && _sourceDuration < Duration)
                {
                    Duration = _sourceDuration;
                }
                var srcWf = _waveFile.WaveFormat;
                SourceFormatDescription = srcWf.SampleRate + "hz / " + srcWf.BitsPerSample + "bit / " + srcWf.Channels + "声道";
                // 链路结构化状态（阶段一地基）：源文件 / 转码 WAV 两段各说各话；
                // 设备端两段在下面的输出分支初始化后填（native 协商值 / NAudio OutputWaveFormat）。
                var wavFmt = new AudioFormat(srcWf.SampleRate, srcWf.BitsPerSample, srcWf.Channels, srcWf.Encoding == WaveFormatEncoding.IeeeFloat);
                ChainFormat.HasSession = true;
                ChainFormat.IsDsdPath = sourceIsDsd;
                ChainFormat.SharedMode = mode == OutputMode.WasapiShared;
                ChainFormat.SourceFile = FfmpegDecoderBackend.LastProbedSourceFormat;
                ChainFormat.SourceFileDescription = sourceIsDsd && FfmpegDecoderBackend.LastProbedSourceFormat == null
                    ? "DSD 1-bit 原生（已转 PCM）"
                    : FfmpegDecoderBackend.LastOriginalSourceDescription;
                // 「整轨 DoP 容器 WAV」直读：文件是标准 PCM WAV，但内容就是 DoP 帧流，独占下绕过 DSP 直通
                // = 真 DSD 直出。徽标/链路按直出呈现，不能标成"已转 PCM"（那是 ffmpeg 转 PCM 的语义）。
                _isDopWav = dopPayload;
                if (_isDopWav)
                {
                    ChainFormat.SourceFileDescription = "DSD 1-bit（DoP 容器 WAV 直读，bit-perfect）";
                }
                ChainFormat.TranscodeWav = wavFmt;
                ChainFormat.Outcome = ComputeTranscodeOutcome(wavFmt);
                // 变速（atempo）会重塑采样值，与 DSP 参与同级地非 bit-perfect：如实上标，
                // 徽标/链路据此显示"变速播放"，绝不因为格式比对一致就谎报直通。
                ChainFormat.TempoShifted = tempoShifted;
                // 阶段二：重采样原因上屏（"设备不支持 96k，已重采样到 48k"）。
                // 仅在计划与当前 WAV 率一致时采用，避免 MixFormat 兜底重转后拿着陈旧计划说话。
                var tplan = FfmpegDecoderBackend.LastTranscodePlan;
                ChainFormat.TranscodeReason = tplan != null && tplan.Resampled && tplan.TargetRate == wavFmt.Rate
                    ? tplan.Reason
                    : null;
                ChainFormat.DeviceOutput = null;
                ChainFormat.Device = DevicePath.Unknown;
                ChainFormat.DeviceEndpointName = null;
                Position = TimeSpan.Zero;
                _pausedPosition = seekTo ?? TimeSpan.Zero;
                _pendingSeekTarget = null;

                // 播放起始前定位到 seekTo（暂停恢复续播的关键：在输出缓冲填充前 seek，避免跳变爆音）
                if (seekTo != null && seekTo.Value > TimeSpan.Zero)
                {
                    try
                    {
                        _waveFile.CurrentTime = seekTo.Value;
                        Position = seekTo.Value;
                    }
                    catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                }

                if (_useNative)
                {
                    _native!.Ended += Native_Ended;
                    if (!_native.Play(_pausedPosition))
                    {
                        LastError = _native.LastError ?? "原生 WASAPI 播放启动失败";
                        Cleanup();
                        return false;
                    }

                    ActualOutputFormat = _native.ActualFormatDescription;
                    // 设备端结构化协商结果（徽标判标志位，不反解析描述串）
                    ChainFormat.DeviceOutput = _native.NegotiatedFormat;
                    ChainFormat.Device = _native.DevicePathKind;
                    ChainFormat.DeviceEndpointName = _native.DeviceEndpointName;
                    NoteChainNegotiation();
                }
                else
                {
                    // 共享/ASIO 走 NAudio：DSP 链 provider 恒存在（DSP 全关时其内部 _active 短路直通→bit-perfect），
                    // 因此播放中开启/调节 DSP 能实时生效；同格式下一首经无缝源无缝续接（gapless）。
                    InitNaudioOutput(mode, deviceIdentifier);
                    CaptureActualOutputFormat();
                    StartupLog.Write("[DSP] HiFi输出（NAudio）挂载统一 DSP 链（内部短路直通按需启用）");
                    _output.PlaybackStopped += Output_PlaybackStopped;
                    if (mode == OutputMode.Asio)
                        AsioInvokeVoid(() => _output!.Play(), "AsioOut.Play"); // driver.Start() 是 COM 调用，回 STA 宿主线程执行
                    else
                        _output!.Play();
                }

                _isPlaying = true;
                CurrentMode = mode;
                // 新播放会话：位置基准归零（_native 已按 seekTo 初始化 _framesWritten，
                // 基准=0 使 Position 显示为 seekTo→绝对进度；无缝续接时才重置基准到新歌起点）。
                _nativePosBaselineFrames = 0;
                _positionTimer.Start();
                // 输出层协商日志（排障"假 bit-perfect"）：源格式 → 模式 → 设备端实际格式 → 对齐dance/降级
                StartupLog.Write(string.Format(
                    "输出启动 mode={0} 源={1}bit/{2}Hz/{3}ch → {4} | 对齐dance={5}",
                    mode,
                    _waveFile?.WaveFormat.BitsPerSample, _waveFile?.WaveFormat.SampleRate, _waveFile?.WaveFormat.Channels,
                    ActualOutputFormat ?? OutputDeviceName ?? "?",
                    (_native?.LastAlignDance == true) ? "是" : "否"));
                // [链路] 结构化摘要（与面板/徽标同一口径 ChainFormat；格式层判定，DSP 另见面板徽标）
                StartupLog.Write(string.Format(
                    "[链路] 源={0} WAV={1} 设备={2} 端点={3} 转码={4} 设备路径={5} 共享={6} 格式判定={7}（DSP 另见徽标）",
                    ChainFormat.SourceFile?.DescribeShort() ?? (ChainFormat.SourceFileDescription ?? "?"),
                    ChainFormat.TranscodeWav?.DescribeShort() ?? "?",
                    ChainFormat.DeviceOutput?.DescribeShort() ?? "?",
                    ChainFormat.DeviceEndpointName ?? "?",
                    ChainFormat.Outcome,
                    ChainFormat.Device,
                    ChainFormat.SharedMode ? "是" : "否",
                    FormatLayerPure() ? "bit-perfect" : "非bit-perfect"));
                return true;
            }
            catch (Exception ex)
            {
                LastError = ex.Message;
                Cleanup();
                Failed?.Invoke(ex);
                return false;
            }
        }

        /// <summary>构建统一 DSP 链（包住无缝源）。始终构建（而非"任一激活才建"），使播放中开启/调节
        /// EQ / 声道平衡 / 限幅时能实时生效（_dspProvider 恒存在，内部 _active 短路直通零开销）。
        /// requireExact（DSD/DoP 直出）由调用处强制用无缝源，不经此链。
        /// upstreamActive：SRC 升频 / 多声道降混发生在 DSP 链上游（限幅天花板收紧 1dB）。</summary>
        private ManagedDspSourceProvider BuildDspProvider(IWaveSourceProvider chainInput, bool upstreamActive = false, bool bypassFluidEq = false)
        {
            var dsp = new ManagedDspSourceProvider(chainInput, bypassFluidEq);
            dsp.SetUpstreamPcmActive(upstreamActive);
            if (_eqCurve != null)
            {
                dsp.UpdateEqCurve(_eqCurve);
            }
            else
            {
                dsp.UpdateEq(_eqGains);
            }

            dsp.UpdateChannel(_channelBalance);
            dsp.UpdateSafety(_safety);
            dsp.SetReplayGain(_rgState, _rgTrackDb, _rgAlbumDb, _rgPeak);
            dsp.SetRoomCorrection(_roomCorrection);
            // 机架顺序 + 压缩器/立体声场/声道矩阵（dsp-rack.json 持久化状态）
            dsp.ApplyRack(_rack);
            // 共享模式当前音量（播放会话重建后同步，避免音量丢失/跳回 100%）；
            // 独占/ASIO 走设备主音量，DSP 链保持全音量（不双重衰减）。
            if (_activeMode != OutputMode.WasapiExclusive && _activeMode != OutputMode.Asio)
            {
                dsp.SetVolumeGain(_resumeVolume);
            }

            return dsp;
        }

        /// <summary>
        /// 构建采样率升频（SRC）层。位于「无缝续接源」与「DSP 链」之间：
        ///   无缝源 → [SRC] → DSP 链 → 输出
        /// 仅在 WASAPI 独占模式下启用（共享模式系统混音器会再重采样一次、ASIO 设备采样率固定
        /// 且无法预先查询）。DSD/DoP 直出（requireExact）绝不允许重采样，直接原样通过。
        /// 设备在独占下不支持目标采样率时自动退回不升频（保守，宁可不升也不播放失败）。
        /// </summary>
        private IWaveSourceProvider BuildSrcChain(SeamlessWaveProvider seamless, OutputMode mode, string? deviceIdentifier, bool requireExact)
        {
            // 只升频：目标必须高于源采样率，否则无意义
            int srcHz = _waveFile?.WaveFormat.SampleRate ?? 0;
            if (_resampleTargetHz <= 0 || requireExact || mode != OutputMode.WasapiExclusive || srcHz <= 0 || _resampleTargetHz <= srcHz)
            {
                _srcStateDescription = _resampleTargetHz <= 0 ? "SRC 关闭"
                    : requireExact ? "DSD/DoP 直出（不升频）"
                    : mode != OutputMode.WasapiExclusive ? "非独占模式（不升频）"
                    : _resampleTargetHz <= srcHz ? "目标(" + _resampleTargetHz + ") ≤ 源(" + srcHz + ")，不升频"
                    : "SRC 关闭";
                return seamless;
            }

            // 设备预检：目标采样率（24bit PCM 或 Float32 任一支持即可，位深由输出器自动协商）不被
            // 支持 → 退回不升频。预检失败（COM 异常等）同样保守退回。
            try
            {
                if (!DeviceSupportsSampleRate(deviceIdentifier, _resampleTargetHz, seamless.WaveFormat.Channels))
                {
                    _srcStateDescription = "设备不支持 " + _resampleTargetHz + "Hz（源 " + srcHz + "Hz）→ 未升频";
                    StartupLog.Write($"SRC 跳过：设备不支持 {_resampleTargetHz}Hz 独占（源 {srcHz}Hz）");
                    return seamless;
                }
            }
            catch (Exception caught)
            {
                _srcStateDescription = "预检失败（" + caught.GetType().Name + "）→ 未升频";
                StartupLog.WriteException("HiFiOutputBackend.BuildSrcChain", caught);
                return seamless;
            }

            try
            {
                var src = new ResamplingSourceProvider(seamless, _resampleTargetHz, _srcQuality, _srcDither);
                _srcStateDescription = (srcHz / 1000.0).ToString("0.#") + "k→" + (_resampleTargetHz / 1000.0).ToString("0.#") + "k（" + _srcQuality + (_srcDither != ResamplingSourceProvider.DitherOff ? "+dither:" + _srcDither : "") + "）";
                StartupLog.Write($"SRC 启用：{srcHz}Hz → {_resampleTargetHz}Hz（WDL 重采样，输出 24bit，质量={_srcQuality}，dither={_srcDither}）");
                return src;
            }
            catch (Exception caught)
            {
                _srcStateDescription = "SRC 初始化失败（" + caught.GetType().Name + "）→ 未升频";
                StartupLog.WriteException("HiFiOutputBackend.BuildSrcChain", caught);
                return seamless;
            }
        }

        /// <summary>预检 WASAPI 独占下设备是否支持目标采样率（24bit PCM 或 Float32 任一即可）。</summary>
        private static bool DeviceSupportsSampleRate(string? deviceIdentifier, int sampleRate, int channels)
        {
            NativeWasapi.IMMDevice? dev = null;
            NativeWasapi.IAudioClient? ac = null;
            try
            {
                dev = NativeWasapi.GetRenderDeviceById(deviceIdentifier);
                if (dev == null)
                {
                    return false;
                }

                ac = NativeWasapi.ActivateAudioClient(dev);
                if (ac == null)
                {
                    return false;
                }

                const uint AUDCLNT_SHAREMODE_EXCLUSIVE = 1;
                var wf24 = NativeWasapi.WAVEFORMATEXTENSIBLE.Make(sampleRate, channels, 24, NativeWasapi.SubTypePcm, 0);
                if (ac.IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE, ref wf24, out _) == NativeWasapi.S_OK)
                {
                    return true;
                }

                var wfF32 = NativeWasapi.WAVEFORMATEXTENSIBLE.Make(sampleRate, channels, 32, NativeWasapi.SubTypeIeeeFloat, 0);
                return ac.IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE, ref wfF32, out _) == NativeWasapi.S_OK;
            }
            catch
            {
                return false;
            }
            finally
            {
                if (ac != null)
                {
                    try { Marshal.ReleaseComObject(ac); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                }

                if (dev != null)
                {
                    try { Marshal.ReleaseComObject(dev); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                }
            }
        }

        /// <summary>是否为 DSD 文件（DSF/DFF）。</summary>
        private static bool IsDsdFile(string path)
        {
            string ext = System.IO.Path.GetExtension(path ?? string.Empty).ToLowerInvariant();
            return ext is ".dsf" or ".dff";
        }

        /// <summary>
        /// DSD/DoP 直出（ECHO 方案：仅 DSF + DSD64/128/256 + 独占/ASIO + DSP 全关）：
        /// 解析 DSF → DsdBitstream → DoP24LeSource（24bit DoP 容器帧）→ 独占原样直通 / ASIO 专用装箱。
        /// 数据 1-bit 从容器直接抽出并封装为 DoP 容器帧，不经 PCM 解码（bit-perfect）。
        /// 守卫链（任一不满足即带原因拒绝，上层转 PCM 回退，绝不静默）：
        ///   ① 容器探头（DsdProbe.Probe）：非 DSF / DFF(含 DST) / 声道>2 / 非 DSD64-256 一律回退；
        ///   ② 输出模式守卫：共享混音器会重采样抹花 DoP 标记，必须独占或 ASIO；
        ///   ③ DSP 守卫：EQ/声道/限幅/ReplayGain/卷积任一激活即回退（会改写容器字节）。
        /// </summary>
        public bool PlayDsdAsync(string dsdPath, string? deviceIdentifier, TimeSpan? seekTo = null, OutputMode mode = OutputMode.WasapiExclusive)
        {
            try
            {
                StopCore();

                if (!File.Exists(dsdPath))
                {
                    LastError = "DSD 文件不存在：\n" + dsdPath;
                    return false;
                }

                _activeMode = mode;

                // 守卫①：只读文件头探测容器/倍率/声道（ECHO DsdProbe 同款，异常/坏头都变带原因拒绝）
                DsdProbeResult probe = DsdProbe.Probe(dsdPath);
                if (!probe.DopSupported)
                {
                    string why = probe.RejectReason ?? "未知原因";
                    LastError = "该 DSD 文件不支持 DoP 直出：" + why;
                    StartupLog.Write("[DSD] DoP 回退 PCM：" + why + " | " + Path.GetFileName(dsdPath));
                    return false;
                }

                // 守卫②：DoP 标记只能原样穿过独占/ASIO（共享混音器按 Windows 默认格式重采样会抹花标记）
                if (mode != OutputMode.WasapiExclusive && mode != OutputMode.Asio)
                {
                    StartupLog.Write("[DSD] DoP 回退 PCM：当前输出模式(" + mode + ")非独占/ASIO");
                    return false;
                }

                // 预加载缓存旁路：命中则直接从盘上读"已装箱好的"DoP 流，绕开实时装箱流水线
                // （2026-09-24 KA13 实测：实时装箱=固定位置卡顿；同一首的预生成 WAV 用本独占出口播=绿灯不卡）。
                // 缓存恒为 24bit 紧凑容器，故 Container32 设置下不走缓存；缓存损坏/异常一律回退实时装箱。
                bool container32 = string.Equals(AppSettingsStore.Load().DopContainerMode, "Container32", StringComparison.OrdinalIgnoreCase);
                DoP24LeSource? dop = null;
                if (!container32 && DsdPreloadService.Enabled && DsdPreloadService.TryGetCached(dsdPath, out string cachedWav))
                {
                    try
                    {
                        dop = DoP24LeSource.FromPrebuilt(cachedWav);
                        StartupLog.Write("[DSD预载] 命中缓存 → 直读（绕开实时装箱）: " + cachedWav);
                    }
                    catch (Exception caught)
                    {
                        dop = null;
                        StartupLog.Write("[DSD预载] 缓存不可用，回退实时装箱: " + caught.Message);
                    }
                }

                if (dop == null)
                {
                    // 解析 DSF → 1-bit 流 → DoP24 封装（32MB 环 + 后台装箱线程；DFF 已在守卫①拦下）
                    dop = new DoP24LeSource(DsdBitstream.Open(dsdPath));
                }

                // 守卫③：DSP 全关。用一次性 DSP 链的真实激活判据（单一事实来源，避免镜像漂移）。
                // 模式已是独占/ASIO → BuildDspProvider 不会挂音量增益；其余任一 DSP 激活即拒。
                var dspProbe = BuildDspProvider(dop, bypassFluidEq: true);
                if (dspProbe.IsActive)
                {
                    LastError = "DoP 直出要求关闭全部 DSP（EQ/声道/限幅/ReplayGain/卷积任一开启即自动回退 PCM）。";
                    StartupLog.Write("[DSD] DoP 回退 PCM：DSP 链处于激活状态（EQ/声道/限幅/ReplayGain/卷积有未关项）");
                    dop.Dispose();
                    return false;
                }

                _dsdSource = dop;
                _isDsd = true;
                _activeWavPath = dsdPath;
                _activeDeviceId = deviceIdentifier;
                SourceFormatDescription = DsdProbe.LevelName(probe.NativeRateHz) + " / " + probe.Channels + "声道 1-bit DSD";
                // DoP 容器摆位：默认 24bit 紧凑（旧行为）；Container32=32bit 标准集装箱（[0][lo][hi][marker]，
                // FiiO 等原生认 DSD 的驱动的正装；2026-09-23 KA13 实测 24bit 紧凑周期性掉锁=一卡一卡）。
                IWaveSourceProvider provider = container32 ? new DoP32PackedSource(dop) : dop;
                // 链路结构化状态：DSD 源（无 PCM 探测值）+ DoP 容器 + 设备端协商（出口分支填）
                ChainFormat.HasSession = true;
                ChainFormat.IsDsdPath = true;
                ChainFormat.SharedMode = false;
                ChainFormat.TempoShifted = false; // DSD/DoP 直出永不变速（显式复位，防上一首 PCM 变速值残留）
                ChainFormat.SourceFile = null;
                ChainFormat.SourceFileDescription = SourceFormatDescription;
                ChainFormat.TranscodeWav = new AudioFormat(provider.WaveFormat.SampleRate, provider.WaveFormat.BitsPerSample, provider.WaveFormat.Channels, false);
                ChainFormat.Outcome = TranscodeOutcome.SameFormat;
                ChainFormat.DeviceOutput = null;
                ChainFormat.Device = DevicePath.Unknown;
                ChainFormat.DeviceEndpointName = null;
                Duration = dop.TotalTime;
                _sourceDuration = dop.TotalTime;
                Position = TimeSpan.Zero;
                _pausedPosition = seekTo ?? TimeSpan.Zero;
                _pendingSeekTarget = null;

                bool ok = mode == OutputMode.Asio
                    ? StartDsdAsio(dop, probe, deviceIdentifier, seekTo)
                    : StartDsdExclusive(dop, provider, probe, deviceIdentifier, seekTo);
                if (!ok)
                {
                    return false; // 失败已置 LastError/日志并 Cleanup
                }

                return true;
            }
            catch (Exception ex)
            {
                LastError = ex.Message;
                Cleanup();
                Failed?.Invoke(ex);
                return false;
            }
        }

        /// <summary>DSD/DoP 独占出口：NativeWasapiExclusiveOut requireExact（禁降级），DoP 容器原样直通设备。
        /// provider=实际喂给独占渲染线程的容器（24bit 紧凑=DoP24LeSource 本体；32bit 标准=DoP32PackedSource 转运层）。</summary>
        private bool StartDsdExclusive(DoP24LeSource dop, IWaveSourceProvider provider, DsdProbeResult probe, string? deviceIdentifier, TimeSpan? seekTo)
        {
            _device = ResolveDeviceForVolume(deviceIdentifier);
            var natDev = NativeWasapi.GetRenderDeviceById(deviceIdentifier);
            if (natDev == null)
            {
                LastError = "无法解析输出设备。";
                Cleanup();
                return false;
            }

            var nat = new NativeWasapiExclusiveOut();
            nat.BufferMilliseconds = OutputBufferMs; // DSD/DoP 直出同样遵循事件驱动缓冲设置
            if (!nat.Init(natDev, provider, requireExactFormat: true))
            {
                LastError = nat.LastError ?? "DSD/DoP 独占初始化失败";
                StartupLog.Write("DSD 独占初始化失败: " + LastError
                    + " | DoP容器=" + provider.WaveFormat.SampleRate + "/" + provider.WaveFormat.BitsPerSample + "bit/" + provider.WaveFormat.Channels + "ch"
                    + " | native=" + probe.NativeRateHz);
                try { Marshal.ReleaseComObject(natDev); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                Cleanup();
                return false;
            }

            try { Marshal.ReleaseComObject(natDev); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

            _native = nat;
            nat.Failed += Native_Failed; // C3：DSD/DoP 直出路同样接致命错误（ECHO/自研两侧行为一致）
            _useNative = true;
            OutputDeviceName = nat.ActualFormatDescription != null
                ? "WASAPI 独占（DSD/DoP " + nat.ActualFormatDescription + "）"
                : "WASAPI 独占（DSD/DoP）";

            if (seekTo != null && seekTo.Value > TimeSpan.Zero)
            {
                try { dop.Seek(seekTo.Value); Position = seekTo.Value; } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
            }

            _native.Ended += Native_Ended;
            // 起播前等后台预读线程把 ring 填够预缓冲（对齐 ECHO 的 startupPrebuffer），
            // 避免"边解边播受磁盘/解码速度影响"导致的起播欠载/卡顿（Ring 空时 render 会补 0x69 静音但那是无声间断）。
            dop.WaitForPrefill(TimeSpan.FromMilliseconds(1200));
            if (!_native.Play(_pausedPosition))
            {
                LastError = _native.LastError ?? "DSD/DoP 播放启动失败";
                Cleanup();
                return false;
            }

            ActualOutputFormat = _native.ActualFormatDescription;
            // 设备端结构化协商结果（DSD/DoP：容器协商值，IsDsdPath 已置位）
                    ChainFormat.DeviceOutput = _native.NegotiatedFormat;
                    ChainFormat.Device = _native.DevicePathKind;
                    ChainFormat.DeviceEndpointName = _native.DeviceEndpointName;
                    NoteChainNegotiation();
                    _isPlaying = true;
            CurrentMode = OutputMode.WasapiExclusive;
            _nativePosBaselineFrames = 0;
            _positionTimer.Start();
            StartupLog.Write(string.Format(
                "DSD直出启动 源={0} {1}/{2}ch 1-bit → DoP容器={3}Hz/{4}bit/{5}ch → 设备=[{6}] | bit-perfect，CPU DSP/音量已绕过",
                Path.GetFileName(_activeWavPath ?? "?"), DsdProbe.LevelName(probe.NativeRateHz), probe.Channels,
                provider.WaveFormat.SampleRate, provider.WaveFormat.BitsPerSample, provider.WaveFormat.Channels,
                ActualOutputFormat ?? OutputDeviceName ?? "?"));
            StartupLog.Write(string.Format(
                "[链路] DSD 源={0} DoP容器={1}Hz/{2}bit/{3}ch 设备={4} 端点={5} 设备路径={6} 格式判定={7}（DSP 另见徽标）",
                SourceFormatDescription,
                provider.WaveFormat.SampleRate, provider.WaveFormat.BitsPerSample, provider.WaveFormat.Channels,
                ChainFormat.DeviceOutput?.DescribeShort() ?? "?",
                ChainFormat.DeviceEndpointName ?? "?",
                ChainFormat.Device,
                FormatLayerPure() ? "bit-perfect" : "非bit-perfect"));
            return true;
        }

        /// <summary>
        /// DSD/DoP ASIO 出口：DoP 24bit 容器经 AsioDoPProvider 重铸为 32bit Int32LSB 右对齐装箱
        /// （[lo][hi][marker][0]），绝不经过 Widen24To32Provider（value&lt;&lt;8 会把标记挤出数据字节）。
        /// 全链路 STA：构造（激活驱动 COM）/Init/Play 都回 STA 宿主线程（MTA 必失败）。
        /// FiiO KA13 无 ASIO 驱动，本路径默认不可达；fail-closed：任何一步失败即整体失败，由上层回退 PCM。
        /// </summary>
        private bool StartDsdAsio(DoP24LeSource dop, DsdProbeResult probe, string? deviceIdentifier, TimeSpan? seekTo)
        {
            string driver = deviceIdentifier ?? (AsioOut.GetDriverNames().Length > 0 ? AsioOut.GetDriverNames()[0] : string.Empty);
            if (string.IsNullOrEmpty(driver))
            {
                LastError = "未检测到 ASIO 驱动。";
                Cleanup();
                return false;
            }

            _device = null; // ASIO 无统一端点音量，靠声卡硬件旋钮
            // DoP 24bit → 32bit 专用装箱（不经 Widen24To32Provider：标记会被挤位）
            var asioProv = new AsioDoPProvider(dop);
            // 构造即激活驱动 COM（GetAsioDriverByName），必须落在 STA 专线线程；
            // 在 MTA 上必报 "Unable to instantiate ASIO. Check if STAThread is set"。
            _output = AsioInvoke(
                () =>
                {
                    var o = new AsioOut(driver);
                    StartupLog.Write(string.Format(
                        "[ASIO] 驱动已在 STA 宿主线程激活：{0}（宿主持久线程={1} 套间={2}）",
                        driver, Environment.CurrentManagedThreadId,
                        System.Threading.Thread.CurrentThread.GetApartmentState()));
                    return o;
                },
                "构造 AsioOut(" + driver + ")");
            if (_output == null)
            {
                LastError = "ASIO 驱动构造失败。";
                Cleanup();
                return false;
            }

            _asioWiden24 = false; // DoP 走专用装箱，不经 24-in-32 扩容
            OutputDeviceName = "ASIO: " + driver;

            // Init 里一排 COM 调用（Capabilities/SetSampleRate/CreateBuffers…），必须回 STA 宿主线程。
            // fail-closed：Init 抛异常即整体失败（PlayDsdAsync 的 catch 接管），不硬撑。
            // 喂料器（同 PCM 路径）：AsioDoPProvider 的装箱也从驱动回调线程搬到 feeder 线程；
            // ring 空时补合法 DoP 静音帧（不松 DoP 锁）。字节链一个不改。
            IWaveProvider asioInitSrc = asioProv;
            if (AsioFeederEnabled())
            {
                _asioFeeder?.Dispose();
                _asioFeeder = new AsioFeederProvider(asioProv, dopSilence: true);
                _asioFeeder.Start();
                asioInitSrc = _asioFeeder;
                StartupLog.Write("[ASIO] DoP 出口启用喂料器（装箱+备货全在 feeder 线程，驱动回调只 memcpy）");
            }
            else
            {
                _asioFeeder?.Dispose();
                _asioFeeder = null;
            }

            AsioInvokeVoid(() => _output!.Init(asioInitSrc), "AsioOut.Init(DoP)");
            _output.PlaybackStopped += Output_PlaybackStopped;

            if (seekTo != null && seekTo.Value > TimeSpan.Zero)
            {
                try { dop.Seek(seekTo.Value); Position = seekTo.Value; } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
            }

            // 起播前等后台装箱线程把 ring 填够预缓冲（同独占路径）
            dop.WaitForPrefill(TimeSpan.FromMilliseconds(1200));
            AsioInvokeVoid(() => _output!.Play(), "AsioOut.Play(DoP)"); // driver.Start() 是 COM 调用，回 STA 宿主线程执行
            _isPlaying = true;
            CurrentMode = OutputMode.Asio;
            _positionTimer.Start();
            // AsioOut 不暴露协商格式属性（CaptureActualOutputFormat 取不到），但容器格式由我们亲手构造，据实标注
            ActualOutputFormat = driver + " DoP " + asioProv.WaveFormat.SampleRate + "Hz/" + asioProv.WaveFormat.BitsPerSample + "bit/" + asioProv.WaveFormat.Channels + "ch（Int32LSB 右对齐装箱）";
            ChainFormat.DeviceOutput = null; // 设备端实际协商值取不到：不假设，留空待设备日志佐证
            ChainFormat.DeviceEndpointName = "ASIO DoP 装箱(Int32LSB)";
            StartupLog.Write(string.Format(
                "DSD直出启动(ASIO) 源={0} {1}/{2}ch 1-bit → DoP容器={3}Hz/{4}bit → Int32LSB装箱={5}Hz/32bit/2ch | 驱动={6} | bit-perfect，CPU DSP/音量已绕过",
                Path.GetFileName(_activeWavPath ?? "?"), DsdProbe.LevelName(probe.NativeRateHz), probe.Channels,
                dop.WaveFormat.SampleRate, dop.WaveFormat.BitsPerSample,
                asioProv.WaveFormat.SampleRate, driver));
            StartupLog.Write(string.Format(
                "[链路] DSD 源={0} DoP容器={1}Hz/{2}bit/{3}ch 设备={4} 端点={5} 设备路径={6} 格式判定={7}（DSP 另见徽标）",
                SourceFormatDescription,
                dop.WaveFormat.SampleRate, dop.WaveFormat.BitsPerSample, dop.WaveFormat.Channels,
                ChainFormat.DeviceOutput?.DescribeShort() ?? "?",
                ChainFormat.DeviceEndpointName ?? "?",
                ChainFormat.Device,
                FormatLayerPure() ? "bit-perfect" : "非bit-perfect"));
            return true;
        }

        /// <summary>暂停播放：释放输出，记录暂停位置。（Echo 风格：暂停释放独占，避免 Pause/Play 缓冲重建爆音。）</summary>
        public void Pause()
        {
            if ((_output == null && _native == null) || !_isPlaying)
            {
                return;
            }

            // 若渲染线程刚刚无缝切入下一首、但 UI 定时器还未消费 SwitchedToNext：
            // 先完成无缝切轨同步，确保 _activeWavPath 与暂停点同属新曲，而不是拿旧曲末尾时间去重建新曲或旧曲。
            if (_seamless != null && _seamless.SwitchedToNext)
            {
                ConsumeSeamlessSwitch();
            }
            else if (!string.IsNullOrEmpty(_seamless?.CurrentPath))
            {
                _activeWavPath = _seamless.CurrentPath;
            }

            // 暂停点用当前显示的播放位置（Position）：seek 后 HiFiOutputBackend.Seek 已把 Position 设为用户 seek 目标，
            // 正常播放时是 UpdatePosition 维护的实时位置。不要依赖渲染线程异步消费后的 reader 游标，
            // 否则 seek→暂停的瞬间可能记录成错误位置（如读到文件尾）导致恢复后误判已播完而切歌。
            _pausedPosition = _pendingSeekTarget ?? Position;
            _pendingSeekTarget = null;
            // 记录暂停瞬间的真实设备主音量（此时设备音量仍是用户当前设定），供恢复时回到该值
            _pausedDeviceVol = GetDeviceVolume();

            // 完全释放输出（Stop + Dispose），记录激活参数以便恢复时重建
            OutputMode savedMode = _activeMode;
            string? savedDev = _activeDeviceId;
            // ⚠ 流式工厂必须跨 StopCore 保存：Pause 走的就是 StopCore，
            //   若被它清掉，Resume 就再也拿不到"重开管道"的能力（流式源没有缓存 WAV 可回退）。
            Func<TimeSpan, WaveFileReader?>? savedStreamFactory = _streamSourceFactory;
            StopCore();
            _streamSourceFactory = savedStreamFactory;
            _activeMode = savedMode;
            _activeDeviceId = savedDev;
            CurrentMode = savedMode;
            _isPlaying = false;
            _positionTimer.Stop();
        }

        /// <summary>恢复播放：彻底重建输出并从暂停点续播，规避独占 Pause/Play 的不连续爆音。</summary>
        public void Resume()
        {
            if ((_output != null || _native != null) || string.IsNullOrEmpty(_activeWavPath))
            {
                return;
            }

            // 用缓存的激活参数完全重建输出，并在启动缓冲前定位到暂停点
            TimeSpan resumeAt = _pausedPosition;
            bool ok;
            if (_streamSourceFactory != null)
            {
                // 流式源（P1）：没有缓存 WAV 可重开，按暂停点重开一段管道。
                // 拿不到新源就放弃本次恢复（保留暂停态），不静默掉回整轨路径。
                Func<TimeSpan, WaveFileReader?>? factory = _streamSourceFactory;
                WaveFileReader? reopened = factory(resumeAt);
                if (reopened == null)
                {
                    StartupLog.Write("[流式] 恢复时重开管道失败，保持暂停状态");
                    return;
                }

                ok = PlayWavAsync(
                    StreamingSourceSentinel,
                    _activeMode,
                    _activeDeviceId,
                    resumeAt,
                    requireExact: _activeRequireExact,
                    sourceIsDsd: _activeSourceIsDsd,
                    dopPayload: _activeDopPayload,
                    tempoShifted: _activeTempoShifted,
                    preopenedSource: reopened);
                // 同 PlayStreamSource：起播内的 StopCore 会清工厂，成功后回填，保证可反复暂停恢复。
                _streamSourceFactory = ok ? factory : null;
            }
            else if (_isDsd || IsDsdFile(_activeWavPath ?? ""))
            {
                // DSD/DoP 恢复：沿用原来的输出模式（独占/ASIO），不要在 Resume 时悄悄降级
                ok = PlayDsdAsync(_activeWavPath ?? "", _activeDeviceId, resumeAt, _activeMode);
            }
            else
            {
                ok = PlayWavAsync(
                    _activeWavPath,
                    _activeMode,
                    _activeDeviceId,
                    resumeAt,
                    requireExact: _activeRequireExact,
                    sourceIsDsd: _activeSourceIsDsd,
                    dopPayload: _activeDopPayload,
                    tempoShifted: _activeTempoShifted);
            }

            if (!ok)
            {
                return;
            }

            _isPlaying = true;
            _positionTimer.Start();
        }

        public void Stop()
        {
            StopCore();
            Position = TimeSpan.Zero;
            OutputDeviceName = null;
            ActualOutputFormat = null;
            SourceFormatDescription = null;
            ChainFormat.Reset();
            CurrentMode = null;
        }

        public void Seek(TimeSpan position)
        {
            Position = position;
            _pausedPosition = position;

            if (_useNative && _native != null)
            {
                // 播放中 seek：交由 render 线程安全重定位（避免与正在读源的线程直接竞争）。
                // 记录待消费目标，避免随后 updatePosition/Pause 用尚未更新的 FramesWritten 把它覆盖（选进度后进度条不变/从头重播）。
                _pendingSeekTarget = position;
                _native.SeekTo(position);
                return;
            }

            if (_isDsd && !_useNative && _dsdSource != null)
            {
                // DSD/DoP + ASIO：DoP 源自带环（Seek 内部冲刷环 + 生产者重定位），直接 seek 源
                try { _dsdSource.Seek(position); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                _asioFeeder?.Reset(position); // 喂料器 ring 里是 seek 前的旧存货，清掉重灌（否则先播旧音频再跳位）
                return;
            }

            if (_waveFile == null)
            {
                // 暂停时 wav 已释放；仅记录目标位置，Resume 时会从该处续播。
                return;
            }

            try
            {
                _waveFile.CurrentTime = position;
            }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

            _asioFeeder?.Reset(position); // 同上：丢弃 seek 前存货，从新位置重灌（feeder 从 reader 新位置读）
        }

        /// <summary>暂停前记录的真实设备主音量（供恢复使用）；未暂停或无设备返回 -1。</summary>
        public float GetPausedDeviceVolume() => _pausedDeviceVol;

        /// <summary>该设备不支持 IAudioEndpointVolume（独占模式下的 USB DAC 很常见）。
        /// 一旦确认就记下来，后续不再反复 QueryInterface —— 每次失败都要抛一次 COM 异常
        /// 并写一条日志，异常开销 + 磁盘写入都不小（2026-09-22 修）。</summary>
        private bool _endpointVolumeUnsupported;

        /// <summary>当前设备主音量标量 0..1；无设备/ASIO 返回 -1（未知）。</summary>
        public float GetDeviceVolume()
        {
            if (_endpointVolumeUnsupported)
            {
                return -1f;
            }

            try
            {
                // 注意：AudioEndpointVolume 的 COM QueryInterface 在独占模式/部分设备上
                // 会抛 InvalidCastException(E_NOINTERFACE)，必须整体包 try，不能只包取值。
                if (_device?.AudioEndpointVolume != null)
                {
                    return _device.AudioEndpointVolume.MasterVolumeLevelScalar;
                }
            }
            catch (InvalidCastException)
            {
                // 这是设备能力的固有事实（0x80004002 E_NOINTERFACE），不是偶发错误：
                // 记下来以后不再尝试，避免"每次查询抛一次异常 + 刷一条日志"。
                _endpointVolumeUnsupported = true;
                global::CelesteMusicPlayer.StartupLog.Write("[设备音量] 当前设备不支持端点音量接口（独占 DAC 常见），后续不再查询");
            }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

            return -1f;
        }

        /// <summary>HiFi 软件音量开关（设置页驱动，播放中可切）。开启后独占/ASIO 下滑块改走 DSP 链采样级衰减
        /// （音量≠100% 即破坏 bit-perfect，UI 徽标会提示"音量"），端点主音量归位满幅避免双重衰减。
        /// DSD/DoP 直出不经 DSP 链，此开关对它无效。</summary>
        public bool SoftwareVolumeEnabled
        {
            get => _softVolumeEnabled;
            set => _softVolumeEnabled = value;
        }

        /// <summary>软件音量当前是否真正在生效（开关开 + 独占/ASIO + 非 DSD 直出 + 音量≠100%）。
        /// 直通徽标据此提示"非 bit-perfect：音量"。</summary>
        public bool IsSoftwareVolumeActive => _softVolumeEnabled && !_isDsd
            && (CurrentMode == OutputMode.WasapiExclusive || CurrentMode == OutputMode.Asio)
            && Math.Abs(_resumeVolume - 1f) > 0.0001f;

        public void SetVolume(float volume)
        {
            _resumeVolume = Math.Clamp(volume, 0f, 1f);
            bool hifiDevice = CurrentMode == OutputMode.WasapiExclusive || CurrentMode == OutputMode.Asio;

            // HiFi 软件音量（设置页开关）：独占/ASIO 下经 DSP 链做采样级衰减，音量≠100% 即破坏
            // bit-perfect（徽标会提示"音量"）。端点主音量先归位满幅，避免与设备音量双重衰减。
            // DSD/DoP 直出不经 DSP 链（requireExact 直接用无缝源），此分支不会命中。
            if (_softVolumeEnabled && hifiDevice && !_isDsd)
            {
                try
                {
                    // AudioEndpointVolume 的 COM QueryInterface 在独占模式/部分设备上会抛
                    // InvalidCastException(E_NOINTERFACE)，必须整体包 try，不能只包赋值。
                    if (_device?.AudioEndpointVolume != null)
                    {
                        _device.AudioEndpointVolume.MasterVolumeLevelScalar = 1f;
                    }
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

                _dspProvider?.SetVolumeGain(_resumeVolume);
                return;
            }

            // 独占/ASIO（及 DSD 直出）：bit-perfect，控设备主音量——滑块 100%→满、其它非线性压缩（slider²）。
            if (hifiDevice || (_isDsd))
            {
                try
                {
                    // AudioEndpointVolume 的 COM QueryInterface 在独占模式/部分设备上会抛
                    // InvalidCastException(E_NOINTERFACE)，必须整体包 try，不能只包赋值。
                    if (_device?.AudioEndpointVolume != null)
                    {
                        float dev = _resumeVolume * _resumeVolume;
                        _device.AudioEndpointVolume.MasterVolumeLevelScalar = dev;
                    }
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

                return;
            }

            // 共享模式：NAudio WasapiOut.Volume 抛 NotSupportedException（不支持软件音量），
            // 必须经 DSP 链做采样级增益（只影响本播放器，绝不动系统音/设备主音量，避免"共享音量突然变大"）。
            _dspProvider?.SetVolumeGain(_resumeVolume);
        }

        private void Output_PlaybackStopped(object? sender, StoppedEventArgs e)
        {
            _isPlaying = false;
            _positionTimer.Stop();
            Position = Duration;
            PlaybackStopped?.Invoke();
        }

        private void Native_Ended()
        {
            _isPlaying = false;
            _positionTimer.Stop();
            Position = Duration;
            PlaybackStopped?.Invoke();
        }

        /// <summary>
        /// 自研/ECHO 渲染线程致命错误（如 2026-09-23 C3 设备静默丢弃护栏触发）：
        /// 大声记日志 + 停摆（不自动切歌）。
        /// 刻意不走 <see cref="PlaybackStopped"/>——那是"播完"语义（上层据此自动切下一首）；
        /// 致命错误必须原地停下并留痕，不能悄悄跳歌装作没事。
        /// </summary>
        private void Native_Failed(Exception ex)
        {
            StartupLog.Write("[输出致命错误] " + ex.Message);
            LastError = ex.Message;
            if (_isPlaying)
            {
                _isPlaying = false;
                _positionTimer.Stop();
            }

            Failed?.Invoke(ex);
        }

        /// <summary>
        /// 消费一次 SeamlessWaveProvider 的无缝切轨：同步当前 reader、_activeWavPath、Duration 与 Position，
        /// 并通知上层推进队列/界面。UpdatePosition 与 Pause 共用，避免切换后暂停恢复误用首曲 WAV。
        /// </summary>
        private void ConsumeSeamlessSwitch()
        {
            if (_seamless == null || !_seamless.SwitchedToNext)
            {
                return;
            }

            StartupLog.Write($"[无缝诊断] 已无缝续接到下一首 (initiator={(_useNative?"独占native":"naudio")})");
            // 2026-10-07 内存排查：旧 PCM 在此刻被顶替。若泄漏已修，这里应当出现
            // 「已释放被换下的旧 reader」，且非托管内存不出现 +136MB 的跳增。
            MemProbe.Log("无缝切换到下一首后");
            _seamless.ResetSwitchFlag(); // 允许下一次无缝切换
            // 同步到已无缝切入的下一首：源 reader / 活跃 WAV 路径 / 时长 / 位置，保证 Position/Duration 与暂停恢复都正确
            var nextReader = _seamless.Current;
            string? nextPath = _seamless.CurrentPath;
            if (!string.IsNullOrEmpty(nextPath))
            {
                _activeWavPath = nextPath;
            }
            if (nextReader != null && !ReferenceEquals(nextReader, _waveFile))
            {
                _waveFile?.Dispose();
                _waveFile = nextReader;
                // 无缝续接到下一首：_sourceDuration 是上一首歌的残留（无缝路径从不重新探测新歌时长），
                // 继续沿用会把新歌 Duration 错钳成上一首时长 → 进度条卡死、播完不切歌。这里清空，
                // 让 Duration 取新 reader 的真实 WAV 时长。
                _sourceDuration = TimeSpan.Zero;
                Duration = _waveFile.TotalTime;
            }
            // 无缝续接到下一首：位置基准重置为当前累计帧，使下一首从 0 起算（不跨曲累加）。
            if (_native != null)
            {
                _nativePosBaselineFrames = _native.FramesWritten;
            }

            TimeSpan nextPos = TimeSpan.Zero;
            if (_waveFile != null)
            {
                try
                {
                    TimeSpan curTime = _waveFile.CurrentTime;
                    if (curTime > TimeSpan.Zero)
                    {
                        nextPos = Duration > TimeSpan.Zero && curTime > Duration ? Duration : curTime;
                    }
                }
                catch { nextPos = TimeSpan.Zero; }
            }
            Position = nextPos;
            SeamlessTrackChanged?.Invoke();
        }

        private void UpdatePosition()
        {
            if (!_isPlaying)
            {
                return;
            }

            // SeamlessWaveProvider releases the previous reader on the render thread.
            // Adopt the new reader BEFORE reading Position: _waveFile may already be disposed.
            // NAudio WasapiOut/AsioOut 在数据源自然播放到末尾时，若不主动 Stop，PlaybackStopped 事件不会触发
            // （实测 HasReachedEnd=true 但 PlaybackState 仍为 Playing），导致“播完不自动下一首”。
            // 若共享/ASIO 已预加载同格式下一首，则由无缝源自动续接（不 Stop → gapless），并通知上层切换。
            if (_seamless != null && _seamless.SwitchedToNext)
            {
                ConsumeSeamlessSwitch();
            }

            if (_useNative && _native != null)
            {
                // 用数据源 reader 的实时游标作为位置（渲染线程读取同一 reader，反映真实播放进度）：
                // 无缝续接后 _seamless.Current 变为下一首 reader（位置从 0），seek 后 CurrentTime 即被更新，
                // 避免依赖跨曲累加的 _framesWritten 相对基准（seek/暂停恢复/续接时不一致）。
                if (_isDsd)
                {
                    // DSD/DoP：无 WaveFileReader，用独占写帧数 / 容器帧率换算绝对进度
                    int rate = _native.SampleRateValue;
                    if (_pendingSeekTarget is TimeSpan t)
                    {
                        // 播放中 seek 目标尚未被 render 消费（FramesWritten 未更新）：显示 seek 目标，
                        // 待 FramesWritten 追上目标后清除，恢复正常进度，避免选进度后进度条不动/回头。
                        Position = t;
                        if (rate > 0 && _native.FramesWritten >= (long)(t.TotalSeconds * rate))
                        {
                            _pendingSeekTarget = null;
                        }
                    }
                    else
                    {
                        Position = rate > 0 ? TimeSpan.FromSeconds((double)_native.FramesWritten / rate) : TimeSpan.Zero;
                    }

                    // 诊断：DSD ring 预读欠载补静音统计（>0 说明预读跟不上/起播冷启动→短暂无声，是潜在卡顿点）。
                    // 限频记录，便于与"雪花/卡顿"音频现象对照定位根因。
                    if (_dsdSource != null && Position.TotalSeconds - _lastDsdPrefillLogSec > 2.0 && _dsdSource.PrefillFrames > 0)
                    {
                        _lastDsdPrefillLogSec = Position.TotalSeconds;
                        StartupLog.Write($"[DSD诊断] ring预读欠载补静音帧累计={_dsdSource.PrefillFrames} (t={Position.TotalSeconds:F1}s)");
                    }
                }
                else
                {
                    // ASIO 喂料器模式下 reader 游标超前于实际播放（feeder 提前备货），
                    // 用 feeder「已播出量」为准：进度与正在播放的声音一致，不跑秒。
                    if (_asioFeeder != null)
                    {
                        Position = _asioFeeder.PlaybackPosition;
                        LogAsioUnderrunThrottled();
                    }
                    else
                    {
                        var curReader = _seamless?.Current ?? _waveFile;
                        Position = curReader != null ? curReader.CurrentTime : TimeSpan.Zero;
                    }
                }
            }
            else if (_isDsd && _dsdSource != null)
            {
                // DSD/DoP + ASIO：无渲染线程写帧计数。喂料器模式下 DoP 源游标同样超前，
                // 同样以 feeder 已播出量为准；旧直读路径沿用源游标（持锁读，Seek 时同步归位）。
                if (_asioFeeder != null)
                {
                    Position = _asioFeeder.PlaybackPosition;
                    LogAsioUnderrunThrottled();
                }
                else
                {
                    int rate = _dsdSource.WaveFormat.SampleRate;
                    Position = rate > 0 ? TimeSpan.FromSeconds((double)_dsdSource.FramesRead / rate) : TimeSpan.Zero;
                }

                // 诊断：DSD ring 预读欠载补静音统计（>0 说明预读跟不上/起播冷启动→短暂无声，是潜在卡顿点）。
                // 限频记录，便于与"雪花/卡顿"音频现象对照定位根因。
                if (Position.TotalSeconds - _lastDsdPrefillLogSec > 2.0 && _dsdSource.PrefillFrames > 0)
                {
                    _lastDsdPrefillLogSec = Position.TotalSeconds;
                    StartupLog.Write($"[DSD诊断] ring预读欠载补静音帧累计={_dsdSource.PrefillFrames} (t={Position.TotalSeconds:F1}s)");
                }
            }
            else if (_waveFile != null)
            {
                Position = _waveFile.CurrentTime;
            }
            else
            {
                return;
            }

            bool sourceExhausted = false;
            if (_isDsd)
            {
                // DSD：无 WaveFileReader，用播放位置≥源总时长判定播完（触发 Stop→下层切下一首）。
                // 独占与 ASIO 两条出口都适用（ASIO DoP 位置由 DoP 源游标推进，见 UpdatePosition）。
                sourceExhausted = Duration > TimeSpan.Zero && Position >= Duration;
            }
            else if (_asioFeeder != null)
            {
                // ASIO 喂料器：feeder 提前读源，reader 游标超前于真实播放，不能当判据。
                // 「上游读尽 + ring 存货播空」= 真播完（有无缝续接时上游不会读尽，gapless 不受影响；
                // 无下一首读尽后 Drained 才 true，歌尾不会被切）。
                sourceExhausted = _asioFeeder.Drained;
            }
            else if (_waveFile != null && _waveFile.Length > 16
                && (!_useNative || (_native?.IsStarted == true))) // native 模式下仅在渲染线程真正启动时判定，避免重建窗口期的旧 reader 误判为已读尽
            {
                if (_useNative && _native is NativeCoreOutput nativeCore)
                {
                    // 自研原生内核：feeder 灌 ring 常备 1.5s 存货，reader 到头时尾巴还在 ring/设备里。
                    sourceExhausted = nativeCore.IsDrained;
                }
                else
                {
                    // 数据源已真实读到末尾（最可靠，避免依赖被源时长改短的 Duration；DSD 转码 WAV 读尽即播完）。
                    // 阈值与 SeamlessWaveProvider.HasReadyNext 的 -8 对齐，避免"源已读尽但续接尚未标记"的窗口被误判为需要重建。
                    // 要求 Position>0 且 Length>16，避免空/极小缓存文件（Length 异常小）在开播即被误判为已读尽。
                    sourceExhausted = _waveFile.Position >= _waveFile.Length - 8 && _waveFile.Position > 0;
                }
            }

            // 修复：外层判定原来要求 _waveFile!=null，导致 DSD(_waveFile 恒 null) 播完(sourceExhausted)永不触发
            // Stop→自动切下一首，进度条延续不切歌。改为仅要求 Duration>0 且 sourceExhausted（DSD 走 _native.Stop，PCM 走 _waveFile/_output）。
            if (Duration > TimeSpan.Zero && sourceExhausted)
            {
                // 有可续接的下一首：交给无缝源，不主动 Stop（播完检测挪到切歌后）
                if (_seamless != null && _seamless.HasReadyNext)
                {
                    // 本轮末尾不 Stop；切换下一首后由上层 PrepareNext 继续预加载
                }
                else
                {
                    bool sameObj = _seamless?.Current != null && _waveFile != null && ReferenceEquals(_seamless.Current, _waveFile);
                    var pc = _seamless?.ProbeCurrentState;
                    StartupLog.Write($"[无缝诊断] 决定 Stop→重建: durSec={Duration.TotalSeconds:F1} posSec={Position.TotalSeconds:F1} srcExh={sourceExhausted} wavefileLen={( _waveFile!=null?_waveFile.Length:"null")} wavefilePos={( _waveFile!=null?_waveFile.Position.ToString():"null")} seamlessCurrent{( _seamless!=null&&_seamless.Current!=null?"=wave:"+sameObj:  _seamless!=null?"=null":"无")} curPos={( pc?.Pos.ToString() ?? "-")}/{( pc?.Len.ToString() ?? "-")} nextMounted={(_seamless?.NextMounted==true)} switched={(_seamless?.SwitchedToNext==true)}");
                    try
                    {
                        if (_useNative && _native != null)
                        {
                            _native.Stop(); // 停止渲染线程
                            if (!_isPlaying) { /* already stopping */ }
                            else { PlaybackStopped?.Invoke(); } // 原生 Stop 不触发 Ended（_requestStop），手动通知上层切下一首
                        }
                        else
                        {
                            if (_activeMode == OutputMode.Asio)
                                AsioInvokeVoid(() => _output!.Stop(), "AsioOut.Stop(播完重建)"); // driver.Stop() 是 COM 调用
                            else
                                _output?.Stop(); // 触发 Output_PlaybackStopped（内含 PlaybackStopped）
                        }
                    }
                    catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                }
            }

            PositionChanged?.Invoke(Position);
        }

        private void StopCore()
        {
            _positionTimer.Stop();
            if (_output != null)
            {
                var outp = _output;
                _output.PlaybackStopped -= Output_PlaybackStopped;
                bool asio = _activeMode == OutputMode.Asio;
                try
                {
                    if (asio) AsioInvokeVoid(() => outp.Stop(), "AsioOut.Stop"); // driver.Stop() 是 COM 调用
                    else outp.Stop();
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

                try
                {
                    // ASIO 的 Dispose 释放驱动 COM（DisposeBuffers/ReleaseComAsioDriver）且带终结器：
                    // 决不能落到 GC 终结器线程上执行，必须回 STA 宿主线程。
                    if (asio) AsioInvokeVoid(() => outp.Dispose(), "AsioOut.Dispose");
                    else outp.Dispose();
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

                DisposeFeederQuiet(); // 喂料器只服务 ASIO；非 ASIO 会话这里为 null，空操作
            }

            _output = null;
            if (_native != null)
            {
                try { _native.Ended -= Native_Ended; _native.Stop(); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                try { _native.Dispose(); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                _native = null;
            }
            _useNative = false;
            _dsdSource?.Dispose();
            _dsdSource = null;
            _isDsd = false;
            _isDopWav = false;
            _waveFile?.Dispose();
            _waveFile = null;
            _seamless?.Dispose(); // 释放已预加载的 next reader，避免切歌后文件句柄延迟释放
            _seamless = null;
            _streamSourceFactory = null; // 会话结束：流式工厂作废，下一首不得误走流式分支
            _isPlaying = false;
        }

        private void Cleanup()
        {
            if (_output != null)
            {
                var outp = _output;
                _output.PlaybackStopped -= Output_PlaybackStopped;
                bool asio = _activeMode == OutputMode.Asio;
                try
                {
                    // 同 StopCore：ASIO 的 Dispose 是驱动 COM 释放，必须回 STA 宿主线程
                    if (asio) AsioInvokeVoid(() => outp.Dispose(), "AsioOut.Dispose(cleanup)");
                    else outp.Dispose();
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }

                _output = null;
                DisposeFeederQuiet(); // 喂料器只服务 ASIO；非 ASIO 会话这里为 null，空操作
            }

            if (_native != null)
            {
                try { _native.Ended -= Native_Ended; _native.Stop(); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                try { _native.Dispose(); } catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("HiFiOutputBackend.cs", caught); }
                _native = null;
            }
            _useNative = false;
            _dsdSource?.Dispose();
            _dsdSource = null;
            _isDsd = false;
            _isDopWav = false;
            _dspProvider?.FluidEq?.Dispose();
            _dspProvider = null;
            _asioWiden24 = false;
            _seamless?.Dispose();
            _seamless = null;
            _waveFile?.Dispose();
            _waveFile = null;
            _positionTimer.Stop();
            _isPlaying = false;
        }

        public void Dispose()
        {
            _positionTimer.Dispose();
            Cleanup(); // 先把 AsioOut/驱动在 STA 宿主线程上释放干净
            ShutdownAsioHost(); // 再关停宿主线程（仅此处关停；播放中途 Cleanup 保留线程，避免驱动反复加载）
        }
    }
}
