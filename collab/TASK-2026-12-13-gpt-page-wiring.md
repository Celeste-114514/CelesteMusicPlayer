# GPT / Codex 执行任务单：Flutter 全页面后端接入（2026-12-13）

> **协作分工**：
> - **架构与规划（Antigravity）**：负责全局蓝图、页面规范、接口边界与验收。
> - **代码实现（GPT / Codex）**：严格按本任务单的「目标、文件落点、接口契约、禁止事项、验收标准」逐包实现并独立 commit。
>
> **开工前必读**：`collab/PROJECT-BRIEF.md` 与 `collab/PLAN-2026-12-13-master-roadmap.md`。  
> **严禁触碰**：`outputs/webview2-shell/`（旧网页壳已停更）、`dist/bugfix-20261104-borderless/`（用户日常版回退目录）。

---

## 当前已完成地基（直接复用，不要重写）
- C# 命名管道服务端：`CelesteMusicPlayer/CelestePipeBridgeServer.cs`（已支持 `ready`/`library`/`coverPath`/`playTrack`/`playAll`/`togglePlay`/`next`/`previous`/`seek(seconds)`/`setVolume`/`favorite`/`setPlaybackOrder`/`nowPlaying`/`waveform`/`home`/`queue`/`more`/`audioReadout`/`audioChain`/`audioSettings`/`dsp`/`browse`/`folders`/`diagnostics`）。
- Flutter 全局动效底座：`ui-flutter/lib/theme/motion_system.dart`（`CelesteMotion`、`TactilePress`、`CelestePageSwitcher`、`AnimatedPlayPauseIcon`、`AnimatedFavoriteButton`）。
- Flutter 全局平滑滚轮：`ui-flutter/lib/theme/smooth_scroll.dart`（已挂到 `MaterialApp.scrollBehavior`，无需逐页重写）。
- Flutter Symfonium 默认样式「正在播放」沉浸页：`ui-flutter/lib/pages/now_playing_overlay.dart`（圆形封面 ↔ 实时歌词、真实波形进度条、7 键工具栏）。
- Flutter 播放队列抽屉：`ui-flutter/lib/pages/queue_drawer.dart`（切歌 + 拖拽换序）。

---

## 任务包 A：音频设置页 + 12 项 DSP / 参数 EQ 页（优先执行）

### 目标
把设置页中的「播放」子页升级为真正可操作的 **音频输出与链路控制台**，并新增完整的 **DSP 与参数 EQ 页面**（接入已有的 `audioSettings`、`audioChain`、`dsp` 管道命令）。

### 文件落点
- **只读参考（确认协议字段，不猜）**：
  - `CelesteMusicPlayer/WebAudioSettingsService.cs`
  - `CelesteMusicPlayer/WebAudioChainService.cs`
  - `CelesteMusicPlayer/MainWindow.DspNav.cs`（12 项 / 6 组导航顺序唯一真相源）
  - `CelesteMusicPlayer/MainWindow.WebDsp.cs`
- **新增/修改（Flutter 侧）**：
  - 新增 `ui-flutter/lib/pages/audio_settings_page.dart`：
    - 接入 `audioSettings`：输出设备下拉选择、输出模式（共享 / 独占 / ASIO）、ECHO 原生引擎开关、流式起播开关、ReplayGain 模式与前级增益。
    - 接入 `audioChain`：可视化展示「解码 → DSP → 采样率 → 硬件输出」完整实时音频链路。
  - 新增 `ui-flutter/lib/pages/dsp_page.dart`：
    - 严格按 `MainWindow.DspNav.cs` 的 12 项 / 6 组展示左侧分组栏：听音方案、DSP 机架编排、输入[输入余量, 响度·ReplayGain]、采样率[SRC/升频]、塑形[参数 EQ, 动态压缩器]、声道[声道工具, 立体声场, 声道矩阵]、空间[FIR/房间校正]、输出安全[输出安全]。
    - 参数 EQ 面板支持交互式频率响应曲线（CustomPainter 绘制对数频率轴 20Hz–20kHz + 可拖动频点 + 预设切换 + 启用开关）。
  - 修改 `ui-flutter/lib/pages/search_settings_pages.dart` 与 `ui-flutter/lib/main.dart`：
    - 把设置页「播放」入口指向新的 `AudioSettingsPage`，并增加「DSP 与均衡器」入口（同时让正在播放页底部第 6 枚 DSP 图标直达 `DspPage`）。

### 动效与视觉硬性要求
- 所有新页面与切换必须使用 `CelestePageSwitcher`、`TactilePress` 和 `CelesteMotion` 时长曲线。
- 沿用 `SymfoniumPalette` 深/浅双主题色板，卡片圆角 14，禁止硬编码纯白/纯黑导致浅色模式看不清字。

### 验收与交付标准
1. `Push-Location ui-flutter; C:\flutter\bin\flutter.bat test; C:\flutter\bin\flutter.bat build windows --release; Pop-Location` 全部退出码 0。
2. 同步 `ui-flutter\build\windows\x64\runner\Release\*` 到 `dist\flutter-prototype-20261213\`（不要动 `dist\bugfix-20261104-borderless\`）。
3. 单独一个 commit，不 `git add -A`，完成后在 `collab/RESULT-2026-12-13-gpt-pack-a.md` 写明改了什么、怎么验证。

---

## 任务包 B：媒体库扩展（真实文件夹 / 播放列表）+ 标签编辑 + 全局设置（任务包 A 验收后执行）

### 目标
1. **C# 管道补口子**（`CelestePipeBridgeServer.cs`）：暴露 `tags`（复用 `WebTagService`）、`settings`（复用 `WebSettingsService`）、`sources`（复用 `WebSourcesService`）。
2. **Flutter 页面接通**：
   - 「媒体库 → 播放列表」接入 `browse`：列出所有歌单、新建/改名/删除歌单、向歌单加歌/删歌。
   - 「媒体库 → 文件」接入 `folders`：支持按真实磁盘目录树逐级钻取。
   - 新增「标签编辑页」接入 `tags`：支持选中单曲或多曲修改标题/歌手/专辑/年份/流派并写回文件。
   - 设置页「管理媒体源」「离线与缓存」「高级」接入真实后端，消灭所有 `onTap: null` 占位项。

---

## 任务包 C：Symfonium 六维高度自定义引擎（任务包 B 验收后执行）

### 目标
- 新增 `ui-flutter/lib/models/ui_profile.dart`（可序列化 JSON，落盘持久化 + 3 套开箱预设 + 导入导出 + 一键还原）。
- 主页支持**区块自由增删 + 拖拽排序 + 每区块独立选样式（封面墙 / 横向大卡 / 宽幅横条 / 列表）**。
- 主题层支持**纯色 Material 3 / 磨砂 / 液态玻璃**材质切换预留与动态取色范围选择。
