# TASK: Pack 10 — 5 大软件风格「正在播放」横屏实机还原 + 预设风格标注 + 艺术家头像穿帮修复与形状自定义

> **架构师（L1）**：Antigravity（已完成截图拆解、代码根因定位与架构方案）
> **执行者（L2）**：DeepSeek `deepseek-flash`（Flash 4.1 1214）
> **验收者（L1）**：Antigravity（在宿主执行 `flutter.bat test`、`flutter.bat build windows --release` 与 `dist` 同步）

---

## 0. 执行硬规矩（极其重要）

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（检查 import、括号、类型匹配、无未定义标识符）即可立即结束并汇报修改清单；外部指挥官会在宿主直接跑 `flutter.bat test`。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，也不要改动与本任务无关的文件（保留其他并行 agent 的未提交改动）。
3. **严格保持向后兼容**：
   - 所有 7 个现有内置预设 ID（`studioFrosted`、`deepSeaCapsule`、`emeraldContrast`、`crimsonImmersive`、`stellarWaveform`、`ultraBlackHalo`、`pureBlackHiFi`）与 `celesteDefault` 必须原样保留；
   - `UiProfile()` 默认构造的原有字段与 JSON 序列化向后兼容（新字段均带安全默认值），确保 `pack3` / `pack5` / `pack6` / `pack7` / `pack8` / `pack9` 测试 100% 继续通过！

---

## 1. 四大核心模块与精确实现方案

### 模块 A：`UiProfile` 新增字段 + 预设明确标注对应软件风格
**文件**：`ui-flutter/lib/models/ui_profile.dart`

1. **在 `UiProfile` 中新增 3 个字段**（含构造函数默认值、`fromJson` 解析、`toJson` 导出、`copyWith` 支持，以及合理的枚举校验）：
   - `final String nowPlayingStyle;`
     - 可选值：`'appleMusic'`（默认） | `'tidal'` | `'samsungMusic'` | `'stellarMaterial'` | `'spotie'` | `'custom'`
   - `final String nowPlayingLyricsSide;`
     - 可选值：`'right'`（默认） | `'left'` | `'hidden'`
   - `final String artistAvatarShape;`
     - 可选值：`'circle'`（默认） | `'roundedSquare'` | `'squircle'` | `'square'`
   - 同步把 `nowPlayingStyle` / `nowPlayingLyricsSide` 纳入 `LayoutOrderLayerView`（或 `SlotLayerView`），把 `artistAvatarShape` 纳入 `ShellLayerView` 的读写/视图，保持五层视图无损往返。

2. **明确标注所有内置预设的软件风格名称与副标题**（保留原 `id` 不变！）：
   - `celesteDefault`：
     - `name`: `'Celeste 默认 · Apple Music 风格'`
     - `subtitle`: `'Apple Music 风格 · 经典沉浸双栏'`
     - `nowPlayingStyle`: `'appleMusic'`
   - `crimsonImmersive`：
     - `name`: `'Apple Music 风格 · 绯红沉浸'`
     - `subtitle`: `'Apple Music 风格 · 绯红磨砂与浮动封面'`
     - `nowPlayingStyle`: `'appleMusic'`
   - `pureBlackHiFi`：
     - `name`: `'TIDAL 风格 · 纯黑 HiFi'`
     - `subtitle`: `'TIDAL 风格 · 大方封面底栏播控与左右歌词'`
     - `nowPlayingStyle`: `'tidal'`
     - `nowPlayingLyricsSide`: `'right'`
     - `nowPlayingBgStyle`: `'flatAccent'`（让 TIDAL 拥有参考图那样的深邃封面取色纯底）
   - `ultraBlackHalo`：
     - `name`: `'Samsung Music 风格 · 极黑光晕'`
     - `subtitle`: `'Samsung Music 风格 · 左侧歌词与右侧圆角封面'`
     - `nowPlayingStyle`: `'samsungMusic'`
     - `nowPlayingLyricsSide`: `'left'`
   - `stellarWaveform`：
     - `name`: `'Stellar Material 风格 · 星曜波形'`
     - `subtitle`: `'Stellar Material 风格 · 横屏波形与 M3 非对称大播控'`
     - `nowPlayingStyle`: `'stellarMaterial'`
     - `nowPlayingLyricsSide`: `'right'`
     - `seekBarStyle`: `'waveform'`
   - `emeraldContrast`：
     - `name`: `'Spotie 风格 · 翡翠高对比'`
     - `subtitle`: `'Spotie / Spotify 风格 · 亮绿歌名与方圆播放键'`
     - `nowPlayingStyle`: `'spotie'`
     - `nowPlayingLyricsSide`: `'right'`
   - `studioFrosted`：
     - `name`: `'Qobuz 风格 · 录音室磨砂'`
     - `subtitle`: `'Qobuz 风格 · 深灰磨砂与居中大号歌词'`
     - `nowPlayingStyle`: `'custom'`
   - `deepSeaCapsule`：
     - `name`: `'Symphi 风格 · 深海双胶囊'`
     - `subtitle`: `'Symphi 风格 · AMOLED 纯黑与双胶囊波浪进度'`
     - `nowPlayingStyle`: `'custom'`

---

### 模块 B：按截图精还原 5 大软件风格「正在播放」横屏界面
**文件**：`ui-flutter/lib/pages/now_playing_overlay.dart`

在 `NowPlayingOverlay.build` 中，根据 `prefs.nowPlayingStyle` 分发至对应专属布局（当宽度过窄 `< 680px` 时自动优雅降级为不溢出的紧凑单列，确保多尺寸窗口测试零溢出！）：

1. **`'tidal'` — TIDAL 风格（严格还原参考图 1）**：
   - **背景**：基于封面动态取色的深邃饱满纯色/柔和渐变底（`Color.lerp(fill, const Color(0xFF0A1418), 0.35)`），整洁大气。
   - **顶栏**：右侧放极简半透明文字切换键：`歌词（左 / 右 / 关）`（点击可直接在「隐藏 / 左侧 / 右侧」之间切换并即时写入 `UiProfileController.instance.patch({'nowPlayingLyricsSide': ...})`）、`播放队列`、`收起 ▼`。
   - **中部主舞台**：
     - 当 `nowPlayingLyricsSide == 'hidden'` 时：正中央超大清晰方正专辑封面（圆角 `4px` + 精致柔和投影 `BoxShadow(blurRadius: 36, offset: Offset(0, 14))`）。
     - 当 `nowPlayingLyricsSide == 'left'` 或 `'right'` 时：横向双栏（封面 52% + 实时滚动歌词 48%），歌词可精准显示在左侧或右侧！
   - **底部全宽极简播控坞**（高度约 84px，半透明渐变托底）：
     - 左侧（flex 3）：歌名（粗体白字）+ 歌手 + 红心按钮 + 更多按钮；
     - 中央（flex 5）：上方 5 键居中（随机 / 上一曲 / 白色干练播放暂停键 / 下一曲 / 循环），下方极细横向进度条（左侧 `0:02`、右侧 `0:30`）；
     - 右侧（flex 3）：队列按钮 + 音量按钮/滑块 + 右下角黑色/玻璃胶囊标签（显示实时音质如 `FLAC 24/96kHz` 或 `Hi-Res`，点击可展开音频信息）。

2. **`'samsungMusic'` — Samsung Music 风格（严格还原参考图 2，左侧列表改为歌词区）**：
   - **背景**：深黑偏蓝绿封面弥散暗光晕（Samsung Music 标志性暗夜质感）。
   - **顶栏**：左上 `▼` 收起；右上极简图标栏（歌词位置左右切换图标 / 音量 / 音效均衡器 DSP / 更多）。
   - **主体横屏双栏**（默认 `nowPlayingLyricsSide == 'left'`，也可一键切到右侧，与 TIDAL 一致支持左右互换）：
     - **歌词栏（flex 46）**：替换原截图的播放列表区域，顶部极简小标题 `歌词 · 实时同步` + 切换位置按钮，下方大面积沉浸式实时滚动歌词（点击任意歌词行可直接 seek 跳转）。
     - **封面与播控栏（flex 54）**：
       - 上方居中大圆角方封面（`borderRadius: 20`，柔和阴影）；
       - 封面正下方居中大号白色歌名 + 次级灰色歌手名；
       - 3 枚等距线性操作键（队列图标、红心图标、`+`/DSP 图标）；
       - 细线带白色圆点滑块的进度条，下方左右对齐已播时间 `0:01` 与总时长 `2:52`；
       - 底部 5 键经典等距线性播控（随机 / 上一曲 / 纯白三角播放或双竖暂停 / 下一曲 / 循环）。

3. **`'stellarMaterial'` — Stellar Material 风格（严格按参考图 3 & 4 做成横屏双栏！）**：
   - **背景**：高饱和单色系 Material You 封面取色底（`Color.lerp(fill, const Color(0xFF1A0D12), 0.22)`，随封面动态变酒红/暖陶土/深蓝等）。
   - **主体横屏双栏**（左右留白舒适，宽度 `< 720` 时自动单列）：
     - **左栏（flex 45）**：大号圆角专辑封面（`borderRadius: 22`），封面四角叠加半透明极简小图标（左上收起 `▼`、右上投屏/音质详情、左下歌词切换按钮，点击即可在左栏或切出右侧查看歌词）。
     - **右栏（flex 55，垂直居中）**：
       1. 居中深色圆角胶囊徽章：`✦ LOSSLESS ✦` 或动态音质（如 `FLAC ✦ 24/44.1 kHz`）；
       2. 左对齐标题区：歌名外带一层极浅同色系半透明圆角胶囊底色 + 右侧静态/微动小频谱图标，下方歌手名与专辑名；
       3. **标志性粗柱状音频波形进度条**：使用 `CelesteSeekBar` 强制 `styleOverride: 'waveform'`（柱状高对比波形，下方左右显示 `02:43` 与 `04:26`）；
       4. 6 键极简功能行（队列、歌词切换、即兴混播/星光、红心、音效 DSP、更多）；
       5. **标志性 Material 3 非对称大播控行**：左侧小圆循环图标 + 中号圆形浅底 `<<` 上一曲 + 略大圆形浅底 `>>` 下一曲 + **最右侧大号圆角方形（`borderRadius: 20`，宽 78×高 68）高对比浅底黑/深色符号播放暂停键**！
     - 当用户点击歌词按钮打开歌词时，右栏或左栏丝滑切换显示同步歌词（不破坏横屏大骨架）。

4. **`'spotie'` — Spotie 风格（按参考图 5 做成优雅横屏）**：
   - **背景**：深海蓝/封面主色纵向深邃渐变（顶部偏亮封面色 → 底部深暗夜色）。
   - **主体横屏双栏**：
     - **左栏（flex 44）**：圆角专辑封面（`borderRadius: 14`），上方极简收起键与音频信息提示。
     - **右栏（flex 56）**：
       - 若开启歌词显示，支持在右栏顶部切换「控制视图 / 歌词视图」或宽屏三栏展示；
       - 细线带小圆点进度条，下方左 `00:03`、中居中微透明胶囊（显示音质/格式如 `FLAC · 44.1kHz`）、右 `02:54`；
       - 5 键播控行：随机 / 上一曲 / **中央标志性圆角方形（`borderRadius: 14`，56×56）主题色播放暂停键** / 下一曲 / 循环；
       - 下方信息区：左对齐**亮翡翠绿/主题强调色粗体歌名** + 白色歌手名，右侧红心与更多按钮；
       - 底部居中微透明胶囊：`本地设备 · Spotie`（点击打开音频链路/设备设置）。

5. **`'appleMusic'` 与 `'custom'`**：
   - `'appleMusic'`：保持我们原本默认的经典双栏沉浸界面（即现有的 `_buildLeftDiscOrLyrics` + `_buildRightControlColumn`），稳定、耐看且与旧版默认 100% 一致。
   - `'custom'`：继续走原有的 `nowPlayingPaneLayout` + 8 积木拖拽自由组合逻辑，保留全部自定义能力。

---

### 模块 C：彻底修复艺术家头像「圆里套小方块」穿帮 Bug + 头像形状可自定义
**文件**：
- `ui-flutter/lib/widgets/artwork_generator.dart`
- `ui-flutter/lib/pages/library_pages.dart`
- `ui-flutter/lib/pages/home_page.dart`
- `ui-flutter/lib/pages/search_settings_pages.dart`（如有艺术家头像）

**已查明的 100% 根因**（见用户截图 6）：
1. `GeneratedArtwork` 的 `minimalMono` 分支对单图加了 `Padding(padding: EdgeInsets.all(24))` + `tile(0)`（带 `borderRadius: 8` 的小方块），而 `uappElevated` 也在底图上叠了内缩 76% 的小方块，套进 `ProfileArtwork` 的 `ClipOval` 后，就变成了「蓝色/灰色大圆圈里浮着一个小方块封面」的穿帮效果！
2. `ProfileArtwork` 硬编码了 `ClipOval`，不支持用户自定义头像形状。

**根治方案**：
1. 在 `artwork_generator.dart` 中新增公共裁切辅助函数/组件 `clipArtistAvatar({required Widget child, required String shape})`（或 `ArtistAvatarFrame`）：
   - 利用 `LayoutBuilder` 获取实际边长 `side = math.min(c.maxWidth, c.maxHeight)`：
     - `'circle'`：`ClipOval(child: child)`
     - `'roundedSquare'`：`ClipRRect(borderRadius: BorderRadius.circular(side * 0.18), child: child)`
     - `'squircle'`：`ClipPath(clipper: ShapeBorderClipper(shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(side * 0.44))), child: child)`
     - `'square'`：`ClipRRect(borderRadius: BorderRadius.circular(4), child: child)`
2. **修复 `ProfileArtwork` 对艺术家头像（`circle == true` 或 `artworkId.startsWith('artist:')`）的渲染**：
   - 当存在自定义图片覆盖（`data != null && data['source'] != 'generated'`）时：`CustomArtworkImage(data: data)` 铺满。
   - 当没有强制生成拼图样式覆盖、且 `trackIds` 非空时：**直接用首张有效封面 `CoverImage(client: client, trackId: firstValidId, palette: palette, radius: 0)` 以 `SizedBox.expand` 铺满整个头像框**（绝不加 `Padding(all: 24)`、绝不套内缩悬浮小方块！）；如果 `CoverImage` 没有加载到图片，确保它的占位底色也是 100% 铺满整个头像区域，无内嵌方框。
   - 如果 `trackIds` 全部为空：渲染满幅优雅渐变背景 + 居中首字母/人像图标（无任何内部小方框）。
   - 外层统一通过 `clipArtistAvatar(shape: p.artistAvatarShape, child: ...)` 裁切！这样全 App 所有用到 `ProfileArtwork(..., circle: true)` 的地方（首页随机艺术家、库内专辑艺术家网格、艺术家详情页头图等）全部**一步到位修复穿帮 + 自动响应头像形状设置**！

---

### 模块 D：在「界面自定义中心」新增对应可视化控制项
**文件**：`ui-flutter/lib/pages/interface_customizer_page.dart`

1. **在「主题与预设」区**：
   - 预设卡片清晰展示对应软件风格名称与副标题（如 `TIDAL 风格`、`Samsung Music 风格`、`Stellar Material 风格`、`Apple Music 风格`、`Spotie 风格`、`Qobuz 风格`、`Symphi 风格`）。
2. **在「正在播放页」定制区**：
   - 新增「正在播放页面风格」选择器：`Apple Music 风格` / `TIDAL 风格` / `Samsung Music 风格` / `Stellar Material 风格` / `Spotie 风格` / `自由积木`。
   - 新增「歌词显示位置（TIDAL / Samsung 等双栏风格）」选择器：`右侧` / `左侧` / `隐藏（大封面）`。
3. **在「布局与导航 / 卡片与头像」区**：
   - 新增「艺术家头像形状」选择器：`圆形` / `圆角方形` / `超椭圆` / `方形`（实时生效，无需重启）。

---

## 2. 测试覆盖要求

新增轻量单测文件 `ui-flutter/test/pack10_presets_nowplaying_avatar_test.dart`（**仅编写文件，绝对不要在沙箱内运行 `flutter test`**），覆盖：
1. `UiProfile` 新字段（`nowPlayingStyle` / `nowPlayingLyricsSide` / `artistAvatarShape`）默认值、JSON 往返与预设映射正确（7 套内置预设均含明确软件风格标注且 ID 保持不变）。
2. `NowPlayingOverlay` 在 5 种软件风格（`tidal` 左/右/隐藏歌词、`samsungMusic` 左/右歌词、`stellarMaterial` 横屏、`spotie` 横屏、`appleMusic` 默认）下在宽屏（1280×800）与较窄屏（800×640）渲染零异常、零溢出。
3. `ProfileArtwork` 在 4 种艺术家头像形状（`circle` / `roundedSquare` / `squircle` / `square`）下均正常渲染，且不再出现 `Padding(EdgeInsets.all(24))` 内嵌小方块穿帮。

---

## 3. 交付汇报格式
完成后请简明列出：
1. 修改/新增的所有文件路径与关键改动摘要；
2. 静态自检结论（确认 import、括号配平、类型匹配无误，未运行 `flutter test`，未执行 `git commit`，未改动无关文件）。
