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

## P3 Rust 界面原型 + 桥接

- C#：把 `WebShellWindow.OnMessage` 的命令分发抽成与传输无关的路由；新增命名管道传输（换行分隔 JSON，复用 `celeste.command`/`celeste.reply`/推送消息）。
- Rust：`ui-rust/` 下 Slint 原型，按 Symfonium 平板风格做主页 + 常驻播放条，连真实曲库与播放控制，显示真实封面。
- 对比现有 WebView2：冷启动、内存、滚动、中文显示与输入。结论写回本文件。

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

### P1-2 接入设计（待做）

约束：起播路径 `HiFiOutputBackend.PlayWavAsync` 目前以 `wavPath` 为入口
（`OpenWaveSource(wavPath)` → `new SeamlessWaveProvider(_waveFile, wavPath)`）。
流式源没有 WAV 路径，而 `Resume()` 依赖 `_activeWavPath` 重建输出，
因此接入需要：

1. 新增"源工厂"概念：`Func<TimeSpan, Task<WaveFileReader>>`，
   起播与 Resume 共用；Resume 时按暂停点重开管道。
2. 把 `PlayWavAsync` 里"打开源之后"的 200+ 行（BuildSrcChain / DSP 链 /
   输出初始化）抽成不依赖 wavPath 的公共段，流式与整轨共用，避免复制两份。
3. 开关控制（默认关），失败一律回退整轨 WAV 路径。
4. 下一首无缝预载先继续走 WAV 路径（与流式当前曲混用即可，
   `SeamlessWaveProvider.PrepareNext` 只要求同格式）。
5. DSD 原生 / DoP 路径不动。
6. ⚠ 实机验证（能出声、拖动、暂停恢复、连切）需要用户在真机确认，
   沙箱内无法验证音频输出。
