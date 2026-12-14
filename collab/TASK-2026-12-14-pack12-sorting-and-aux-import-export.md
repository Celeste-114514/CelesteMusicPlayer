# TASK: Pack 12 — 全域详尽排序系统（支持记忆持久化与直选菜单）+ 零散窗口样式制作与独立/整包导入导出

> **架构师（L1）**：Antigravity
> **执行者（L2）**：DeepSeek `deepseek-flash`（Flash 4.1 1214）
> **验收者（L1）**：Antigravity（在宿主执行 `dotnet build`、`NativeDesktopPopupRegression`、`flutter.bat test`、`flutter.bat build windows --release` 与 `dist` 同步）

---

## 0. 执行硬规矩

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（`dart format --output=none`、import/类型核对）即可立即汇报结束。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，严禁触碰无关 agent 的文件。
3. **100% 保持向后兼容**：现有 `SymfoniumSortBar` 调用签名、`DesktopMaterial.ReadFromMessage`、`UiProfile` 旧 JSON 全部向后兼容，`NativeDesktopPopupRegression` 桩文件不得编译报错。

---

## 1. 模块 A：全域详尽排序系统（含直选下拉菜单与排序记忆）

### A1. 新增统一排序模型与直选菜单组件
**文件**：
- `ui-flutter/lib/widgets/symfonium_widgets.dart`
- `ui-flutter/lib/models/ui_profile.dart`

1. 在 `symfonium_widgets.dart` 中新增：
   ```dart
   class SortOption {
     final String id;
     final String label;
     final IconData? icon;
     const SortOption(this.id, this.label, {this.icon});
   }
   ```
   - 扩展 `SymfoniumSortBar`（保持所有原有参数不变，新增可选参数）：
     - `final List<SortOption>? sortOptions;`
     - `final String? activeSortId;`
     - `final ValueChanged<String>? onSelectSort;`
   - 当 `sortOptions != null && sortOptions!.isNotEmpty && onSelectSort != null` 时：
     - 左侧排序字段标签升级为直观的 `PopupMenuButton<String>`（点击弹出带当前勾选图标的完整排序维度菜单，直接点选即可切换，不再需要盲按循环！），旁边保留独立的升序/降序切换按钮（点击即翻转 `↑ / ↓`，带 tooltip「切换升序/降序」）。
     - 若未传 `sortOptions`，保持原有 `onToggleSort` + `onSwitchSortField` 行为 100% 不变。
2. 在 `UiProfile` 中新增排序偏好持久化字段 `sortPreferences`：
   - 类型：`Map<String, dynamic>`（默认 `{}`），格式如 `{'albums': {'field': 'year', 'asc': false}}`；
   - 纳入 `fromJson`（容错校验：只保留合法 map 项）、`toJson`、`toExportJson`；
   - 在 `UiProfileController` 中提供便捷方法：
     - `({String field, bool asc}) getSort(String scope, String defaultField, {bool defaultAsc = true})`
     - `void setSort(String scope, String field, bool asc)`（写入 `patch({'sortPreferences': ...})` 自动持久化到磁盘！）。

### A2. 在全曲库 7 大页面接入详尽排序
**文件**：
- `ui-flutter/lib/pages/library_pages.dart`
- `ui-flutter/lib/pages/search_settings_pages.dart`

统一编写干净的自然/大小写无关比较辅助函数（保证次级排序键稳定，且年份/音质/时长等数值排序把 0 放末尾或按合理顺序排列，随机排序用固定种子或点击刷新种子不抖动）：

1. **`AlbumsGridPage`（scope: `'albums'`）** — 7 种排序维度：
   - `name`（专辑名称）、`artist`（专辑艺术家）、`year`（发行年份）、`trackCount`（曲目数量）、`duration`（总时长）、`quality`（音质规格：按首曲 `bits * sampleRate` 或码率）、`random`（随机排序）。
2. **`ArtistsGridPage`（scope: `'artists'`）** — 5 种排序维度：
   - `name`（艺术家名称）、`albumCount`（专辑数量）、`trackCount`（曲目数量）、`duration`（总时长）、`random`（随机排序）。
3. **`TracksListPage`（scope: `'tracks'`）** — 9 种排序维度：
   - `title`（曲目标题）、`artist`（艺术家）、`album`（专辑）、`trackNumber`（曲目号）、`year`（发行年份）、`duration`（时长）、`quality`（音质规格：位深×采样率优先）、`codec`（音频格式：DSD/FLAC/ALAC 等）、`favorite`（喜欢优先）。
4. **`AlbumDetailPage`（scope: `'albumDetail'`）** — 5 种排序维度：
   - 升级为 `StatefulWidget`（保持所有构造函数参数 100% 不变！）；
   - 在曲目列表上方增加紧凑的 `SymfoniumSortBar`（默认 `trackNumber` 升序）：`trackNumber`（曲目号）、`title`（曲目标题）、`artist`（艺术家）、`duration`（时长）、`favorite`（喜欢优先）；
   - 保留 Pack 11 的单列 `CustomScrollView`（Key `album-detail-scroll`）与底部 `album-detail-bottom-spacer` 留白！
5. **`ArtistDetailPage`（scope: `'artistDetailAlbums'` & `'artistDetailTracks'`）**：
   - 升级为 `StatefulWidget`（保持所有构造函数参数 100% 不变！）；
   - 「专辑」区块标题右侧增加紧凑排序切换：`year`（发行年份）、`name`（专辑名称）、`trackCount`（曲目数）、`duration`（总时长）；
   - 「曲目」区块上方增加紧凑 `SymfoniumSortBar`：`default`（专辑+曲目号）、`title`（曲目标题）、`year`（发行年份）、`duration`（时长）、`quality`（音质规格）、`favorite`（喜欢优先）。
6. **`GenresGridPage`（scope: `'genres'`）** — 4 种排序维度：
   - `name`（流派名称）、`trackCount`（曲目数量）、`albumCount`（专辑数量）、`duration`（总时长）。
7. **`SymfoniumSearchPage`（scope: `'search'`）**（`search_settings_pages.dart`）：
   - 当存在搜索结果时，在曲目结果区顶部提供紧凑排序选项：`relevance`（默认相关度）、`title`（标题）、`artist`（艺术家）、`album`（专辑）、`year`（年份）、`duration`（时长）、`quality`（音质规格）。

---

## 2. 模块 B：零散窗口样式精细制作 + 独立/整包导入导出系统

### B1. 扩充 `UiProfile` 零散窗口样式字段与导入导出协议
**文件**：`ui-flutter/lib/models/ui_profile.dart`

1. 在 `UiProfile` 默认值与校验中保留既有 4 项零散窗口字段，并新增 7 项精细化字段（共 11 项，全部包含在 `UiProfile.auxWindowKeys` 常量列表中）：
   - 既有：`auxSurfaceMaterial` (`'follow' | 'solid' | 'frosted' | 'liquidGlass'`)、`auxOpacity` (`65..100`)、`auxFontScale` (`85..125`)、`auxAmbientCoverTint` (`bool`)
   - 新增：
     - `auxCornerRadius`: `double`，范围 `4..24`，默认 `14`（零散窗口独立圆角半径）
     - `auxSeekBarStyle`: `String`，可选 `['follow', 'basic', 'thickCapsule', 'wave', 'waveform']`，默认 `'follow'`
     - `auxCoverRadiusPercent`: `double`，范围 `0..50`，默认 `14`（零散窗口封面圆角百分比，50 为圆形）
     - `auxGlassHighlight`: `double`，范围 `0..100`，默认 `75`（零散窗口玻璃高光描边强度）
     - `auxAccentFollowCover`: `bool`，默认 `true`（零散窗口强调色跟随封面动态取色）
     - `auxTaskbarStyle`: `String`，可选 `['compact', 'capsule', 'minimal']`，默认 `'compact'`（任务栏播放器风格）
     - `auxTrayShowCover`: `bool`，默认 `true`（托盘右键菜单顶部显示封面播放卡片）
   - 提供解析 getter：`resolvedAuxSeekBarStyle => auxSeekBarStyle == 'follow' ? seekBarStyle : auxSeekBarStyle`。
2. **独立与整包导入导出**：
   - `toExportJson({String name = 'Celeste'})`：已有 `..._data` 会自动包含全部 11 项零散窗口字段，同时额外写入 `'auxStyle': toAuxJson()` 字段以便阅读与兼容。
   - 新增 `Map<String, dynamic> toAuxJson()`：仅提取 `auxWindowKeys` 中的 11 个字段。
   - 新增 `String toAuxExportJson({String name = 'Celeste 零散窗口样式'})`：
     ```json
     {
       "format": "celeste-aux-style",
       "version": 1,
       "name": "Celeste 零散窗口样式",
       "auxStyle": { ...11 项零散窗口样式... }
     }
     ```
   - 在 `UiProfileController.importFromJson(String raw)` 中增加对 `format == 'celeste-aux-style'` 的支持：
     - 校验 `version == 1` 且 `root['auxStyle'] is Map`；
     - 仅抽取属于 `UiProfile.auxWindowKeys` 的字段并 `patch(...)` 到当前 `profile`（**完全保留用户的主界面主题、配色、布局、播放页风格等不动！**）；
     - 返回友好提示：`'已导入零散窗口样式（更新了 N 项设置，主界面外观保持不变）'`。
   - 新增 `static const Map<String, Map<String, dynamic>> auxWindowPresets`（3 套一键预设）：
     - `'liquidGlass'`: 液态玻璃通透（`auxSurfaceMaterial: 'liquidGlass'`, `auxOpacity: 90`, `auxCornerRadius: 16`, `auxGlassHighlight: 85`, `auxAmbientCoverTint: true`, `auxTaskbarStyle: 'capsule'`）
     - `'frostedStudio'`: 磨砂极简（`auxSurfaceMaterial: 'frosted'`, `auxOpacity: 94`, `auxCornerRadius: 12`, `auxGlassHighlight: 55`, `auxAmbientCoverTint: true`, `auxTaskbarStyle: 'compact'`）
     - `'pureSolid'`: 纯色 Hi-Fi（`auxSurfaceMaterial: 'solid'`, `auxOpacity: 100`, `auxCornerRadius: 10`, `auxGlassHighlight: 25`, `auxAmbientCoverTint: false`, `auxTaskbarStyle: 'minimal'`）

### B2. 接线 C# 原生零散窗口（实时生效）
**文件**：
- `ui-flutter/lib/main.dart`（`_syncDesktopTheme`）
- `CelesteMusicPlayer/DesktopMaterial.cs`
- `CelesteMusicPlayer/TrayMenuWindow.cs`
- `CelesteMusicPlayer/TaskbarPlayerWindow.cs`

1. `main.dart` 的 `_syncDesktopTheme`：
   - 使用 `profile.auxCornerRadius` 作为 `cornerRadius`、`profile.resolvedAuxSeekBarStyle` 作为 `seekBarStyle`、`profile.auxCoverRadiusPercent` 作为 `coverRadiusPercent`、`profile.auxGlassHighlight` 作为 `glassHighlight`，并额外发送 `auxTrayShowCover`、`auxTaskbarStyle`、`auxAccentFollowCover`（全部纳入 `_sentDesktopThemeKey` 防抖缓存键）。
2. `DesktopMaterial.cs`：
   - 在 `DesktopMaterial` record 末尾新增带默认值的可选参数：`bool AuxTrayShowCover = true, string AuxTaskbarStyle = "compact"`（100% 向后兼容！），在 `ReadFromMessage` 中安全读取。
3. `TrayMenuWindow.cs`：
   - 当 `DesktopMaterial.Current.AuxTrayShowCover == false` 时，在 `PaintMaterial` 与布局高度计算中支持紧凑隐藏顶部封面卡，只显示精致操作列表；为 `true` 时保持现有封面卡片布局。
4. `TaskbarPlayerWindow.cs`：
   - 根据 `DesktopMaterial.Current.AuxTaskbarStyle`（`capsule` 绘制圆角胶囊边框、`minimal` 极简无外框、`compact` 保持默认紧凑条）微调任务栏播放条的圆角与描边样式。

### B3. 升级「界面自定义中心」零散窗口制作工坊与导入导出 UI
**文件**：`ui-flutter/lib/pages/interface_customizer_page.dart`

- 在「零散窗口与托盘皮肤」卡片中升级展示：
  1. 3 套一键零散窗口预设快捷按钮（`液态玻璃通透` / `磨砂极简` / `纯色 Hi-Fi`）；
  2. 完整精细控件：材质、封面氛围渐层、强调色跟随封面、托盘显示封面卡、任务栏风格（`紧凑` / `胶囊` / `极简`）、独立进度条样式（`跟随主界面` / `极简细线` / `粗胶囊` / `律动波浪` / `音频波形`）、不透明度 %、字号 %、独立圆角、封面圆角 %、玻璃高光 %；
  3. **专属导入导出按钮条**：
     - `导出零散窗口样式`（复制到剪贴板）
     - `保存零散窗口 JSON`（弹出原生保存文件对话框，默认文件名 `celeste-aux-style.json`）
     - `导入零散窗口 JSON`（支持粘贴剪贴板或选择 `.json` 文件导入，仅更新零散窗口样式，不影响主界面！）
  4. 清晰小字提示：「顶部『导出方案 / 导入方案』也会自动包含全部零散窗口样式」。

---

## 3. 测试覆盖要求

新增单测文件 `ui-flutter/test/pack12_sorting_and_aux_import_export_test.dart`（**仅编写文件，绝对不要在沙箱内运行 `flutter test`**），覆盖：
1. `UiProfile` 排序偏好持久化（`getSort` / `setSort`）与 `toJson`/`fromJson` 往返无损。
2. `UiProfile` 11 项零散窗口样式字段校验、默认值、`toAuxExportJson()` 独立导出、`importFromJson()` 导入 `celeste-aux-style` 时**仅更新零散窗口样式且不覆盖主界面主题/布局**，以及 `toExportJson()` 整包导出包含全部零散窗口字段。
3. `SymfoniumSortBar` 传入 `sortOptions` 时可弹出直选菜单并回调 `onSelectSort` 与 `onToggleSort`。
4. `AlbumsGridPage` / `TracksListPage` / `AlbumDetailPage` / `ArtistDetailPage` 切换不同排序维度（年份/曲目数/时长/音质等）排序顺序正确且渲染零溢出。
5. `InterfaceCustomizerPage` 零散窗口卡片包含新增控制项、3 套预设按钮与独立导出/导入按钮。

---

## 4. 交付汇报格式
完成后请简明列出：
1. 修改/新增的所有文件路径与关键改动摘要；
2. 静态检查结果（`dart format --output=none`、C# 语法核对、未运行 `flutter test`、未执行 `git commit`）。
