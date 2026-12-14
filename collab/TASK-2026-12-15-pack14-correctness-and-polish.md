# TASK: Pack 14 — 正确性与收口版（后端专辑分组与碟号/收藏同步 + 搜索页真实筛选与分页 + 队列分页与编辑 + 播放顺序真值源 + 亮色底栏可读性 + 清理占位与假数据）

> **架构师（L1）**：Antigravity
> **执行者（L2）**：`qwen4-max`（`model_reasoning_effort="high"`）
> **验收者（L1）**：Antigravity（在宿主执行 `dotnet build`、`TagEditTests`、`EqRegression`、`NativeDesktopPopupRegression`、`flutter.bat test`、`flutter.bat build windows --release` 与 `dist` 同步）

---

## 0. 执行硬规矩

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（`dart format --output=none`、import/类型核对、C# 语法核对）即可立即结束汇报。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，严禁触碰无关 agent 的文件。
3. **产品拍板约束**：
   - DSP 全盘采用 **FluidEQ**（旧 12 模块 DSP 代码保留在仓库内不删，但不在 UI 暴露）；
   - DSD 缓存设置确认无用，不再在设置搜索中暴露；
   - 保持现有 Pack 2–13 全部 96 个测试与 C# 回归测试 100% 兼容！

---

## 1. 六大正确性与收口任务精确方案

### 任务 1：专辑分组改用后端真实分组 + 补齐碟号与收藏状态
**文件**：
- `CelesteMusicPlayer/CelestePipeBridgeServer.cs`
- `ui-flutter/lib/models/library_models.dart`
- `ui-flutter/lib/main.dart`

1. **C# 桥接补齐字段（`CelestePipeBridgeServer.cs` `BuildLibraryPayloadAsync`）**：
   - 先核对 `PlaylistItem` 上的碟号属性（如 `Disc` / `DiscNumber`，若 `PlaylistItem` 存在碟号属性则直接读取，否则在 `UnifiedMetadataCache` / `PlaylistItem` 查真实字段名，找不到则传 `0`），在 `trackDtos[i]` 中新增：
     - `discNumber = ...`（整型，默认 `0`）
     - `isFavorite = ...`（调用与主程序一致的收藏查询，先查 `TrackStatsStore` 或 `_owner` 上现有的收藏集合查询方法，批量查询一次避免逐首查盘！）
2. **Flutter `TrackItem`（`library_models.dart`）**：
   - 新增 `final int discNumber;`（默认 `0`，`fromJson` 读取 `j['discNumber'] ?? j['disc'] ?? 0`）；
   - 保持 `isFavorite` 从 `j['isFavorite'] == true || j['favorite'] == true` 读取。
3. **Flutter 专辑分组与多碟排序（`main.dart`）**：
   - 优先消费后台 `library` 返回的 `albums` 数组（`WebAlbumEntry`：含 `id`/`name`/`artist`/`year`/`trackIds`/`coverTrackId` 等真实分组，先核对 `WebLibraryService.cs` 序列化出来的精确 JSON 字段名！）：
     - 通过 `trackById` 映射把每个后台 `WebAlbumEntry` 还原为 `AlbumGroup`（同名不同艺术家、多来源专辑不会再被错误合并！）；
     - 曲目按 **`(discNumber, trackNumber, title)`** 顺序排列，彻底解决多碟套装曲目交错问题；
     - 年份取该专辑中首个非零年份（或众数年份），封面优先取首个有有效 ID 的曲目；
   - 当模拟后台/单测未返回 `albums` 数组时，回退到本地分组：**按 `(album.trim().toLowerCase(), canonicalArtist)` 复合键分组**（绝不再只按 `album` 合并不同艺术家的同名专辑！），曲目同样按 `(discNumber, trackNumber)` 排序。
   - **修复首页随机种子**：将 `main.dart` 里写死的 `Random(42)` 改为会话级动态种子（如 `Random()`，仅在刷新曲库时生成一次并缓存到状态字段，避免页面重绘抖动同时每次启动都能看到新的随机推荐！）。

---

### 任务 2：搜索页补齐真实流派/歌单/所有艺术家/收藏筛选 + 突破结果截断
**文件**：
- `ui-flutter/lib/pages/search_settings_pages.dart`
- `ui-flutter/lib/main.dart`

1. 在 `SymfoniumSearchPage` 中新增可选参数（带默认空列表，保持向后兼容不破坏现有测试！）：
   - `final List<ArtistGroup> allArtists;`（默认 `const []`，由 `main.dart` 传入真实的 `_allArtists`）
   - `final List<GenreGroup> genres;`（默认 `const []`，由 `main.dart` 传入 `_genres`）
   - `final ValueChanged<GenreGroup>? onOpenGenre;`
2. 修复全部假筛选：
   - 勾选 `albumArtists` 时查 `widget.artists`；勾选 `allArtists` 时查 `widget.allArtists.isNotEmpty ? widget.allArtists : widget.artists`（两者都选时按名称去重合并）；
   - 勾选 `genres` 时真实过滤 `widget.genres` 并展示流派结果芯片/卡片（点击可调用 `onOpenGenre` 跳转流派详情）；
   - 勾选 `playlists` 时提示或展示匹配的歌单（若搜索页无歌单列表，则在芯片栏移除虚假无结果的「播放列表」筛选芯片，避免用户点了永远无结果）；
   - `_favoritesOnly`（仅喜爱）：依赖任务 1 同步的真实 `t.isFavorite` 过滤曲目，同时过滤包含喜爱曲目的专辑与艺术家；
   - **突破 20 / 24 / 80 固定截断**：曲目已用 `SliverFixedExtentList` 懒加载，无需截断，直接展示全部匹配曲目并显示总数；艺术家与专辑横向区默认展示前 24 条，超出时在末尾显示「展开全部（共 N 项）」按钮可一键展开！

---

### 任务 3：队列抽屉支持 >200 首分页加载 + 移除单曲 + 清空队列
**文件**：
- `CelesteMusicPlayer/WebQueueService.cs`
- `ui-flutter/lib/pages/queue_drawer.dart`

1. **C# 后端 `WebQueueService.cs`**：
   - 在 `QueueSnapshot(JsonElement msg)` 中新增两个安全操作（保持 `get` / `play` / `move` 100% 不变）：
     - `operation == "remove"`：校验 `revision`、`index`、`trackId`，移除 `host.Queue.Items[index]`，正确调整 `host.Queue.Index`（移除当前曲之前索引减 1，移除当前曲则钳制到合法范围），调用 `host.RefreshQueueUi()` 与 `host.Queue.Touch()`，返回最新快照；
     - `operation == "clear"`：校验 `revision`，清空 `host.Queue.Items`，将 `host.Queue.Index = -1`，调用 `host.RefreshQueueUi()` 与 `host.Queue.Touch()`，返回空快照。
2. **Flutter `QueueDrawerPanel`（`queue_drawer.dart`）**：
   - **分页加载超过 200 首**：当 `_tracks.length < _total` 时，在列表末尾渲染「加载更多（已显示 X / 共 Y 首）」按钮（并支持滚到底部自动触发 `_loadMore()`），发送 `queue` 命令 `{'operation': 'get', 'offset': _tracks.length}` 追加合并到 `_tracks`（按 `revision` 防旧页串行）！
   - **移除单曲**：每行右侧增加悬浮/紧凑删除按钮（`Icons.close_rounded`，tooltip `'从队列移除'`），调用 `{'operation': 'remove', 'revision': _revision, 'index': row.index, 'trackId': row.id}` 并原地应用返回快照。
   - **清空队列**：抽屉顶栏增加「清空队列」图标按钮（`Icons.delete_sweep_outlined`，带确认或直接清空），调用 `{'operation': 'clear', 'revision': _revision}`。

---

### 任务 4：播放顺序以 C# 后台快照为唯一真值源（支持完整 5 种模式）
**文件**：
- `ui-flutter/lib/models/library_models.dart`
- `ui-flutter/lib/pages/now_playing_overlay.dart`
- `ui-flutter/lib/widgets/symfonium_widgets.dart`

1. **`LivePlaybackState`（`library_models.dart`）**：
   - 新增字段（带安全默认值，完全向后兼容）：
     - `final String playbackOrder;`（默认 `'Sequential'`，读取 `s['playbackOrder']`）
     - `final bool shuffle;`（默认 `false`，读取 `s['shuffle'] == true || playbackOrder == 'Random'`）
     - `final bool repeat;`（默认 `false`，读取 `s['repeat'] == true || playbackOrder == 'ListLoop' || playbackOrder == 'TrackLoop'`）
   - 在 `main.dart` 中更新音量等构造 `LivePlaybackState` 的地方，完整透传 `playbackOrder` / `shuffle` / `repeat` 不丢失！
2. **`NowPlayingOverlay`（`now_playing_overlay.dart`）**：
   - **彻底删掉假的本地 `_shuffleActive` / `_repeatActive` 状态**，改为直接从 `widget.playback.playbackOrder` / `shuffle` / `repeat` 派生！
   - 核对 C# `PlaybackOrder` 枚举值（`Sequential` / `ListLoop` / `TrackLoop` / `Random` / `SinglePlay`，先读 `PlaybackOrderResolver.cs` 确认精确名称！）：
     - 点击「随机」按钮：在 `Random` 与 `Sequential`（或上一次非随机模式）之间切换，发 `setPlaybackOrder`；
     - 点击「循环」按钮：在 `Sequential` → `ListLoop`（列表循环）→ `TrackLoop`（单曲循环，图标自动切换为 `Icons.repeat_one_rounded`！）→ `SinglePlay`（单曲播完停）之间循环，发 `setPlaybackOrder` 并 Toast 显示当前准确中文模式名！
   - 同样同步 `SymfoniumFloatingBar` 中的播放顺序按钮高亮状态。

---

### 任务 5：彻底修复亮色主题下底部播放条文字/图标看不清问题
**文件**：
- `ui-flutter/lib/theme/symfonium_theme.dart`
- `ui-flutter/lib/widgets/symfonium_widgets.dart`

1. 在 `SymfoniumPalette`（`symfonium_theme.dart`）中新增明确的前景色属性：
   - `final Color barFg;`（深色主题或深色底栏为 `Colors.white`，亮色主题浅色底栏为 `onBg`，即深灰黑文字！）
   - `final Color barFgMuted;`（`barFg.withValues(alpha: 0.68)`）
2. 在 `SymfoniumFloatingBar`（`symfonium_widgets.dart`）中：
   - 将所有硬编码的 `Colors.white`、`Colors.white70`、`Colors.white24`、`Colors.white.withValues(...)`（曲目标题、歌手时间、上下曲/收藏/队列/音量图标、滑块非激活轨道、音质徽章文字与细边框）**全部替换为 `p.barFg` / `p.barFgMuted` / `p.barFg.withValues(alpha: ...)`**！
   - 播放按钮圆底上的播放/暂停图标按 `accentColor.computeLuminance() > 0.55 ? Colors.black : Colors.white` 自动保证高对比度！

---

### 任务 6：清理残留占位菜单、幽灵设置索引与编造音质文案
**文件**：
- `ui-flutter/lib/widgets/album_context_menu.dart`
- `ui-flutter/lib/pages/settings_search_index.dart`
- `ui-flutter/lib/pages/now_playing_overlay.dart`
- `README.md`

1. **`album_context_menu.dart`**：移除只弹「暂不支持」的占位菜单项（「分析响度」「合并专辑」）。
2. **`settings_search_index.dart`**：核对 `items` 映射，移除已确认废弃的 DSD 缓存或页面上根本没有的幽灵搜索项，确保搜出来的每一项都能在设置页里实际调到。
3. **`now_playing_overlay.dart`**：
   - 当 `_audioInfo == null` 时，不再编造 `'Hi-Res'` 或 `'无损'`，统一返回 `'—'`（空态不显示虚假无损徽章，Stellar 徽章仅在有真实音频信息时展示或显示 `'CELESTE AUDIO'`）；
   - 当无真实波形数据时，若 `seekBarStyle == 'waveform'`，平滑降级为干净的细线/胶囊进度条或平直低幅基线，不再用 `Random` 编造虚假随机柱状波形！
4. **`README.md`**：在 DSP 特性介绍中明确标注当前 DSP 全盘采用 **FluidEQ**（原 12 模块旧 DSP 代码仅保留在仓库内供参考，不在新界面启用）。

---

## 2. 测试覆盖要求

新增 `ui-flutter/test/pack14_correctness_and_polish_test.dart`（**仅编写文件，绝不在沙箱内运行 `flutter test`**），覆盖：
1. **同名不同艺术家专辑 & 多碟排序**：`TrackItem.discNumber` 与 `isFavorite` 解析正确，不同艺术家的同名专辑不被合并，多碟专辑按 `(discNumber, trackNumber)` 排序。
2. **播放顺序真值源**：`LivePlaybackState.fromSnapshot` 正确解析 `playbackOrder` / `shuffle` / `repeat`，`NowPlayingOverlay` 展示真实 `TrackLoop`（`repeat_one` 图标）与 `Random` 高亮。
3. **亮色主题底栏高对比度**：亮色 `SymfoniumPalette` 下 `barFg` 为深色（`computeLuminance() < 0.3`），`SymfoniumFloatingBar` 正常渲染且不出现浅底白字。
4. **队列抽屉分页与移除/清空**：`QueueDrawerPanel` 当 `total > 200` 时显示「加载更多」并能发 `offset: 200` 拉取下一页，点击移除/清空发出 `remove` / `clear` 命令。
5. **搜索页真实筛选**：`SymfoniumSearchPage` 支持流派筛选与真实收藏筛选。
6. **无假音频规格**：`_audioInfo == null` 时 `NowPlayingOverlay` 不显示编造的 `'Hi-Res'`/`'无损'`。

---

## 3. 交付汇报格式
完成后请简明列出：
1. 修改/新增文件清单与改动摘要；
2. 静态检查结果（`dart format --output=none`、C# 语法核对、未运行 `flutter test`、未执行 `git commit`）。
