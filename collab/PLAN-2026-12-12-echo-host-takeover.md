# 方案 A：ECHO audio-host 接管主输出路径 — 调研结论与实施设计

> 日期：2026-12-12。授权前提：用户与 ECHO 作者有私连，可获授权；本项目 `native/dsp-core/`
> 早已按 AGPL-3.0 发布并记录在案（见 `native/dsp-core/README-LICENSE.md`）。

## 0. 一句话结论

ECHO 宿主可以从 C# 启动，通过标准输入输出交换 JSON-RPC。实测使用 fd 0/1，日志走 fd 2，见第 4 节。2026-12-13 已通过独立共享模式验收，主播放器接入仍待完成。详细结果见 [播放控制验证](VERIFY-2026-12-12-audio-host-commands.md)。

---

## 1. 已验证的事实（有实测依据）

### 1.1 工具链已就绪
| 组件 | 版本 | 状态 |
|---|---|---|
| Gyan.FFmpeg.Shared | 9.1（libavcodec 63 / avformat 63 / avutil 61 / swresample 7） | 已装 |
| Kitware.CMake | 4.4.4 | 已装 |
| MSVC | 19.51.36260（VS 2026 Community，vcvars64 在） | 原有 |

- 现有 `CelesteMusicPlayer/Assets/ffmpeg/ffmpeg.exe` 是**静态编译单文件**
  （`--enable-static --disable-shared`，FFmpeg 8.0.git），**没有 include/lib，不能当开发库**。
- 开发库路径：
  `%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg.Shared_Microsoft.Winget.Source_8wekyb3d8bbwe\ffmpeg-9.1-full_build-shared`
- ECHO 判定三件套（`include/libavcodec/avcodec.h` + `lib/avcodec.lib` + `bin/`）与
  4 个链接库、6 个头文件**全部齐备**。

### 1.2 编译与启动实测通过
- CMake + MSVC 编出 `echo-audio-host.exe`（1.76MB），**libav 63 与 ECHO 代码零编译错误**
  （CUDA 关闭走 CPU 兜底）。
- 启动成功：识别真实声卡（Default Output / 48000Hz / 2ch），进入 JSON-RPC 守护模式，
  能力位 `wasapiExclusive:true, asio:true, nativeDspV1:true, nativeCudaDspV1:false`。
- 构建目录在 `%TEMP%\echo-host-build`，**未污染仓库**。

### 1.3 现状核正：底层并不落后
- `native/dsp-core/audio-engine/` 29 个文件中 **26 个与 ECHO 逐字节相同**
  （2026-10-15 已做过 SHA-256 全目录复核）。差异仅 3 个：
  - `ConvolutionProcessor.cpp/.h`：本地裁剪版
  - `TruePeakLimiterProcessor.cpp`：本地补丁（float32 精度地板修复，防增益卡在 0.9999 破坏 bit-perfect）
- `native/echo-core/` 已有 ECHO 的 `PcmRingAudioSource` / `wasapi_exclusive` / `PlaybackSession`。
- `native/celeste-core/` 是自研原生内核（解决 .NET GC STW 冻住渲染线程）。
- ⇒ 缺的只是"把 audio-host 接全"，**不是推倒重来**。

---

## 2. audio-host 的接口契约（已从源码确认）

### 2.1 启动方式（关键！）
来源：`src/main/audio/DaemonHostProcess.ts:49-54`
```
--no-stdin --defer-device-open --rpc-stdin-fd 3 --rpc-stdout-fd 4
```
- **RPC 走 fd 3（宿主→daemon）与 fd 4（daemon→宿主）**，不是标准 stdin/stdout。
- 标准 stdout 只用于日志与 `ready` 事件。
- `--defer-device-open`：设备延迟到首次播放再开。
- ⚠ **实测确认**：只用标准 stdin 喂 `audio.openFile` 得不到任何响应——
  宿主根本收不到命令（它只监听 fd 3）。

### 2.2 没有 C ABI 导出
`native/audio-host/src/*.cpp` 中 `extern "C"` 检索为空 ⇒ **只能进程外调用**，不能进程内 P/Invoke。

### 2.3 命令集（来源：`native/audio-engine/JsonRpcProtocol.cpp`）
播放控制：
`audio.openFile` / `audio.openSource` / `audio.play` / `audio.pause` / `audio.resume` /
`audio.stop` / `audio.seek` / `audio.setVolume` / `audio.prefetch` / `audio.gaplessPrepare`

队列与混音：
`queue.set` / `queue.clear` / `automix.prepare` / `automix.cancel` / `automix.state`

DSP（全部原生，替代我们现有 C# 链）：
`eq.*`（setBandFrequency/Gain/Q/FilterType/Enabled/Preamp/Preset/State/syncState/reset/getState）、
`dspRack.getState/setState`、`dsp.getState/setHeadroom/setSafetyLimiter`、
`compressor.*`、`crossfeed.*`、`stereoField.*`、`channelBalance.*`、`channelMatrix.*`、
`replayGain.getConfig/setConfig`、`roomCorrection.clear/getState/loadIr/setEnabled/setTrim`、
`playbackRate.setMode/setRate`、`levelMeter.setInterval`

预设/配置：`preset.list/save/delete`、`profile.list/save/delete/apply/bind/applyBound/getBinding`

设备：`device.enumerate` / `device.configure`
控制：`rpc.ping` / `rpc.shutdown`

### 2.4 推送事件（daemon→宿主，来源：`AudioDaemon.cpp`）
`audio.position`（含 `pos` / `bufferedFrames` / `underrunCallbacks` / `underrunFrames`）、
`audio.started` / `audio.ended` / `audio.error` / `audio.firstPcm` /
`audio.levelMeter` / `audio.transitionCommitted`

### 2.5 解码归属
`AudioDaemon` 以 `DecodePath::StreamingLibav` 构造（`main.cpp:3797`），
**自带 libav 流式解码**（`AudioDaemon.cpp` 多处 `echo::LibavDecoder`）。
⇒ 接管后不再需要 FFmpeg 管道转码，也不需要我们刚做的 `StreamingWaveReader`。

---

## 3. 实施设计

### 3.1 阶段划分（每阶段可独立回退）

**A1 — 传输层（地基，必须先做）**
新建 `CelesteMusicPlayer/EchoHostTransport.cs`：
- 用 `CreateProcessW` + `STARTUPINFOEXW` + `PROC_THREAD_ATTRIBUTE_HANDLE_LIST`
  手工创建两条可继承匿名管道，映射到子进程 fd 3 / fd 4。
- .NET `Process` 类**不支持**自定义 fd，必须 P/Invoke：
  `CreatePipe` / `SetHandleInformation` / `InitializeProcThreadAttributeList` /
  `UpdateProcThreadAttribute` / `CreateProcessW`。
- 两个后台任务分别读 fd4（事件/响应）、写 fd3（命令）；按 `id` 匹配响应，按 `method` 分发事件。
- 验收：能起宿主、能 `rpc.ping` 拿到响应、能收到 `ready` 事件。

**A2 — 播放控制映射**
新建 `EchoHostPlayer`，把现有语义映射到 RPC：
`PlayFileWithFfmpegAsync` → `audio.openFile`；`Seek` → `audio.seek`；
`Pause/Resume` → `audio.pause/resume`；`Stop` → `audio.stop`；
`PrepareNextSeamless` → `audio.prefetch` + `audio.gaplessPrepare`。
- 验收：真机能出声、拖动、暂停恢复、连切。

**A3 — DSP 迁移**
现有 C# DSP 链（`ManagedDspSourceProvider` / `DspParameterModel` / 各 `Dsp*Parameters`）
改为发 RPC 给原生；保留 UI 侧状态模型不变。
- 验收：EQ / 限幅 / ReplayGain / 房间校正 / 变速 在真机生效，链路徽标诚实。

**A4 — 设备与输出模式**
`device.enumerate` / `device.configure` 接管设备选择；独占 / ASIO 走原生。
- 验收：三种输出模式都能播。

**A5 — 退场与开关**
`HiFiOutputBackend` / `AudioPlaybackEngine` / `AsioFeederProvider` 保留，
用设置项切换"新原生宿主 / 旧 C# 路径"，**默认仍走旧路径**，直到真机长测通过。

### 3.2 已知风险

| 风险 | 说明 | 缓解 |
|---|---|---|
| **fd 3/4 传输** | .NET 无原生支持，需手写 P/Invoke | A1 单独成阶段，先打通再谈其余 |
| **发布包体积** | Gyan full build 的 `avcodec-63.dll` ≈101MB、`avfilter-12.dll` ≈103MB | 改用精简版或只带必要 DLL；或自编 FFmpeg |
| **DLL 随包分发** | 运行时需 avcodec/avformat/avutil/swresample 四个 DLL | ECHO 脚本会从 `bin/` 拷；我们需同样处理 |
| **DSD 路径** | ECHO 有 `DopRingSource` / `NativeDsdRingSource`，但我们的 DSD 已调通 | 先不动 DSD，接管稳定后再评估 |
| **实机验证** | 沙箱无法验证出声，且 Python 管道写子进程被沙箱拦（Errno 22） | A1/A2 必须由用户在真机确认 |

### 3.3 与已做的 P1 流式工作的关系
P1（`StreamingWaveReader` + `StreamingPlayback` 开关）是**独立成果，不白做**：
若 audio-host 接管顺利，FFmpeg 管道流式会被 libav 进程内解码取代；
但若接管中途要回退，P1 的开关仍在，可继续用。

---

## 4. 当前进度与下一步

**A1 已完成**（提交 `b161064`）：`CelesteMusicPlayer/EchoHostTransport.cs` + 验收工具
`tools/EchoHostTransportRegression`。

### ⚠ 方案修正：fd 3/4 走不通，改用标准流

原计划照抄 ECHO 的 `--rpc-stdin-fd 3 --rpc-stdout-fd 4`（Node/libuv 的
`stdio:['pipe','pipe','pipe','pipe','pipe']`）。**实测走不通**，根因：

- 宿主只做 `_get_osfhandle(fd)`，**自己不调用 `_open_osfhandle`** —— 它假定父进程已建好 fd。
- Windows CRT 只从 `STARTUPINFO` 的三个标准句柄建立 fd 0/1/2，
  **继承来的额外管道句柄不会自动变成 fd 3/4**。
- libuv 能用 fd 3/4，是因为它替子进程显式做了 fd 关联。

⇒ 改传 `--rpc-stdin-fd 0 --rpc-stdout-fd 1`：RPC 走标准输入/输出，日志走 fd 2。

### A1 验收结果（实测，全部走通）
| 命令 | 结果 |
|---|---|
| `rpc.ping` | `pong` |
| `device.enumerate` | 列出真实声卡（Realtek / NVIDIA / FiiO KA13） |
| `audio.openFile` | 真实解码，返回 operationId / 时长 / 采样率 / codec |
| 推送事件 | 收到 `audio.firstPcm` / `audio.position` / `audio.ended` |
| `audio.seek` / `pause` / `resume` / `stop` | 全部成功 |

**A2 共享模式候选**已接入主播放器（`a6cec4f`）。2026-12-13 用户试用反馈正常。日常发布维持原默认播放链。

**A3 第一批**迁移 ReplayGain。曲目标签沿用 Celeste 读取方式，ECHO 负责执行响度调整，原播放链保留故障接续。后续批次依次验证其它 DSP 和无缝续接。构建入口和设备回采记录见 [验收记录](VERIFY-2026-12-12-audio-host-commands.md)。

