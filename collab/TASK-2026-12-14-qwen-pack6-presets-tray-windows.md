# TASK: 第 6 包 — 7 套内置主题预设（源自 7 份 Symfonium JSON）+ 任务栏托盘图标右键菜单 + 零散桌面辅助窗口

## 多 Agent 协作提醒
工作区可能有其他并行 agent 的未提交文件，**严禁修改或删除无关文件**，仅修改本任务单涉及的文件；**禁止 `git commit`**。

## 具体实现要求

### 1. 内置 7 套一键切换主题预设（由用户提供的 7 份 Symfonium JSON 精准转化）
- 文件：`ui-flutter/lib/models/ui_profile.dart`、`ui-flutter/lib/pages/interface_customizer_page.dart`
- 在 `ui_profile.dart` 中新增 `class BuiltInThemePreset` 与静态列表 `builtInThemePresets`（共 7 套，外加「Celeste 默认」还原项），每套包含 `id`、`name`、`subtitle`、`previewColor`、`profile`：
  1. **录音室磨砂**（源自 Qobuz）：深色、磨砂材质 (`frosted`)、主色 `#E2E8F0`、圆角 `8`、基础进度条 (`basic`)、`pcStandard` 底栏、30px 加粗居中逐字歌词、行距 30。
  2. **深海双胶囊**（源自 Symphi）：AMOLED 纯黑、主色 `#FF6600`、开启封面动态取色、悬浮胶囊底栏 (`symfoniumCompact` + `miniBarFloating: true`)、波浪进度条 (`wave`)、行距 27。
  3. **翡翠高对比**（源自 Spotie）：深色、主色 `#00FF99`、开启高对比度 (`highContrast: true`)、`pcStandard` 底栏、基础进度条、居中逐字歌词、行距 18。
  4. **绯红沉浸**（源自 Apple Music 风格）：深色、主色 `#E22728`、磨砂材质 (`frosted`)、圆角 `14`、`topProgress` 顶部通栏进度条底栏、左对齐加粗逐字歌词、行距 25。
  5. **星曜波形**（源自 Stellar Material）：深色、主色 `#FF3300`、高对比度 + 封面动态取色、圆角 `16`、**音频波形进度条 (`waveform`)**、`symfoniumCompact` 胶囊底栏、30px 左对齐歌词、行距 25。
  6. **极黑光晕**（源自 Samsung Music）：AMOLED 纯黑、高对比度、圆角 `14`、背景模糊 `100`、基础进度条、21px 紧凑居中逐字歌词、行距 10。
  7. **纯黑 HiFi**（源自 TIDAL 风格）：AMOLED 纯黑、主色 `#FFFFFF`、高对比度、圆角 `8`、`topProgress` 底栏、30px 粗体左对齐大行距（33）逐字歌词。
- 在 `interface_customizer_page.dart` 顶部增加「**内置风格预设**」横向/网格精选条（带色彩圆点 + 名称 + 一句特点描述），点击一键应用对应预设，并支持与自定义参数继续微调或导出 JSON。

### 2. 任务栏托盘图标与右键菜单接入（C# 后台 + Flutter 主窗联动）
- 文件：`CelesteMusicPlayer/WindowsTrayService.cs`（或 `WindowsTrayIcon.cs` / `CelestePipeBridgeServer.cs` / `App.xaml.cs` / `MainWindow.AppFlow.cs` — 先检查现有托盘初始化位置）。
- 目标：在 Flutter 桌面运行模式（`--headless` 无窗口 C# 后台 + `celeste_ui.exe`）下，系统托盘（任务栏右下角通知区域）正确常驻 Celeste 图标并支持完整右键菜单：
  - **显示 / 置顶主窗口**：向 Flutter 管道推送 `window.show` 事件（或调用 Win32 激活 `celeste_ui` 窗口），双击托盘图标同样触发显示/置顶；
  - **当前曲目状态**（显示正在播放的「歌名 - 艺术家」，未播放时显示「Celeste 音乐播放器」）；
  - **播放 / 暂停**、**上一首**、**下一首**（直接调用现有播放控制）；
  - **音效处理（参数均衡器）**：推送 `ui.navigate` (`target: 'dsp'`) 并置顶主窗口；
  - **切换桌面歌词**：调用现有桌面歌词开关；
  - **退出 Celeste**：优雅关闭后台与托盘图标并通知前端退出。
- 在 Flutter 端（`ui-flutter/lib/main.dart`）监听来自管道的 `window.show` 与 `ui.navigate` 事件（例如切到 `'dsp'` / `'settings'` / `'tags'`）。
- 注意：菜单中不出现 `ECHO` 或 `FluidEQ` 字样。

### 3. 设计并接入 3 个桌面零散辅助窗口（统一 `CelesteDialog` 视觉）
- 新增文件：`ui-flutter/lib/widgets/auxiliary_dialogs.dart`
- 统一使用 `CelesteDialog` 封装 3 个精致实用的桌面窗口，并接入主界面左下角/设置「高级与关于」/快捷键入口：
  1. **`ShortcutsGuideDialog`（快捷键速查窗）**：支持主界面按 `F1` 或 `Ctrl+/` 快速打开，分 3 组展示播放控制、全局导航、标签工作台快捷键。
  2. **`AudioStatusDialog`（实时音频链路浮窗）**：点击底栏音质徽章（如 `FLAC · 24bit/96kHz`）即可弹出，直观显示当前解码格式、采样率、位深、输出模式、均衡器状态与延迟，底部带「打开音效处理」快捷按钮。
  3. **`AboutCelesteDialog`（关于 Celeste 窗口）**：展示 Celeste 标识、版本号、桌面引擎简介与开源许可声明，在「高级与关于」页点击「关于 Celeste」弹出。

## 验收与测试要求
1. 绝不触碰用户本地真实曲库。
2. C#：`dotnet build CelesteMusicPlayer/CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 0 错误。
3. Flutter：补充测试覆盖 7 套内置预设一键应用、`ShortcutsGuideDialog` / `AudioStatusDialog` / `AboutCelesteDialog` 渲染无溢出、以及 `ui.navigate` 事件路由。
4. 严禁 `git commit`，完成后总结改动文件与验证结果。
