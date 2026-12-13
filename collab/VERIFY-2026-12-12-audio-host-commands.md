# audio-host 播放控制测试清单（方案 A / A2 验收用）

> 日期：2026-12-12。所有参数名**均从 ECHO 源码核准**（`native/audio-engine/JsonRpcProtocol.cpp`
> 与 `native/audio-host/src/{main,AudioDaemon}.cpp`），不是猜的。
>
> 传输方式：`--defer-device-open --rpc-stdin-fd 0 --rpc-stdout-fd 1`（日志走 fd 2）。
> 协议为 JSON-RPC 2.0，每行一个 JSON。有 `id` 的对象是响应，有 `method` 的对象是推送事件。标准输出还包含不带方法名的缓冲遥测。

---

## 0. 怎么测

在 PowerShell 中运行播放控制验收工具。样本需至少 8 秒，无人值守时可使用生成的低音量测试音。

```powershell
dotnet run --project tools/EchoHostPlayerRegression -c Release -p:Platform=x64 -- <echo-audio-host.exe 路径> <音频文件>
```

手动发命令时，先设置共享模式，再在每次打开曲目前发送 `audio.sessionBegin`。确认返回
`result.accepted=true` 和有效的 `sessionId` 后执行 `audio.openFile`。延迟打开模式下，
`device.configure` 只更新配置，`audio.sessionBegin` 才打开输出设备。

---

## 1. 播放控制（核心，必测）

| # | 命令 | 参数（JSON） | 预期响应 | 备注 |
|---|---|---|---|---|
| 1 | `rpc.ping` | 无 | `{"result":"pong"}` | 验证通道活着 |
| 2 | `device.enumerate` | 无 | `result` 是设备数组，含 `id`/`name`/`modes`/`isDefault` | 应能看到你的 Realtek / NVIDIA / **FiiO KA13** |
| 3 | `audio.openFile` | `{"filePath":"<绝对路径>","startSeconds":0}` | `result` 含 `operationId`/`durationSeconds`/`sampleRate`/`sourceSampleRate`/`codec`/`container`/`status` | **起播**。可选 `sampleRate` 指定输出率 |
| 4 | （等推送） | — | `audio.firstPcm` → `audio.position`（持续） | **能听到声音就对了** |
| 5 | `audio.seek` | `{"positionSeconds":30}` | `{"result":{"operationId":N}}` | 拖动进度 |
| 6 | `audio.pause` | 无 | `{"result":true}` | 暂停 |
| 7 | `audio.resume` | 无 | `{"result":true}` | 恢复 |
| 8 | `audio.play` | 无 | `{"result":true}` | 与 `resume` 等价（内部就是 `pauseCallback(false)`） |
| 9 | `audio.setVolume` | `{"volume":0.5}` | `{"result":{"volume":0.5}}` | 0..1，自动夹紧 |
| 10 | `audio.stop` | 无 | `{"result":{"operationId":N}}` | 停止 |

### 推送事件（不需要你发，宿主主动推）

| 事件 | 含义 | 关键字段 |
|---|---|---|
| `audio.firstPcm` | 首批 PCM 进入播放缓冲 | `operationId` |
| `audio.position` | 播放进度 | `framesPlayed`（相对本次操作的帧数）/ `operationId` / `bufferedFrames` |
| `audio.started` | 已开播 | — |
| `audio.ended` | 自然播完 | — |
| `audio.error` | 出错 | `message` |
| `audio.levelMeter` | 电平表 | 需先 `levelMeter.setInterval` |
| `audio.transitionCommitted` | 无缝/混音切换已提交 | — |
| `ready` | 宿主就绪（无 `method` 字段） | `capabilities` / `sampleRate` / `backend` |

**健康指标**。标准输出缓冲遥测里的 `underrunCallbacks` 应为 **0**。只用带当前 `operationId` 的进度事件更新曲内位置。

---

## 2. 无缝 / 队列（进阶）

| # | 命令 | 参数 | 说明 |
|---|---|---|---|
| 11 | `audio.prefetch` | `{"filePath":"<下一首>","sampleRate":0}` | 预解码下一首（`sampleRate` 传 0 = 用当前输出率） |
| 12 | `audio.gaplessPrepare` | `{"filePath":"<下一首>","sampleRate":0}` | 准备无缝续接 |
| 13 | `queue.set` | `{"items":[...],"currentItemId":"...","repeatMode":"...","revision":1}` | 整队列下发；`revision` 用于避免旧版本覆盖 |
| 14 | `queue.clear` | 无 | 清空队列 |
| 15 | `automix.prepare` / `automix.cancel` / `automix.state` | 见源码 | 自动混音（交叉淡化类） |

> ⚠ 11/12/13 的参数结构较复杂，A2 接入前**先只测 1–10**。

---

## 3. 设备与输出模式

| # | 命令 | 参数 | 说明 |
|---|---|---|---|
| 16 | `device.configure` | `{"outputMode":"shared"}` | 可选值 `shared` / `exclusive` / `asio` / `system` |
| 17 | `levelMeter.setInterval` | `{"intervalMs":100}` | 电平表推送间隔（默认 100） |
| 18 | `rpc.shutdown` | 无 | 关闭宿主 |

> ⚠ **切 `exclusive` / `asio` 会真的切你的输出设备**。
> 本机装着 FiiO ASIO 驱动，`asio` 模式会真切过去；测完记得切回 `shared`。

---

## 4. DSP（先别测，等 A3）

`eq.*` / `dspRack.*` / `dsp.*` / `compressor.*` / `crossfeed.*` / `stereoField.*` /
`channelBalance.*` / `channelMatrix.*` / `replayGain.*` / `roomCorrection.*` / `playbackRate.*`

这些是 A3 的活——现有 C# DSP 链要先改成发 RPC，**现在单独调它们没有意义**（会和旧链路打架）。

---

## 5. 验收判据（请按这个回我）

**必须全过**：
- [ ] 第 3 步 `openFile` 后**真的听到声音**
- [ ] 第 5 步 seek 后**位置跳到指定时间**、声音从那里继续
- [ ] 第 6/7 步 暂停真的停、恢复真的接着播
- [ ] 第 9 步 音量变化听得出
- [ ] 第 10 步 停止后不再出声
- [ ] 观察缓冲遥测的 `underrunCallbacks` **保持 0**

**最好也测**（告诉我结果即可）：
- [ ] 连续切 3–5 首，有没有爆音/卡顿
- [ ] 拖动进度条连续快速拖 5 次，会不会卡死
- [ ] 用 FLAC / MP3 / M4A 各试一首（不同编码走不同解码路径）

---

## 6. 已知限制

- **DSD（DSF/DFF）未纳入本清单**：ECHO 有 `DopRingSource` / `NativeDsdRingSource`，
  但我们的 DSD 路径已调通，接管稳定前不动。
- 发布体积问题见 `collab/PLAN-2026-12-12-echo-host-takeover.md`（已定：**自编 FFmpeg**）。

## 2026-12-13 独立共享模式验收

- 在 `dist/echo-host-validation-20261213/Release` 重编宿主。用 PE 依赖表核对宿主链接 `avcodec-62.dll`、`avformat-62.dll`、`avutil-60.dll`、`swresample-6.dll`。宿主与这四个 DLL 合计 5,457,920 字节。校验值留在 `work/echo-a2-runtime-20261213.sha256`。
- 原封装用 Gyan 宿主复现了命令成功、进度为零、提前报结束。补齐 `audio.sessionBegin` 后设备开始输出。随后按 ECHO 客户端的约定用带 `operationId` 的帧计数和曲内起点换算进度，修复拖动后从零计时与初始结束事件误计。
- 三种 14 秒低音量测试音均通过同一工具。首个正进度通知从开始打开曲目计时，包含设备会话，和播放器点击到首声是不同的测量口径。

| 格式 | 首个正进度通知 | 定位、暂停恢复、停止、自然结束 | 欠载 |
| --- | ---: | --- | ---: |
| FLAC | 91 ms | 通过 | 0 |
| MP3 | 93 ms | 通过 | 0 |
| M4A | 75 ms | 通过 | 0 |

- FLAC 额外做了默认 WASAPI 端点回采。523 Hz 测试音幅值从空闲约 0.00000076 升至播放约 0.039，确认信号进入设备混音。音量命令已校验回显，实际音量曲线还待单独测量。
- 损坏的 FLAC 使验收程序按预期以退出码 1 结束。现行播放器和日常快捷方式仍使用既有构建。本次没有作主播放器首声对照。
- 旧回归复测中，播放状态线协议与无缝通知工具已修复并通过。Core 库已恢复构建。本机未跟踪的 `CoreBoundaryRegression` 仍引用已变化的旧会话类型，保留其编译失败记录。

## 2026-12-13 主播放器共享模式候选

- `dist/echo-shared-candidate-20261213/Start-ECHO-Shared.cmd` 仅给这次启动设置 `CELESTE_ECHO_SHARED=1`。直接运行同目录的 `CelesteMusicPlayer.exe` 默认使用现有播放链。试用前从托盘完全退出已打开的播放器，否则候选会遇到单实例限制。回退时退出候选，再打开日常快捷方式。
- 实验范围为本地 FLAC、MP3、M4A、WASAPI 共享且输出端点一致。使用有效 DSP、变速、AB 循环、交叉淡化、CUE 分轨、网络源、WASAPI 独占或 ASIO 时继续使用现有播放链。平坦 EQ 仍可使用 ECHO。ECHO 曲目自然结束后释放子进程，下一首重新打开设备，无缝衔接留待后续阶段。
- 只有收到 WASAPI 输出正进度才承认起播。开播失败自动走原播放链。播放时遇到宿主退出，按最后一次确认的曲内位置准备原播放链，再启动输出。暂停中断开会保持安静，用户恢复后才接回原播放链。
- 主程序程序集的 `PlaybackSession` 自动化探测通过三格式起播、连续定位、暂停恢复、切歌、自然结束只上报一次、停止释放、宿主退出后从原位置继续、暂停中退出、CUE、有效 EQ 和默认关闭。另用默认 WASAPI 端点回采确认播放期间出现 523 Hz 测试音。这里验证的是实际播放会话和设备混音。完整界面逐项验收、长时间连播、真实曲库下点击到首声对照留待下一轮。
- 候选使用本地重编的 ECHO 宿主及四个匹配的 libav DLL，已逐项核对 SHA-256。日常包 `dist/bugfix-20261104-borderless` 的主程序集 SHA-256 与接入前一致。候选也采用已提交版的网页波形脚本。
- 用户于 2026-12-13 反馈共享模式候选试用正常，并确认进入下一阶段。

## 2026-12-13 A3 第一批 · ReplayGain

- `dist/echo-replaygain-candidate-20261213/Start-ECHO-Shared.cmd` 启用本次候选。直接运行同目录的 `CelesteMusicPlayer.exe` 或打开原日常入口，均默认使用现有播放链。
- C# 把当前曲目的 ReplayGain 标签随起播请求下发。设备输出前设置曲目或专辑增益、前级和防削波，播放中改设置由宿主确认后更新链路状态。无标签曲目取 0 dB 标签增益。手动关闭 ReplayGain 时恢复旁路。后续曲目的预读可独立完成，宿主仍以在播曲目的标签处理实时设置。
- FLAC 合成音在同一 WASAPI 共享端点回采。对照中性输出，曲目 −12.04 dB 约为四分之一幅值，专辑 −6.02 dB 约为二分之一。无标签曲目恢复中性输出。对标记峰值为 1、增益为 +6.02 dB 的样本，防削波将增益限制在 0 dB，关闭后幅值约加倍。强制中止 ECHO 后，原播放链继续采用相同曲目增益。
- 条件仍限本地 FLAC、MP3、M4A 及匹配的 WASAPI 共享端点。其它有效 DSP、变速、交叉淡化、AB 循环、CUE、网络源、独占和 ASIO 均由原播放链接手。设备回采使用 FLAC 标签样本，标签格式覆盖沿用已有读取器。下一批再迁移 EQ 和输入／输出安全处理。

## 2026-12-13 A3 第二批 · EQ、输入余量和输出限幅

- 候选入口为 `dist/echo-eq-candidate-20261213/Start-ECHO-Shared.cmd`。先从托盘退出已有播放器，再使用候选入口。候选的普通 EXE 默认关闭实验路径，日常入口仍可用于回退。
- EQ 完整发送 31 个槽，包含频率、增益、Q、滤波器类型和段开关，剩余槽显式关闭。复用原播放链的自动负预增益计算，导入曲线自带的预增益沿用既有钳位范围。EQ、输入余量和限幅都在开播输出前设置，播放中可实时修改。
- 4921.25 Hz 合成音经默认 WASAPI 端点回采。−6.02 dB 峰值滤波和输入余量均约为原幅值二分之一，EQ 自动余量补偿 +6.02 dB 峰值后约回到原幅值。多段切单段、EQ 关闭及余量归零均恢复基线。叠加曲目 −12.04 dB 后约为原幅值八分之一，链路同时标记 EQ 与 ReplayGain。
- 模拟 ECHO 退出后，原播放链保留 EQ 并继续播放。过载合成音开启限幅后，回采幅值由约 0.1174 降至 0.03043，关闭后约为 0.1175。此项仅衰减了测试子进程的 WASAPI 会话音量，测试结束销毁子进程。
- 33 项 EQ 回归和 56 项标签测试通过。三格式普通播放、连续定位、暂停恢复、自然结束、停止释放和宿主退出回退按主播放器会话复测。宿主回归加入 EQ、输入余量和限幅的启用／关闭回显检查。
- FIR、声道工具、压缩器、变速、交叉淡化、AB 循环、CUE、网络源、独占和 ASIO 继续走原播放链。实际输出回采覆盖合成 FLAC，完整用户曲库的不同曲线与长期听音留待试用。下一批接入 FIR 或其它 DSP，随后处理无缝续接。

## 2026-12-13 A3 第三批 · 声道工具、Crossfeed 与 DSP 机架

- 候选入口为 `dist/echo-rack-candidate-20261213/Start-ECHO-Shared.cmd`（仅本次进程开启 `CELESTE_ECHO_SHARED=1`）。试用前请先从系统托盘完全退出已运行的播放器；直接运行普通 EXE 或双击仓库根目录日常快捷方式 `打开当前播放器.lnk` 仍默认走原播放链，可随时一键回退。
- 本批将 **声道工具**（左右平衡、左右增益、左右延迟、声道互换、单声道合成、左右反相）、**耳机 Crossfeed**（强度与低通截止频率）、**DSP 机架 8 模块编排顺序**、**动态压缩器**、**立体声场** 与 **声道矩阵** 全部映射到 ECHO 原生宿主 RPC（`channelBalance.setState`、`crossfeed.setState`、`dspRack.setState`、`compressor.setState`、`stereoField.setState`、`channelMatrix.setState`）。
- 所有模块均在设备出声前完成初始化下发，播放中途调节可实时更新并同步 `AudioSignalPath` 链路快照；开启「DSP 总旁路」时自动安全退回原播放链以保持严格 A/B 直通口径；若 ECHO 子进程中途退出，原播放链已同步持有相同声道与机架参数，可从当前秒数继续接力。
- 宿主播放回归（`EchoHostPlayerRegression`，含新增声道平衡、Crossfeed、机架重排、压缩器、立体声场与矩阵启用／关闭回显校验，全程 0 欠载）、EQ 回归与 56 项标签测试全部通过。
- **FIR 房间校正暂缓至下一批专项处理**：源码核查发现 ECHO 原生 `ConvolutionProcessor.cpp` 在 Windows 下用 ANSI `stat()` 检查路径（含中文路径会报 `missing_file`）且未按输出采样率重采样不同采样率的 IR 文件，下一批将复用 Celeste 现成的重采样缓存落 ASCII 临时 WAV 后再接管 FIR，随后推进变速与无缝续接（`audio.prefetch` / `audio.gaplessPrepare`）。

## 2026-12-13 A3 第四批 · FIR 房间校正（卷积）

- 候选入口为 `dist/echo-fir-candidate-20261213/Start-ECHO-Shared.cmd`（仅本次进程开启 `CELESTE_ECHO_SHARED=1`）。试用前先从系统托盘完全退出已运行的播放器；普通 EXE 与仓库根目录日常快捷方式 `打开当前播放器.lnk` 仍默认走原播放链。
- 复用 Celeste 现成的 `RoomCorrectionIrCache` 完成任意中文路径读取与按输出采样率重采样，落盘为纯 ASCII 缓存路径的 32-bit float WAV 后通过 `roomCorrection.loadIr`、`roomCorrection.setTrim`、`roomCorrection.setEnabled` / `roomCorrection.clear` 实时下发；同步暴露 `ConvolutionIrTaps`、`ConvolutionLatencyFrames`、`ConvolutionClippingRisk` 读数及 `AudioSignalPath` 链路快照。
- **回归揪出并修复宿主侧立体声 IR 崩溃缺陷**：首次回归发现原版 ECHO `ConvolutionProcessor.cpp` 的 `decodeAudioFile` 将交错格式（`AV_SAMPLE_FMT_FLT` / `S16` / `S32`）按平面格式访问 `extended_data[1]`，加载立体声 WAV IR 会空指针崩溃。已按 `av_sample_fmt_is_planar()` 修复交错与平面双路径解码，并用自编 FFmpeg（`C:\celeste-ffmpeg`）零错误重编 `echo-audio-host.exe` 随本候选包分发。
- 宿主播放回归（含中文路径 + 44.1kHz→48kHz 立体声 IR 重采样加载/关闭校验，首帧正进度 56 ms、全程 0 欠载）、EQ 回归与 56 项标签测试全部通过。至此 **DSP 机架 8 大模块 + 输入余量 + 输出限幅已全部由 ECHO 原生宿主接管**；下一批推进 **实时变速** 与 **无缝切歌续接（`audio.prefetch` / `audio.gaplessPrepare`）**。

## 2026-12-13 A3 第五批 · 无缝切歌续接（Gapless）

- 候选入口为 `dist/echo-gapless-candidate-20261213/Start-ECHO-Shared.cmd`（仅本次进程开启 `CELESTE_ECHO_SHARED=1`）。试用前先从系统托盘完全退出已运行的播放器；普通 EXE 与仓库根目录日常快捷方式 `打开当前播放器.lnk` 仍默认走原播放链。
- `EchoHostPlayer` 新增 `PrepareGaplessAsync`（调用 `audio.gaplessPrepare`）与 `GaplessTrackChanged` 事件（识别宿主在无缝过界时推送的 `audio.ended` + `gaplessAdvance:true`，原子推进 `operationId`、时长与归零进度，不误报曲目自然结束）。
- `PlaybackSession.PreloadNextAsync` 解除对 ECHO 会话的跳过限制：在满足非变速、非 AB 循环、非 CUE 分轨条件下，直接预读下一首的 ReplayGain 标签并调用 `PrepareNextEchoSeamlessAsync`，不再做整轨 WAV 转码；无缝换轨瞬间立即下发下一首的 ReplayGain 并触发 `SeamlessTrackChanged` 刷新界面与预载下下首。
- 实时变速经源码核对确认 ECHO 的 `PlaybackRateProcessor` 为线性变调重采样、无 WSOLA 保调能力，故保持变速≠1.0 走 Celeste 既有 WSOLA 链，以保住保调听感。
- 宿主回归新增两轨无缝续接专项验证（第一轨尾段推进后挂载第二轨，验证不断设备、不误触发结束、收到无缝换轨事件、第二轨进度推进并自然结束、全程 0 欠载），连同 EQ 回归与 56 项标签测试全部通过。下一阶段进入 **A4：指定输出设备选择、WASAPI 独占与 ASIO 接管**。

## 2026-12-13 A4 + A5 · 指定声卡、共享/独占/ASIO 三模式、全格式放开与设置总开关

- 候选入口为 `dist/echo-a4-candidate-20261213/Start-ECHO-Native.cmd`（仅本次进程开启 `CELESTE_ECHO_NATIVE=1`）。试用前先从系统托盘完全退出已运行的播放器；普通 EXE 与仓库根目录日常快捷方式 `打开当前播放器.lnk` 仍默认走原播放链。
- `EchoHostPlayer.ConfigureDeviceAsync` 升级支持传 `deviceId`、`deviceName` 与 `sampleRate`；`AudioPlaybackEngine.Echo` 全面放开 **WASAPI 共享 / WASAPI 独占 / ASIO** 三模式及用户指定声卡，并在独占/ASIO 未启用「HiFi 软件音量」时保持 100% 音量以维持 bit-perfect 口径。任何设备协商或起播失败仍立即自动回退至原播放链。
- 格式白名单扩展至自编 libav 覆盖的全部常见无损与有损格式（FLAC / MP3 / M4A / WAV / AIFF / OGG / OPUS / APE / WV / TTA / TAK / AAC / AC3 / EAC3 / CAF / AU / MKA / MP2 / MPC / AMR），DSF/DFF 继续走既有调通的独立 DSD 路径不动。
- `AppSettingsState` 新增 `EchoNativePlayback` 总开关（默认 `false`，已同步 `AppSettingsStore.Clone()` 并在回归中校验），供后续 P3 Rust 界面与设置页直接绑定。
- 宿主全套回归（含指定声卡配置、设置克隆、全部机架 DSP、FIR 重采样、两轨无缝续接，0 欠载）、EQ 回归与 56 项标签测试全部通过。至此 **方案 A（ECHO 独立原生音频宿主接管 A1–A5）代码侧已全部就绪**；真机长测独占/ASIO 与真实曲库后即可按路线推进 **P2 统一元数据缓存 / P3 Rust（Slint）新界面原型与命名管道桥接**。
