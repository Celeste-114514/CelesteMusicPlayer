# TASK: 第 3 包 — Celeste 自定义元素管理中心（Symfonium 模型）+ JSON 方案导入/导出

## 背景与目标
用户发来了 Symfonium v16.0.0 的导出配置 JSON（`TIDAL For Symfonium`），希望在 Celeste 的「自定义与外观」板块里拥有一个**结构清晰、PC 桌面化、可管理各种自定义元素的统一管理中心**，并支持方案的 **JSON 导入/导出（含对 Symfonium JSON 核心视觉参数的智能映射导入）**。

## 多 Agent 协作提醒
工作区中可能有其他并行 agent 正在维护无关文件（如 `native_file_picker.dart`、`compact_search_field.dart`、`cascading_context_menu.dart`、`windows/runner/file_picker.*` 等）。**请勿修改、回退或删除这些无关文件**，仅聚焦本任务单涉及的文件。

## 具体实现要求

### 1. 扩展 `UiProfile` 模型（向后兼容旧配置）
- 文件：`ui-flutter/lib/models/ui_profile.dart`
- 在保留现有字段和默认值的同时，扩展 PC 桌面端 5 大自定义维度（全部可序列化为 JSON 并持久化）：
  1. **主题与材质（Appearance）**：
     - `darkMode`（跟随深浅 / 标准深色 / AMOLED 纯黑）
     - `accentSeed`（主色种子 + 预设色板 + 自定义十六进制色值）
     - `highContrast`（高对比度开关）
     - `surfaceMaterial`（纯色 Material 3 / 磨砂 / 液态玻璃）
     - `cornerRadius`（全局圆角半径 `4.0 ~ 20.0`，默认 `12.0`）
     - `dynamicNowPlayingColor`（播放页封面动态取色开关）
  2. **导航与首页编排（Navigation & Home）**：
     - 保留并增强现有首页板块排序、显隐与每行样式/展示密度控制。
  3. **底栏与沉浸播放页（Player & Mini Bar）**：
     - `miniBarFloating`（迷你底栏悬浮胶囊开关）
     - `miniBarCornerRadius`（底栏圆角 `8 ~ 32`）
     - `seekBarStyle`（进度条样式：`basic` 基础 / `wave` 波浪 / `waveform` 波形）
     - `nowPlayingCoverRotate`（沉浸页专辑封面旋转开关）
     - `nowPlayingCoverRadius`（沉浸页封面圆角 `0 ~ 50%`）
     - `nowPlayingBgBlur`（沉浸页背景模糊强度 `0 ~ 100`）
     - `showAudioQualityBadge`（显示 Hi-Res / Lossless / DSD 音质徽章）
  4. **媒体库与详情页（Library & Detail Pages）**：
     - `libraryCardDensity`（`compact` 紧凑 `168px` / `standard` 标准 `200px` / `comfortable` 宽松 `230px`）
     - `detailShowTrackNumber`（专辑曲目显示编号）
     - `detailShowComposer`（显示作曲家/编码信息）
     - `detailTwoPaneHeaderPercent`（详情页宽屏左侧头图比例 `30% ~ 48%`）
  5. **歌词外观（Lyrics Appearance）**：
     - `lyricMainSize`（主歌词字号 `18 ~ 38`，默认 `26`）
     - `lyricTranslationSize`（翻译字号 `12 ~ 24`，默认 `16`）
     - `lyricLineSpacing`（行距 `8 ~ 40`，默认 `18`）
     - `lyricBold`（主歌词加粗开关）
     - `lyricKaraoke`（逐字卡拉OK高亮开关）
     - `lyricFadeDistant`（远行渐隐开关）
     - `lyricCentered`（居中对齐开关）
- **JSON 方案导入/导出方法**：
  - `toExportJson()`：导出带 `format: "celeste-ui-profile", version: 1, name, profile` 的完整 JSON 字符串。
  - `importFromJson(String raw)`：
    - 支持直接导入 Celeste 自身导出的 JSON；
    - **同时兼容导入 Symfonium 导出的 JSON**（当检测到顶层含 `"style"` 字符串字段时，自动解析其中的 `a`（`dark.mode`、`theme.color.seed`、`theme.corner.size.custom`、`theme.color.contrast`）、`i`（`home.rows` / `home.rows.hidden`、`now.playing.page.configuration` 里的 `compact.layout.floating` / `cornerRadiusDp` / `seek.behavior.style` / `cover.rotation`）、`d`（`lyrics.appearance` 里的 `main.default.typography.size` / `lyrics.lyrics.spacing` / `lyrics.karaoke.enabled` / `lyrics.center.text`）并映射到 Celeste 的 `UiProfile`，返回成功导入的字段摘要！）。

### 2. 重构「自定义与外观」为 5 模块可视化管理中心
- 文件：`ui-flutter/lib/pages/interface_customizer_page.dart`
- 适配第 2 包的 PC 双栏嵌入模式（`embedded` 时不显示多余返回按钮）：
  - 顶部简洁工具栏：标题「自定义元素管理中心」 + 「导出方案」「导入方案」「恢复默认」按钮（导出支持一键复制到剪贴板并提示；导入支持原地展开输入框粘贴 JSON 或从剪贴板导入，无需简陋弹窗，展示导入生效摘要）。
  - 5 个清晰分类切换胶囊（ChoiceChip / Segmented）：
    1. **主题与材质**
    2. **导航与首页**
    3. **底栏与播放页**
    4. **媒体库与详情**
    5. **歌词外观**（附带实时预览条：立即看到主歌词 + 翻译字号、行距、加粗、居中效果！）
  - 所有选项均采用原地展开/滑块/开关，符合 Flutter 3.47 规范（不在彩色 Container/DecoratedBox 里直接放 ListTile/SwitchListTile）。

### 3. 将新增自定义参数真实接入对应界面
- `ui-flutter/lib/pages/library_pages.dart`：卡片网格 `maxCrossAxisExtent` 读取 `UiProfileController.instance.profile.libraryCardMaxWidth`（根据 `compact/standard/comfortable` 动态联动）。
- `ui-flutter/lib/pages/now_playing_overlay.dart`：读取 `nowPlayingCoverRotate`、`nowPlayingCoverRadius`、`nowPlayingBgBlur`、`showAudioQualityBadge`、`seekBarStyle` 及歌词字号/行距/对齐配置，实现所见即所得。
- `ui-flutter/lib/main.dart`：迷你底栏读取 `miniBarFloating` 与 `miniBarCornerRadius`。

## 验收与测试要求
1. 绝不触碰用户本地真实曲库。
2. 更新/扩充 `ui-flutter/test/pack3_customizer_test.dart`，覆盖：
   - 5 个自定义分类切换与参数修改持久化；
   - Celeste JSON 导出与重新导入还原；
   - Symfonium JSON（含 `style` 嵌套 JSON 字符串）智能映射导入测试（验证 `dark.mode: "black"`、`theme.corner.size.custom: 8`、`lyrics.karaoke.enabled: true` 等正确映射）；
   - 媒体库密度与沉浸页/歌词样式联动生效。
3. 严禁 `git commit`，完成后总结修改文件与验证结果。
