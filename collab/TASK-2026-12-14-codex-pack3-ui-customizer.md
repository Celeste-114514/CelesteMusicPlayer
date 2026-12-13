# Codex 执行任务单：第 3 包 — 设置合理重分类 + Symfonium 高度自定义界面引擎 + 封面/头像多样式生成（2026-12-14）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，完成后由总控统一验收、测试、编译与提交。

---

## 目标 1：设置页一级分类合理重整（`search_settings_pages.dart`、`settings_subpages.dart`）
修复「全局热键/系统集成被混在离线缓存里」的问题，把设置主页整理为清晰、符合 PC 桌面播放器直觉的 8 个一级入口：
1. **界面与外观**（进入全新的高度自定义界面总控台，见目标 2）
2. **播放与音频**（`AudioSettingsPage`）
3. **DSP 与参数 EQ**（`DspPage`）
4. **歌词与封面**（`LyricsSettingsPage`）
5. **管理媒体源**（`MediaSourcesPage`：本地文件夹 + 全部 7 种网络源）
6. **离线、缓存与在线服务**（`CacheOnlineSettingsPage`：只放封面/转码缓存统计与清理、缓存上限、清理最近播放、在线搜索默认平台、Last.fm；**彻底移出全局热键与 Windows 系统项**）
7. **常规、快捷键与系统**（新增独立子页 `GeneralSystemSettingsPage`：关闭按钮行为、随 Windows 启动、启动恢复曲库/播放/自动起播、**全局热键开关与热键列表**、接入系统媒体控制 SMTC、任务栏播放条、文件关联、迷你播放器与零散播放窗偏好）
8. **高级与关于**（`AdvancedAboutPage`：配置导入/导出、按分组恢复默认、诊断信息、版本与在线检查更新）

---

## 目标 2：Symfonium 高度自定义界面引擎（新增 `ui-flutter/lib/models/ui_profile.dart` 与 `ui-flutter/lib/pages/interface_customizer_page.dart`）

### 2.1 数据模型与持久化：`ui-flutter/lib/models/ui_profile.dart`
- 定义完整可序列化 JSON 的 `UiProfile`（支持本地文件落盘 `%APPDATA%\CelesteMusicPlayer\flutter_ui_profile.json`，启动自动加载，改动即时保存，支持 JSON 字符串导入/导出、内置 3 套开箱预设「默认深蓝」「纯黑 AMOLED」「温暖极简浅色」、一键恢复默认）：
  1. **主题、调色板与材质**：
     - `themeMode`：`system` / `light` / `dark` / `amoled`（纯黑 `#000000`）
     - `colorSource`：`defaultBlue` / `customSeed` / `dynamicCover`（跟随当前播放封面动态取色）
     - `seedColorValue`（自定义基色，预设 10 个精选色块 + Hex 输入）
     - `paletteStyle`：`tonalSpot` / `neutral` / `vibrant` / `expressive` / `monochrome`（基于 `ColorScheme.fromSeed` + `DynamicSchemeVariant` 或精确 HSL 调色算法生成整套 `SymfoniumPalette`，界面直接展示色块预览条！）
     - `contrastLevel`：`low` / `normal` / `high`
     - `surfaceMaterial`：`solid`（纯色 Material 3）/ `frosted`（柔和磨砂半透明层级）/ `liquidGlass`（液态玻璃高光描边与通透卡片）
     - `motionSpeed`（0.5×–1.5×）与 `reducedMotion`
  2. **导航栏自定义**：
     - `navItems`（可勾选增删 + 拖拽排序，固定保留「主页」「设置」，可选钉住「媒体库」「搜索」「专辑」「艺术家」「播放列表」「文件夹」）
     - `navOnRight`（导航轨放左侧或右侧）
  3. **主页区块自由编排**：
     - `homeSections`（列表项包含 `id`、`title`、`visible`、`style`：`grid` 封面墙 / `bigCard` 横向大卡 / `banner` 宽幅横条 / `strip` 紧凑横条 / `list` 列表），支持**拖拽排序 + 眼睛开关显隐 + 单独切换区块样式 + 一键重置布局**！
     - 支持开关顶部统计卡片与 Hero 区域。
  4. **媒体库与详情页模板**：
     - `libraryColumns`（列数 3–6）、`librarySpacing`（紧凑/正常/宽松）
     - `centerGridText`（网格文字居中）、`showItemCounts`（显示项目数量）
     - `detailHeaderStyle`（标准 / 紧凑 / 沉浸大图）、`detailDynamicColor`（详情页动态取色）
     - `nowPlayingDiscStyle`（圆形旋转唱片 / 圆角方形封面）
  5. **艺术家/歌单「从歌曲生成」默认头像样式**：
     - `generatedArtStyle`：
       - `uappElevated`（**UAPP 浮雕四宫格**：底层虚化压暗主封面 + 前景 2×2 带圆角阴影的 4 张缩略图）
       - `classicQuad`（**经典无缝四宫格**：紧凑 2×2 拼接）
       - `vinylFan`（**唱片叠层**：最多 3 张封面错位层叠带阴影）
       - `minimalMono`（**极简首字/单封聚焦**：主题渐变底 + 居中主视觉）

### 2.2 `SymfoniumPalette` 动态生成支持（`ui-flutter/lib/theme/symfonium_theme.dart`）
- 保留 `SymfoniumPalette.dark` 与 `SymfoniumPalette.light` 静态常量向后兼容。
- 新增 `SymfoniumPalette.fromProfile(UiProfile profile, Brightness systemBrightness, {Color? dynamicCoverSeed})`，根据 `themeMode`（含 `amoled` 纯黑）、`seedColor`、`paletteStyle`、`contrastLevel`、`surfaceMaterial` 实时计算整套和谐色板，并在 `main.dart` 全局生效！

### 2.3 界面自定义总控台：`ui-flutter/lib/pages/interface_customizer_page.dart`
- 复刻 Symfonium 界面设置分层结构（全部用 `Material` 卡片，避免触发 Flutter 3.47 `ListTile` 断言）：
  - 顶部 **应用程序样式预设条**：切换预设 / 导入 JSON / 导出 JSON（复制到剪贴板或保存文件）/ 恢复默认。
  - **主题、配色与材质**子区：主题模式分段按钮（系统/亮色/暗色/纯黑）、颜色源、基色色板、调色板风格、对比度、实时色块预览条、材质层切换（纯色 / 磨砂 / 液态玻璃）、动效速度。
  - **导航栏编辑**：弹窗或内联列表，勾选可钉项 + 拖拽排序 + 左右侧切换。
  - **主页区块编排**：`ReorderableListView` 拖拽排序 + 眼睛开关显隐 + 每项独立样式下拉选择 + 重置布局。
  - **媒体库、详情页与正在播放**：网格列数/间距、文字居中、详情页页眉样式、正在播放封面样式（圆形旋转 / 方形）、**默认生成封面/头像样式（4 套实时预览卡片）**。

---

## 目标 3：多样式「从歌曲生成」组件 + 封面/头像自定义编辑器（新增 `ui-flutter/lib/widgets/artwork_generator.dart`）
- 实现 `GeneratedArtwork` 组件，支持全部 4 种样式（`uappElevated`、`classicQuad`、`vinylFan`、`minimalMono`），并在艺术家网格/详情页与播放列表拼贴封面中按 `UiProfile.generatedArtStyle` 生效！
- 实现「更改本地缩略图 / 头像」弹窗 (`showArtworkEditorDialog`)：
  - 支持 4 种来源标签页/选项：
    1. **从歌曲生成**（实时预览 4 种样式，点选即应用）
    2. **本地图片**（输入或选择本地 jpg/png/webp 文件路径，带**粗略缩放与偏移裁剪预览窗**）
    3. **图片 URL**（输入网络图片链接预览并应用）
    4. **在线搜索**（打开浏览器/在线图源快捷检索并粘贴图片地址）
  - 接入艺术家右键菜单「更改本地头像/缩略图」与专辑右键菜单「更改本地缩略图」，支持会话+本地配置持久化并可一键「移除自定义图像」恢复默认！

---

## 验收与自检
1. 接入 `ui-flutter/lib/main.dart`：
   - 全局加载并监听 `UiProfileController`（自动保存 JSON），让主题模式/纯黑/基色/调色板/材质/左右导航栏/自定义导航项/主页区块排序与样式/正在播放封面形态全部真实生效！
2. 新增单元测试 `ui-flutter/test/pack3_customizer_test.dart`：
   - 验证设置主页已将「常规、快捷键与系统」独立于「离线、缓存与在线服务」；
   - 验证 `UiProfile` JSON 序列化/反序列化、预设切换、纯黑 AMOLED 与自定义基色调色板生成；
   - 验证主页区块拖拽/隐藏生效、导航栏自定义项增删生效；
   - 验证 `GeneratedArtwork` 4 种样式渲染无报错、封面/头像编辑弹窗 4 种来源切换无报错。
3. 格式化所有改动 Dart 文件，确保无任何新增 `ECHO` 字样，不要执行 `git commit`。
