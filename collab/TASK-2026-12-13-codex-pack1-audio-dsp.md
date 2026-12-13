# Codex 执行任务单：第 1 包 — 音频输出控制台 + 12 项 DSP / 参数 EQ 页（2026-12-13）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，完成后由总控统一验收、测试、编译与提交。

---

## 必读后端真相源（先读再写，不猜字段）
- `CelesteMusicPlayer/WebAudioSettingsService.cs`（`audioSettings` 全部操作与快照字段）
- `CelesteMusicPlayer/WebAudioChainService.cs`（`audioChain` 全部字段）
- `CelesteMusicPlayer/MainWindow.DspNav.cs`（12 项 / 6 组 DSP 导航唯一顺序）
- `CelesteMusicPlayer/MainWindow.WebDsp.cs`（`dsp` 全部操作：`get`/`modules`/`module`/`setControl`/`profiles`/`eq` 等）
- `CelesteMusicPlayer/CelestePipeBridgeServer.cs`（确认 `audioSettings`/`audioChain`/`dsp` 已暴露；若需要读写 `EchoNativePlayback`/`StreamingPlayback`/`HiFiSoftwareVolume`/`OutputBufferMs`/`DsdOutputMode`/`DopContainerMode`/`AsioFeederEnabled`/`CrossfadeMs` 等现行有效音频字段，可在 `CelestePipeBridgeServer.cs` 中补充轻量的 `audioPrefs` 命令或在已有命令上扩展，**绝对不要暴露已废弃的 DSD 缓存/预载开关**！）

---

## 目标 1：全新「播放与音频设置页」（新增 `ui-flutter/lib/pages/audio_settings_page.dart`）
采用 Symfonium 清晰的卡片分组风格（深/浅双主题 `SymfoniumPalette`、圆角 14、使用 `TactilePress` 和 `CelesteMotion`），包含 4 大分区：
1. **实时音频信号链路（接入 `audioChain`）**：
   - 顶部状态徽章：`Bit-Perfect` 确认状态 + 判定原因 + 实时采样率/位深/缓冲摘要。
   - 横向可视化信号链节点条：`解码 → DSP → 采样率 → 硬件输出`（展示每个节点的 `title`、`stateText`、`detail`、延迟 `latencyMs`，按 `active`/`bypassed`/`standby`/`off` 区分语义色）。
   - 展开/折叠查看详细技术字段（`fields`、`dacFields`、`diagnostics`）与手动刷新按钮。
2. **输出设备与模式（接入 `audioSettings`）**：
   - 输出模式分段选择：`WASAPI 共享` / `WASAPI 独占` / `ASIO`（切模式调用 `setMode`，刷新设备列表）。
   - 输出设备下拉框 + 刷新设备按钮（调用 `setDevice` / `refresh`）。
   - 引擎与 HiFi 开关：ECHO 原生音频引擎开关、流式解码起播、HiFi 软件音量、输出缓冲(ms)滑块。
   - **解码与 DSD**（严格剔除已废弃的 DSD 预载/缓存项！）：仅保留现行生效的 `DSD 输出方式`（转成 PCM / DoP 直出 / ASIO 原生 DSD）、`DoP 容器摆位`（24位紧凑 / 32位标准集装箱）、`ASIO 后台喂料`开关。
   - 设备 DSP 自动记忆开关（`deviceMemory`）+「保存当前设备 DSP 配置」按钮（`saveDeviceProfile`）。
3. **播放行为与过渡**：
   - 播放速度滑块（`0.5×–2.0×`，调用 `audioSettings` `setRate`）+ 变速保调开关（`setPitch`）。
   - 交叉淡化时长滑块（`0–12000ms`）。
   - A-B 循环快捷控制条（设 A 点 / 设 B 点 / 启停 / 清除，调用 `audioSettings` `ab`）。
   - 睡眠定时器选择（关闭 / 15/30/45/60 分钟 / 播完当前曲等，调用 `audioSettings` `setSleep`）。
4. **直达入口卡片**：醒目的「打开 12 项 DSP 与参数 EQ 机架 →」跳转卡片。

---

## 目标 2：模块化 12 项 DSP / 参数 EQ 页（新增 `ui-flutter/lib/pages/dsp_page.dart`）
- **插件化扩展架构预留**：
  - 定义清晰的 `DspModuleDescriptor` 与 `DspEnginePluginSlot`（支持内置原生 DSP 机架模块，并在左侧栏底部预留一个干净的「外部 DSP 插件槽（预留 FluidEQ / 第三方开源 DSP 插件化扩展）」信息卡片，方便未来热插拔，不写死业务逻辑）。
- **左侧分组导航栏（严格按 `MainWindow.DspNav.cs` 的 12 项 / 6 组顺序）**：
  - 无组标题：`听音方案`、`DSP 机架编排`
  - `输入`：`输入余量`、`响度 · ReplayGain`
  - `采样率`：`SRC / 升频`
  - `塑形`：`参数 EQ`、`动态压缩器`
  - `声道`：`声道工具`、`立体声场`、`声道矩阵`
  - `空间`：`FIR / 房间校正`
  - `输出安全`：`输出安全`
  - 每项右侧显示来自 `dsp` `operation: 'modules'` 的真实激活状态指示灯（绿点/强调色圆点）。
- **核心「参数 EQ」面板**：
  - 顶部控制栏：EQ 总开关、前置增益(Preamp dB)滑块、内置/用户预设下拉选择、撤销/重做、A/B 对比切换、复位平坦按钮。
  - **交互式频率响应曲线 (`CustomPainter`)**：
    - 对数频率轴 `20Hz – 20kHz`、自适应 dB 刻度网格（含 0dB 基准线）、平滑三段渐变响应曲线 + 半透明填充面积。
    - 可鼠标直接拖拽各频点节点（横向调频率 `freq`，纵向调增益 `gain`，拖动中实时重绘曲线，松手/节流同步回后端）。
  - 下方频段参数条：选中某个频点后可精调开关、滤波器类型、频率、增益、Q 值。
- **「听音方案」面板**：
  - 接入 `dsp` `profiles` / `profileSave` / `profileApply` / `profileUpdate` / `profileDelete`，支持新建、应用、更新与删除方案。
- **其余 10 项 DSP 模块面板**：
  - 接入 `dsp` `operation: 'module'` 返回的自描述控件列表（开关、滑块、下拉、只读信息卡），用户修改时调用 `setControl` 实时生效并刷新激活状态灯！

---

## 目标 3：路由接入与单元测试
- 修改 `ui-flutter/lib/pages/search_settings_pages.dart` 与 `ui-flutter/lib/main.dart`：
  - 设置页「播放」入口指向新的 `AudioSettingsPage`，并新增「DSP 与参数 EQ」一级入口卡片。
  - **正在播放沉浸页**（`now_playing_overlay.dart`）底部工具栏的 DSP 按钮点击后自动收起沉浸页并直达 `DspPage`！
- 新增单元测试 `ui-flutter/test/audio_dsp_test.dart`：
  - 验证 `AudioSettingsPage` 渲染输出模式/设备/链路节点，切换模式和倍速发送正确的 `audioSettings` 命令，且不包含废弃的 DSD 缓存/预载文案；
  - 验证 `DspPage` 严格展示 12 项导航与激活状态灯、参数 EQ 曲线渲染与拖动频点同步后端、通用模块自描述控件触发 `setControl`、以及预留的 DSP 插件扩展槽可见。
- 如修改了 C# 文件，执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 0 错误。
- 格式化修改的 Dart 文件，不要执行 `git commit`。
