# TASK: Pack 11 — 6 项精准修复：专辑艺术家聚合与头像兜底 + 底部滚动留白 + 播放页完全不透明与封面取色统一顶条 + Qobuz 专属风格（删除自由积木）+ 还原专辑详情页

> **架构师（L1）**：Antigravity（已全部定位根因）
> **执行者（L2）**：DeepSeek `deepseek-flash`（Flash 4.1 1214）
> **验收者（L1）**：Antigravity（在宿主执行 `flutter.bat test`、`flutter.bat build windows --release` 与 `dist` 同步）

---

## 0. 执行硬规矩

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（`dart format --output=none`、import/类型核对）即可立即汇报结束。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，严禁触碰无关 agent 的文件。

---

## 1. 六大修复项精确方案

### 修复 1：专辑艺术家聚合泄漏单曲艺术家 + 无头像显示单字 Bug
**文件**：
- `ui-flutter/lib/main.dart`
- `ui-flutter/lib/pages/library_pages.dart`
- `ui-flutter/lib/pages/home_page.dart`

**根因**：
1. 在 `main.dart:486-532` 中：
   - 专辑聚合只取 `list.first.displayArtist`，而 `albumArtists` 直接按每首歌的 `t.displayArtist` 分组，导致同一专辑里只要有单曲没写 `albumArtist` 或写了合作歌手（如 `平田志穂子, アトラスサウンド...`、`菅野よう子 & SEATBELTS`），就会泄漏成只有 1 首歌的「专辑艺术家」，且其 `albums` 列表为空（`[]`）！
2. 在 `library_pages.dart:743` / `907` / `home_page.dart:735` 中：
   - 传给 `ProfileArtwork` 的 `trackIds` 是 `artist.albums.map((a) => a.coverTrackId).toList()`，一旦 `artist.albums` 为空就变成空列表 `[]`，所以即使 `artist.tracks` 有封面也只能显示单个字（如「川」「平」「菅」）！

**精确修复**：
1. **在 `main.dart` 重构专辑与「专辑艺术家」聚合逻辑**：
   - 聚合每个 `AlbumGroup` 时，先统计该专辑内所有曲目非空 `t.albumArtist.trim()` 的频次，选出**出现次数最多的非空 `albumArtist`** 作为该专辑的规范专辑艺术家（`canonicalAlbumArtist`）；仅当整张专辑所有曲目的 `albumArtist` 全都为空时，才回退到曲目中最常出现的非空 `t.artist.trim()`（若仍全空则 `'未知艺术家'`）。
   - **聚合 `_albumArtists`（专辑艺术家分类）时，直接从 `albums` 聚合**（按每个 `AlbumGroup.artist` 归组，将该艺术家名下所有专辑以及这些专辑里的全部 `tracks` 合并进去！）。这样：
     - 同一张专辑下的不同合作单曲歌手（如 `feat.` / `A & B`）**绝不会**再拆出一堆单曲艺术家泄漏进「专辑艺术家」分类；
     - 每位专辑艺术家必然拥有至少 1 张真实专辑与有效 `coverTrackId`！
   - `_allArtists`（所有艺术家）仍可按 `t.artist` 聚合（给「艺术家」分类用），但确保每个 `ArtistGroup` 的 `albums` 至少包含其参与的专辑或 `coverTrackId` 指向其有封面的曲目。
2. **在 `library_pages.dart`（`ArtistsGridPage`、`ArtistDetailPage`）与 `home_page.dart` 中兜底 `trackIds`**：
   - 传给 `ProfileArtwork` 的 `trackIds` 改为优先取专辑封面，若不足或为空则自动补入 `artist.coverTrackId` 及 `artist.tracks.take(4).map((t) => t.id)`（去重、过滤空串），彻底杜绝有歌却显示单字头像的情况！

---

### 修复 2：页面滚动到最底部时被悬浮播放条遮挡截断
**文件**：
- `ui-flutter/lib/pages/library_pages.dart`
- `ui-flutter/lib/pages/home_page.dart`
- `ui-flutter/lib/pages/search_settings_pages.dart`
- `ui-flutter/lib/pages/interface_customizer_page.dart`
- `ui-flutter/lib/pages/folders_page.dart`（若未影响其他 agent 逻辑，仅给底部滚动留白加 `MediaQuery.paddingOf(context).bottom`）

**根因**：
`main.dart` 通过 `MediaQuery.padding.bottom` 注入了悬浮播放条高度（76px / 94px），但 Flutter 的 `GridView.builder` / `ListView.builder` 一旦传入显式 `padding: EdgeInsets.fromLTRB(20, 4, 20, 24)`，就会**完全忽略** `MediaQuery.padding.bottom`！`CustomScrollView` 结尾同样缺少底部安全留白！

**精确修复**：
- 在上述所有页面的滚动容器中，显式读取 `final bottomInset = MediaQuery.paddingOf(context).bottom;`：
  - `GridView.builder` / `ListView.builder` / `SingleChildScrollView`：底部 padding 全部加上 `+ bottomInset`（例如 `EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset)`）；
  - `CustomScrollView`（如 `HomePage`、`AlbumDetailPage`、`ArtistDetailPage`、`GenreDetailPage`、`SearchPage` 等）：在 `slivers` 列表末尾追加 `SliverToBoxAdapter(child: SizedBox(height: 16 + bottomInset))`！
- 这样滚动过程中封面依然可以丝滑地从半透明悬浮播放条背后穿过，而**拉到最底部时最后一行专辑/歌曲/设置项会完整露在播放条上方，绝不被遮挡！**

---

### 修复 3：播放详情页绝不透明 + 背景统一提取专辑封面颜色 + 收起按钮统一做成顶部居中白条
**文件**：
- `ui-flutter/lib/pages/now_playing_overlay.dart`
- `ui-flutter/lib/models/ui_profile.dart`

**根因**：
1. `_buildSamsungOverlay`（及其他风格）的背景使用了带 alpha 的径向渐变（`glow.withValues(alpha: 0.66)`）且底层未铺 100% 不透明实色层，导致背后的设置页/主界面透了出来！
2. 多个预设的 `dynamicNowPlayingColor` 未统一开启，且 `_buildSamsungOverlay` / `_buildTidalOverlay` 等混入了硬编码青绿底色（如 `0xFF1B7882` / `0xFA062026`），没有纯粹根据当前专辑封面取色（`widget.dynamicFill` / `widget.dynamicAccent`）动态生成背景！
3. 各风格的收起按钮位置不统一（有的在左上角 `▼`，有的在右上角 `▼`，有的在封面角标里）。

**精确修复**：
1. **绝对不透明底座**：
   - 在 `NowPlayingOverlay.build` 最外层（涵盖**全部**风格），将 `Material(color: ...)` 设为 100% 不透明底色（例如 `Color.lerp(coverFill, const Color(0xFF0A0C10), 0.78)!.withValues(alpha: 1.0)`），并在每种风格的背景底层都加一层 100% 不透明 `ColoredBox`，**保证任何风格、任何时刻都绝不会透出底下的主界面！**
2. **统一基于当前专辑封面动态取色**：
   - `NowPlayingOverlay` 始终优先使用当前专辑封面提取色 `coverFill = widget.dynamicFill ?? p.tonal`、`coverAccent = widget.dynamicAccent ?? p.accent` 来构造背景渐变/光晕（去掉 Samsung/TIDAL/Spotie/Stellar 里强行混入固定青绿/深蓝的硬编码偏色，让红封面呈现深红氛围、蓝封面呈现深蓝氛围、黄封面呈现深暖金氛围、黑白封面呈现深灰曜石氛围！）。
   - 同时让所有内置预设的 `dynamicNowPlayingColor` 默认开启为 `true`。
3. **统一顶部居中白条收起把手**：
   - 将顶部居中白条把手（`width: 44, height: 4, color: Colors.white.withValues(alpha: 0.78)`，支持点击收起与下拉手势收起）统一提升到 `NowPlayingOverlay` 所有风格共享的最顶部公共外壳中！
   - 移除各子风格（TIDAL / Samsung / Stellar / Spotie / Qobuz）里零散重复的左上/右上/封面角标 `▼` 收起按钮，界面更干净统一。

---

### 修复 4：重新打造专属 Qobuz 风格，彻底删除「自由积木（`custom`）」
**文件**：
- `ui-flutter/lib/models/ui_profile.dart`
- `ui-flutter/lib/pages/now_playing_overlay.dart`
- `ui-flutter/lib/pages/interface_customizer_page.dart`

**精确修复**：
1. **删除「自由积木」**：
   - 在 `ui_profile.dart` 的 `nowPlayingStyles` 常量中**移除 `'custom': '自由积木'`**，新增 **`'qobuz': 'Qobuz 风格'`**！
   - 新的 `nowPlayingStyles` 列表为 6 套纯粹的软件风格：
     - `'appleMusic': 'Apple Music 风格'`（默认）
     - `'tidal': 'TIDAL 风格'`
     - `'samsungMusic': 'Samsung Music 风格'`
     - `'stellarMaterial': 'Stellar Material 风格'`
     - `'spotie': 'Spotie 风格'`
     - `'qobuz': 'Qobuz 风格'`
   - 兼容旧存档 JSON：`fromJson` / 校验中如果读到旧的 `'custom'`，自动平滑映射到 `'qobuz'`（或 `'appleMusic'`），绝不崩溃！
   - `studioFrosted`（`Qobuz 风格 · 录音室磨砂`）与 `deepSeaCapsule`（`Symphi 风格 · 深海双胶囊`）分别设置 `nowPlayingStyle: 'qobuz'` 与 `nowPlayingStyle: 'appleMusic'`（或 `'qobuz'`），彻底去掉 `'custom'`。
   - 在 `interface_customizer_page.dart` 中移除「自由积木」选项（若存在旧的积木拖拽开关，保留不报错或隐藏对应 `'custom'` 入口，避免影响 `pack7` 现有测试——注意检查 `pack7_symfonium_5layer_test.dart` 中是否有查找积木拖拽的断言，若有，保留自定义中心里的积木重排卡片，仅从「正在播放页面风格」选择器中删除「自由积木」即可！）。
2. **精心打造专属 `'qobuz'`（Qobuz 桌面录音室风格）横屏播放页**（`now_playing_overlay.dart`）：
   - **背景**：基于当前专辑封面取色的深沉磨砂录音室暗底（100% 不透明，顶部带极柔和的封面漫反射光影，干净克制、Hi-Fi 杂志感）。
   - **主体横屏双栏**（顶部同样是统一居中白条收起把手）：
     - **左栏（flex 44）**：高质感方正低圆角封面（`borderRadius: 6`，细腻白边 `0.8px` + 深沉投影），封面下方紧跟 Qobuz 标志性**黑金/纯白 Hi-Res 编辑部徽章条**（如 `Hi-Res AUDIO` 小金标 + `FLAC · 24-bit / 96 kHz` 实时音频参数，点击可展开音频信息）。
     - **右栏（flex 56）**：
       - 顶部极简切换栏：`正在播放` / `歌词`（支持一键切到沉浸居中大号歌词，或左右并排显示）；
       - 编辑部排版曲目信息：大号纤细/优雅粗体歌名 + 歌手 + 专辑名（左对齐，克制精致）；
       - Qobuz 标志性极细高精度进度条（带左右精准等宽时间 `01:04` / `05:06`）；
       - 干练录音室播控行：随机 / 上一曲 / **细描边精致圆形播放暂停键（`roundedOutline` / 经典白环黑底或纯白键）** / 下一曲 / 循环；
       - 底部精致功能栏：红心收藏、播放队列、音效 DSP、音量滑块。

---

### 修复 5：把专辑详情页 `AlbumDetailPage` 改回原本的单列通栏布局
**文件**：`ui-flutter/lib/pages/library_pages.dart`

**根因**：
`library_pages.dart:580-588` 在 `box.maxWidth >= 960` 时强行把 `AlbumDetailPage` 拆成了左右两栏 `Row`，导致左侧顶部孤零零挂着一块封面横幅、下方全是巨大黑色空白！

**精确修复**：
- 删除 `AlbumDetailPage.build` 末尾的 `LayoutBuilder` 强行双栏分屏逻辑（第 580-588 行），直接还原为原本干净清爽的单列通栏 `CustomScrollView(slivers: slivers)`（并在末尾加上 `SliverToBoxAdapter(child: SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom))` 防止底栏遮挡最后几首歌）！

---

## 2. 测试更新与新增

1. 检查并更新 `ui-flutter/test/pack10_presets_nowplaying_avatar_test.dart`（如有断言 `'custom'` 的地方同步更新为 `'qobuz'`）。
2. 新增 `ui-flutter/test/pack11_fixes_qobuz_album_restore_test.dart`（**仅编写文件，绝不在沙箱内运行 `flutter test`**），覆盖：
   - `nowPlayingStyles` 包含 `'qobuz'` 且不再包含 `'custom'`；旧 JSON `'custom'` 自动兼容映射；
   - `NowPlayingOverlay` 在 `'qobuz'` 及其他 5 种风格下均有顶部居中白条收起把手、背景完全不透明、宽/窄屏渲染零溢出；
   - `AlbumDetailPage` 在宽屏（1280×800）下为单列 `CustomScrollView`（不再被拆成左空右列表的 `Row`），且响应 `MediaQuery.padding.bottom`。

---

## 3. 交付汇报格式
完成后请简明列出：
1. 修改/新增文件清单与改动摘要；
2. 静态检查结果（确认 `dart format --output=none` 通过、无未定义符号、未运行 `flutter test`、未执行 `git commit`）。
