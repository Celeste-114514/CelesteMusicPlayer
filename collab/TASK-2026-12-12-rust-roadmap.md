# 路线：流式起播 → 统一元数据 → Rust 界面（2026-12-12）

用户决定：网页界面不再维护；新界面用 Rust，经桥接调用现有 C# 后台；设计语言参照 Symfonium 平板版（Material 3、高度自定义）。

## P1 流式解码起播

目标：普通格式（FLAC/MP3/M4A/APE/WV/TTA 等经 FFmpeg 的路径）不再等整首转成 WAV 才出声。
- 基于 `tools/StreamingPlaybackProbe` 的 FFmpeg 管道 + 有界 PCM 缓冲，接入真实播放会话与 DSP。
- 必须保持：拖动进度（重开管道 `-ss`）、暂停/恢复、无缝切歌与下一首预载、音量/ReplayGain、独占/共享模式、ASIO。
- DSD 原生/DoP 路径不动。失败时回退到旧的整轨 WAV 路径（可开关）。
- 验收：Release 构建 + 现有测试通过；新增流式源的自测（定位、结束、取消、连切）；实机日志里起播耗时对比。

## P2 统一元数据缓存

目标：一首歌一次打开文件读全标签/音频参数/ReplayGain，结果进 SQLite；起播与列表都先查缓存。
- 起播前的 ReplayGain、格式探测改为优先读索引（文件大小+修改时间失效）。
- 音质读数（编码、位深、采样率、码率）进索引。
- 接口要与界面无关，供桥接/Rust 界面直接使用。

## P3 Flutter（Windows 原生）新界面 + C# 命名管道桥接（2026-12-13 定案）

> 2026-12-13 用户拍板：原候选 Rust/Slint 改为 **Flutter（Windows 桌面原生）**，优先还原 **Symfonium 平板版（Material 3 + 动态取色 + 高度可自定义布局）**，并借鉴 `BiliPai` 采用「骨架统一、材质可换」架构，预留纯色 Material 3 / 磨砂 / 液态玻璃（Liquid Glass）材质层与可读性对比度兜底。旧网页「漫游」版式不沿用，重新设计。

- C#：把 `WebShellWindow.OnMessage` 的命令分发抽成与传输无关的路由；新增本机命名管道传输（换行分隔 JSON，复用 `celeste.command`/`celeste.reply`/推送消息），支持无窗口后台服务模式启动。
- Flutter：`ui-flutter/` 下 Windows 桌面工程，按 Symfonium 平板风格重新设计主页（可编排区块）、曲库、专辑/艺术家、横屏播放详情页与悬浮播放条，连真实曲库、P2 元数据索引与 ECHO 原生播放控制，显示真实封面与动态取色。
- 对比现有 WebView2：冷启动、整机内存、滚动帧率、中文输入法与动态材质表现。结论写回本文件。

## 记录

### 2026-12-12 P1-1：流式源类已落地（提交 `2a9b007`）

**关键发现**：P1 的技术关口原本被判定为"源被 NAudio 具体类锁死"——
`SeamlessWaveProvider` 19 处 + `HiFiOutputBackend` 31 处 + `AsioFeederProvider` 1 处
直接依赖 `WaveFileReader`（Position/Length/CurrentTime/Read/Dispose）。
实测推翻了这个判断：反射验证 `WaveFileReader` **非 sealed**，且
`Read/Position/Length/WaveFormat/Dispose` **全部 virtual**；用合成 WAV 头喂基类构造器
可被正确解析（Length/TotalTime/WaveFormat 都对）。

⇒ 流式源做成子类即可，**上层 50 处调用点一行都不用改**。P1 从"抽接口改 50 处"
降级为"加一个类"，风险大幅下降。

新增 `CelesteMusicPlayer/StreamingWaveReader.cs`：
- FFmpeg 管道 + 有界缓冲，直接供 PCM，不等整首转 WAV。
- Read 只有源真到头才返回 0；数据没到时补静音并计欠载
  （否则会被上层当成"当前曲读尽"而误切歌）。
- Length 到源尽后才收敛为真实值，之前取探测值且不小于已读位置
  （防 `Position >= Length - 8` 的"已读尽"判定提前触发）。
- seek = 杀旧 FFmpeg + 带 `-ss` 重开（管道不能随机定位，属固有成本）。
- ⚠ 坑：基类构造器内部就会写 Position、读 Length/WaveFormat/HasData，
  那时字段未初始化 → 这些重写在 `_sync == null` 时必须回退 base，否则 NRE。

自测 `tools/StreamingSourceRegression` 全绿：完整解码与参考解码器 SHA256 逐字节一致、
起点定位、短音频结束、运行中 seek、连续切换、释放后 FFmpeg 已退出。

**本提交只新增文件，未接入起播路径，现有行为不变。**

### 2026-12-12 P1-2：已接入引擎（开关默认关）

提交 `a3334d1`（ECHO 加固）、`50df0a9`（输出后端接流式源）、`93550d9`（引擎入口+设置项）。

**借鉴 ECHO 的两点**（`native/audio-host/src`）：
- 起播预缓冲改为「攒够即播 + 超时放行」（`PcmRingAudioSource::shouldHoldForStartupPrebuffer`）。
  旧写法硬超时抛异常，慢盘/高规格源会起播失败；现在超时也放行，缺口走欠载补静音。
- 生产端加 generation 闸（`CachePcmProducer` 的 operationId+generation）。
  seek/切歌重开后，旧管道的迟到失败不再算到新会话头上。

**接入方式**：
- `HiFiOutputBackend.PlayStreamSource(source, reopen, ...)`：流式源入口，
  与整轨共用同一段建链逻辑（不复制第二份）。`PlayWavAsync` 增加可选 `preopenedSource`。
- 流式源背后没有缓存 WAV，用哨兵值作会话身份；Resume 见到它改走"按暂停点重开管道"。
- ⚠ **顺序坑**：`PlayWavAsync` 第一行就是 `StopCore()`，而 StopCore 会清流式工厂
  → 工厂必须在起播成功**之后**回填；`Pause()` 走的也是 StopCore，工厂需跨它保存。
- Seek 无需另开分支：流式源 `Position` setter 本身就是重开管道。
- 设置项 `StreamingPlayback`（默认 false），Clone 已同步。

**安全边界**：只覆盖共享模式；独占（采样率协商 + bit-perfect 判定）与 ASIO 未放开。
任何失败（开关未开/非共享/DSD/探测不到时长/开管道失败/输出失败/意外异常）
一律回退整轨 WAV 路径。解码参数与整轨共享模式同口径。

**验证状态**：主工程构建 0 错误；流式源自测全绿。
⚠ **尚未实机验证**（能否出声、拖动、暂停恢复、连切）—— 需用户在真机开开关确认。

### 2026-12-13 P2：统一音频元数据缓存已落地

- `LibraryDb` 新增 `audio_metadata_index` 表（以 `mtime_utc + size` 校验失效），统一持久化编码、位深、采样率、声道、码率、时长以及 ReplayGain（Track / Album / Peak）。
- 新增与界面完全解耦的 `UnifiedMetadataCache`（同时编入 `CelesteMusicPlayer.Core` 供未来任意前端桥接直接复用）：单次 `TagLib.File.Create` 同时提取音质规格与 ReplayGain，双层缓存（内存 + SQLite），并支持 `GetCachedBatch` 批量查询与 `UpdateAudioSpecs` 补写二义容器探测结果。
- `ReplayGainReader.ReadForAudio` 与 `AudioInfoFormatter.ProbePartsUncached` 均已切到优先命中 `UnifiedMetadataCache`，起播前与重启后不再重复开盘读标签或重复起 `ffmpeg` 探测。
- `TagEditTests` 新增 `UnifiedMetadataCacheTests`（覆盖单次读盘命中、内存命中、清内存模拟重启命中 SQLite、批量查询与改文件自动失效），57 项测试全部通过，主工程 Release 构建 0 错误。

### 2026-12-13 P3-3.1：C# 后台本机命名管道桥接已落地

- 新增 `CelesteMusicPlayer/CelestePipeBridgeServer.cs`：使用 `NamedPipeServerStream`（`PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly`，独立 `Channel<string>` 异步写队列防并发读写死锁），沿用 `celeste.command` / `celeste.reply` / `celeste.state` NDJSON 协议。
- 接入 `App.xaml.cs` 与 `MainWindow.WindowCoordination.cs`：`--pipe-bridge`（可选 `--pipe-name=<名>`）启动纯无窗口 C# 后台服务，不创建 WebView2，不干扰日常播放器单实例。
- 支持命令：`ping`、`ready`、`library`（含 P2 统一元数据索引音质字段）、`coverPath`（解析本地缩略图文件路径供 Flutter 直接 `Image.file` 渲染）、播放控制（`playTrack`/`playAll`/`togglePlay`/`play`/`next`/`previous`/`seek`/`setVolume`/`favorite`/`setPlaybackOrder`/`transport`）、`nowPlaying`/`home`/`browse`/`queue`/`audioSettings`/`audioChain`/`audioReadout`/`dsp`/`folders`/`more`/`diagnostics`/`shutdown`。
- 端到端实机冒烟验证通过：`celeste.hello` 握手、`ping`→`pong`、`ready` 返回真实曲库（3,795 首 / 573 张专辑）、收到 `celeste.state` 推送、`audioReadout` 正常、`shutdown` 退出码 0；主工程 Release 构建 0 错误。

### 2026-12-13 P3-3.2：Flutter Windows 原生原型已落地

- 本机已安装 Flutter 3.50.3 稳定版 SDK（`C:\flutter`，Dart 3.14.3，VS 2026 C++ 桌面工具链全绿）。
- 新建 `ui-flutter/` Windows 桌面工程：
  - `lib/bridge/pipe_client.dart`：纯 `dart:ffi`（`kernel32.dll`）+ 独立 `Isolate` 原生连接 `\\.\pipe\CelesteMusicPlayer.Bridge.v1`，自动拉起同目录无窗口 C# 后台（默认开启 `CELESTE_ECHO_NATIVE=1`），关窗自动优雅退出后台。
  - `lib/theme/symfonium_theme.dart` & `lib/main.dart`：严格对齐用户提供的 Symfonium 真机参考图——64px 极简左侧图标轨、顶部居中徽标与三枚 M3 Tonal 混播按钮（曲目/专辑/年代混播真实可播）、无外框高密度自适应真实封面墙（悬停浮现 PC 播放键，点入专辑页可点播单曲与整专）、标志性「封面动态取色进度填充」底栏（支持点击任意位置拖动进度 + 上下曲/暂停/音量滑块），以及曲库、全局搜索、音频链路与主页区块自定义开关。
- `flutter test` 全绿，`flutter build windows --release` 零错误编出 `celeste_ui.exe`；已打包独立体验入口 `dist/flutter-prototype-20261213/Start-Celeste-Flutter.cmd`（日常版 `dist/bugfix-20261104-borderless` 不动）。
