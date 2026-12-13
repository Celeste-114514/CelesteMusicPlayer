# Codex 执行任务单：FluidEQ 原生引擎整合第 1 阶段 — 编译原生 DLL + 接入 C# 音频链与管道（2026-12-14）

> **执行模型**：`gpt-6.3-astra`（`model_reasoning_effort = "low"`）
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **头号红线**：**绝不触碰用户本地曲库文件！** 所有测试只使用内存合成的正弦波/脉冲 PCM 缓冲验证。
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`；不要在任何新增 UI/文案里出现「ECHO」字样；不要执行 `git commit` 或 `git add -A`。

---

## 已有基础
- `FluidEQ-main/native/dsp-core/` 与 `LICENSE`（GPL-3.0-or-later）已提取到 `native/fluideq-core/`（包含 `include/fluideq/*.h` 与 `src/*.cpp`，纯 C++20 零外部依赖）。

---

## 目标 1：为 `native/fluideq-core/` 编写独立的 `CMakeLists.txt` 并导出 Windows 动态库 `fluideq_dsp.dll`
- 阅读 `native/fluideq-core/include/fluideq/dsp.h` 与 `native/fluideq-core/src/`，确认所有源文件与导出符号（`feq_*` C ABI）。
- 编写 `native/fluideq-core/CMakeLists.txt`：
  - C++20，构建 `SHARED` 动态库目标 `fluideq_dsp`（Windows 上通过 `CMAKE_WINDOWS_EXPORT_ALL_SYMBOLS ON` 或 `.def` 文件干净导出 `dsp.h` 中的全部 `feq_*` C 函数）。
  - 同时提供一个独立的控制台自测目标 `fluideq_smoke_test`（创建 `FeqEngine`、配置 15 段 EQ + 线性相位/最小相位切换 + Bass Punch + Dimension + Limiter，喂入 48kHz 立体声正弦波 PCM 帧，验证输出有限值无 NaN/Inf、增益符合预期、电平表非零、销毁无崩溃）。
- 在 `CelesteMusicPlayer/CelesteMusicPlayer.csproj` 中确保编译好的 `fluideq_dsp.dll`（放在 `native/fluideq-core/build/Release/fluideq_dsp.dll` 或复制到输出目录）能自动拷贝到运行目录（存在时拷贝，不存在不阻断构建）。

---

## 目标 2：C# 原生桥接与 DSP 引擎接入（新增 `CelesteMusicPlayer/FluidEqNative.cs`、`CelesteMusicPlayer/FluidEqService.cs`）
1. **`FluidEqNative.cs`**：
   - 使用 `[DllImport("fluideq_dsp.dll", CallingConvention = CallingConvention.Cdecl)]` 精准封装 `native/fluideq-core/include/fluideq/dsp.h` 中的核心 C ABI（`feq_create` / `feq_destroy` / `feq_process` / 参数读写 / EQ 频段设置 / 电平表读取等，具体函数名严格以 `dsp.h` 为准！）。
   - 提供线程安全封装与自动生命周期管理（`IDisposable`），DLL 缺失或版本不匹配时优雅降级不崩。
2. **`FluidEqService.cs`**：
   - 统一管理 FluidEQ 状态与持久化（落盘到用户配置目录 `fluideq_state.json`，含预设保存/加载/还原/更新）：
     - 全局控制：`enabled`（总开关）、`preampDb`（前置增益）、`autoNormalize`（自动归一化）、`antiClip`（防削波限幅）
     - EQ 模式：`strength`（普通/录音室/×2）、`qMode`（恒定/比例/非对称）、`phaseMode`（最小相位/线性相位）、`qualityMode`（极致 Matched / 经典）
     - 多段 EQ 频段列表（默认 15 段：`25, 40, 63, 100, 160, 250, 400, 630, 1k, 1.6k, 2.5k, 4k, 6.3k, 10k, 16k Hz`，支持自由增删/清空/预设）
     - DSP 效果器参数：Bass Forge / Bass Punch、Dimension（声场）、Exciter / Harmonics / Analog Diode / Organic、Dynamics / Compander / Limiter、Room / Reverb、Convolver（脉冲文件）
     - 实时 L/R 声道电平（`peakL` / `peakR` / `rmsL` / `rmsR` / `lufs`）与频响曲线采样点（供 Flutter 前端直接画发光曲线与双声道电平表！）
   - 提供 `ProcessInterleaved(float[] buffer, int frames, int sampleRate, int channels)` 接口，接入现有 C# 音频处理链（检查 `CelesteMusicPlayer/ManagedDspSourceProvider.cs` 与 `CelesteMusicPlayer/AudioPlaybackEngine.cs`，在不破坏 DSD 直出/Bit-Perfect 旁路的前提下，当 FluidEQ 总开关开启时直接对 PCM 帧走 FluidEQ 原生引擎处理！）。

---

## 目标 3：C# 管道暴露 `fluidEq` 命令（`CelestePipeBridgeServer.cs`）
- 在 `CelestePipeBridgeServer.cs` 中新增 `case "fluidEq":`：
  - `operation: "get"` → 返回完整状态快照（总开关、模式、前置增益、全部频段、全部 DSP 效果器参数、预设列表、实时电平与频响曲线数组、引擎可用状态与版本）。
  - `operation: "setGlobal"` / `"setMode"` / `"setBand"` / `"addBand"` / `"removeBand"` / `"clearBands"` / `"reset"` / `"setEffect"` / `"applyPreset"` / `"savePreset"` / `"deletePreset"` / `"meters"`。
  - 确保任何非法参数返回清晰错误，不崩溃。

---

## 验收与自检
1. 尽量尝试构建 `native/fluideq-core`（若沙箱限制无法调用 MSVC/CMake，只需保证 `CMakeLists.txt` 与 C++ 代码完整正确，总控会在沙箱外立刻编译并运行 `fluideq_smoke_test.exe` 验证！）。
2. 执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 C# 后端 0 错误通过！
3. 不要执行 `git commit`。
