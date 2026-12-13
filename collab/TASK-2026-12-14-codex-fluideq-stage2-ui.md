# Codex 执行任务单：FluidEQ 第 2 阶段 — 专业母带级 FluidEQ 工作台 Flutter 正式落地（2026-12-14）

> **执行模型**：`gpt-6.3-astra`（`model_reasoning_effort = "low"`）
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **头号红线**：**绝不触碰用户本地曲库文件！** 所有测试只使用 Mock 管道。
> **视觉红线**：
> 1. 布局复杂度与功能密度严格参照专业母带台（四区结构 + 精密弧形旋钮 + 竖排推子阵列 + 实时频谱与双视图监控画布），但**配色与视觉材质严格使用 `SymfoniumPalette` + `ProfileMaterial`**（完美适配深色 / 浅色 / 纯黑 AMOLED + 自定义基色 + 纯色/磨砂/液态玻璃），不硬编码暗青赛博色！
> 2. 界面绝不出现「ECHO」字样；所有卡片用 `Material` / `ProfileMaterial` 不要用带背景色 `DecoratedBox` 包 `ListTile`（防止 Flutter 3.47 断言）。
> 3. 不要执行 `git commit` 或 `git add -A`。

---

## 必读后端真相源（先读再写，确保 100% 协议对齐）
- `native/fluideq-core/README.md`（`fluidEq` 全部 13 项管道命令与数据结构）
- `CelesteMusicPlayer/FluidEqService.cs`（确认所有 `effects` 键名与参数名；如需补 `deesser` 齿音消除或 `liveNormalizer` 标准化字段到 `effects`，可顺手最小扩展并确保 `dotnet build` 0 错误）
- `ui-flutter/lib/pages/dsp_page.dart`、`ui-flutter/lib/pages/dsp_eq_curve.dart`、`ui-flutter/lib/pages/audio_dsp_widgets.dart`

---

## 目标 1：新建专业音频控件库（`ui-flutter/lib/widgets/studio_audio_widgets.dart`）
实现一套高质感、响应顺滑的 Celeste Material 3 专业音频控件：
1. **`StudioRotaryKnob`**（精密弧形旋钮）：
   - `CustomPainter` 绘制 270° 刻度底弧 + 主题强调色进度弧 + 发光中心旋钮与指针刻度；
   - 支持**鼠标上下拖拽微调**、双击快速复位默认值、鼠标滚轮微调；
   - 下方显示精确数值 + 单位（如 `4.5 kHz`、`6.0 dB`、`55%`）与参数名。
2. **`StudioVerticalFader`**（专业竖排推子）：
   - 顶部频率标签（如 `63`、`1k`、`16k`），中间细密 dB 刻度槽 + 0dB 中心基准线 + 可拖动滑块帽（支持拖拽与双击归零），底部显示实时 dB 增益与 Q 值。
3. **`StudioLevelMeters`**（高精度双声道实时电平表 + LUFS）：
   - L / R 双竖条分段电平表，带 dB 刻度（`0` / `-6` / `-12` / `-24` / `-48` / `-60`）、顶部峰值保持白线、削波红灯告警以及下方实时峰值 dB 与瞬时 LUFS 读数。
4. **`StudioEffectVisualizer`**（效果器专属双视图监控画布 `CustomPainter`）：
   - 左侧时域处理/衰减历史波形（`-3s ~ 现在`），右侧按效果器类型呈现专属可视化：
     - `bassForge` / `bassPunch`：低频谐波与冲击曲线；
     - `dimension`：立体声场宽度向量/相位雷达图；
     - `exciter` / `harmonics` / `analogDiode` / `organic`：谐波饱和传输曲线；
     - `dynamics` / `compander` / `limiter`：输入→输出压缩/限幅折线与阈值线；
     - `room` / `reverb` / `convolver`：房间反射脉冲衰减包络；
     - `deesser`：高频齿音作用频段高亮带。

---

## 目标 2：全面升级 `DspPage` 为 Celeste × FluidEQ 专业母带工作台（`ui-flutter/lib/pages/dsp_page.dart` + 拆分辅助文件如 `ui-flutter/lib/pages/fluid_eq_workbench.dart`）
保留 `DspPage(client: ..., palette: ..., onBack: ...)` 构造函数签名与现有测试兼容，内部全面升级为专业四区工作台：

1. **顶部工作台主导航条**：
   - 4 个清晰切页 Tab：`均衡器`、`DSP 机架`、`耳机校正与卷积`、`方案与链路`；
   - 右侧提供：当前激活方案名、一键 A/B 对比开关、全局重置、以及「频谱背景样式」快捷切换（`分格频谱柱` / `平滑频谱` / `仅曲线`）。
2. **常驻最左侧竖条总控台（宽 88px，贯穿全部 4 个子页）**：
   - 大圆形发光总电源按钮（调用 `fluidEq` `setGlobal` `enabled`）；
   - `StudioRotaryKnob` 前置增益旋钮（`-18 ~ +18 dB`，调用 `setGlobal` `preampDb`）；
   - 「自动归一化」紧凑开关（`autoNormalize`）、「防削波」紧凑开关（`antiClip`）；
   - `Expanded` 占满剩余高度的 `StudioLevelMeters`（定时轻轮询 `fluidEq` `meters`，`dispose` 时必须取消定时器！）。
3. **子页 1：均衡器主台**：
   - **中央上半区（~56% 高度）**：超大对数频响曲线画布（`20Hz–20kHz`），叠加可切换的动态频谱柱/平滑频谱背景与峰值掉落点，曲线直接绘制来自 `fluidEq` `curve`（201 点）的真实响应曲线 + 发光可拖动节点圆环（拖拽实时更新 `setBand`）；
   - **中央下半区（~44% 高度）**：三 Tab 切换：
     - `你的均衡`：顶部工具条（频段数、添加频段、清空、平坦复位）+ 横向可滚动的 **15 段 `StudioVerticalFader` 竖排推子阵列**；
     - `预设`：精选预设卡片墙（平坦、流行、摇滚、人声、古典、低音增强、ACG、深夜低音量等，一键应用）；
     - `音色`：4 个宏观 `StudioRotaryKnob` 旋钮（超低频 / 低频厚度 / 人声清晰度 / 高频空气感，联动调整对应频段）。
   - **右侧 Inspector 栏（宽 276px，可折叠）**：
     - **EQ 模式卡片**：强度（`普通` / `录音室 ×0.5` / `强力 ×2`）、响应 Q（`恒定` / `比例` / `非对称`）、相位（`最小相位` / `线性相位`）、音质（`极致 Matched` / `经典`）—— 全部实时调用 `fluidEq` `setMode`！
     - **方案配置卡片**：方案下拉选择、新建配置、还原、更新、删除（调用 `applyPreset` / `savePreset` / `deletePreset`）。
     - **当前选中频段精调卡**：频率 / 增益 / Q 值微调与单段开关。
4. **子页 2：DSP 效果器机架（四区精工布局）**：
   - **左侧效果链列表（宽 188px）**：分组列出全部 FluidEQ 效果器，每项带图标、名称、和**独立快捷开关**（调用 `fluidEq` `setEffect`）：
     - 低频：`低音熔炉 (Bass Forge)`、`低音冲击 (Bass Punch)`
     - 音色与模拟：`激励器 (Exciter)`、`模拟谐波 (Harmonics)`、`模拟二极管 (Analog Diode)`、`有机质感 (Organic)`
     - 空间与声场：`空间感 (Dimension)`、`房间模拟 (Room)`、`混响 (Reverb)`
     - 动态与母带：`动态压缩 (Dynamics)`、`压扩器 (Compander)`、`防削波限幅 (Limiter)`（以及若后端支持则含 `齿音消除 (De-Esser)`、`自动标准化`）
   - **中央主控区**：
     - 顶部：当前效果器名称、预设快捷切换、单效果复位与开关、通俗人话功能说明；
     - 中部：大尺寸 `StudioEffectVisualizer` 专属双视图实时可视化画布；
     - 下部：**分块精工参数卡片组（使用 `StudioRotaryKnob` 弧形旋钮 + 紧凑切换按钮）**，实时同步 `fluidEq` `setEffect`！
5. **子页 3：耳机校正与卷积**：
   - 支持加载本地单声道 `.wav` 脉冲响应文件（调用 `fluidEq` `setEffect` `effect: 'convolver', enabled: true, path: ...`），展示脉冲波形与采样率匹配提示；
   - 提供内置经典耳机目标曲线参考（Harman 2019 / Diffuse Field / Studio Flat）一键写入 EQ 频段。
6. **子页 4：听音方案与实时链路**：
   - 完整方案管理列表（切换、新建、覆盖保存、删除）+ 实时信号链节点可视化（接入 `audioChain` + `fluidEq` 引擎状态与延迟信息，清晰展示「原生音频引擎 → FluidEQ（最小/线性相位） → 效果器机架 → 输出设备」）。

---

## 验收与自检
1. 更新/保留 `ui-flutter/test/audio_dsp_test.dart` 并新增 `ui-flutter/test/fluideq_studio_test.dart`（**仅使用 Mock 管道，严禁访问本地曲库**）：
   - 验证左侧总控台电源开关、前置增益旋钮拖动、自动归一化/防削波发送 `fluidEq` `setGlobal`；
   - 验证均衡器主台 15 段竖排推子与频响曲线节点拖动发送 `setBand`，右侧 EQ 模式（强度/Q/相位/音质）发送 `setMode`；
   - 验证 DSP 效果器机架切换不同效果器、开关与旋钮发送 `setEffect`，专属可视化无渲染报错；
   - 验证耳机校正与卷积、听音方案切换/保存/删除，以及页面 `dispose` 时所有轮询定时器清理完毕无悬挂；
   - 验证全部页面不含「ECHO」字样。
2. 如修改了 C# 文件，执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 0 错误。
3. 格式化全部修改的 Dart 文件，不要执行 `git commit`。
