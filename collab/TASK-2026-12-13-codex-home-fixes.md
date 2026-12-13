# Codex 执行任务单：修复滚轮动画与沉浸页 + 主页 ECHO 顶栏/分类进入/PC右键菜单（2026-12-13）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，改动完成后由总控（Antigravity）统一验收、构建发布并提交。

---

## 目标总览（共 5 项，全部必须落地）

### 1. 修复全局平滑滚轮动画（`ui-flutter/lib/theme/smooth_scroll.dart`）
- **根因**：当前 `_SmoothWheelScope` 挂在 `CelesteSmoothScrollBehavior.buildScrollbar` 外层，而 Flutter `Scrollable` 内部的 `Listener` 先向 `PointerSignalResolver` 注册（first-wins 机制），导致 `_SmoothWheelScope` 抢不到鼠标滚轮事件，滚轮依然一格一顿。
- **修复要求**：
  - 将 `_SmoothWheelScope` 移到 `buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details)` 中包裹 `child`（此位置位于 `Scrollable` 内部 `Listener` 之内，会优先收到 `PointerScrollEvent` 并抢先注册 `pointerSignalResolver`）。`buildScrollbar` 直接返回 `super.buildScrollbar(...)`，不要重复套 `_SmoothWheelScope`。
  - 仔细处理**嵌套滚动**：当横向 `ListView`（如主页的横向大卡/横幅/艺术家）收到纯纵向滚轮（`scrollDelta.dy != 0 && scrollDelta.dx == 0`）时，`_axis == Axis.horizontal` 的 `rawDelta` 为 0，直接 `return` 不注册，让事件正常冒泡给外层的纵向 `CustomScrollView`！
  - 确保 `_resolvePosition(innerContext)` 优先用 `widget.controller`（当 `hasClients && positions.length == 1`），否则用 `Scrollable.maybeOf(innerContext)?.position`。
  - 阻尼动画流畅自然（适配 60/120/144/240Hz），用户按下鼠标拖拽时立即停止惯性不抢手。

### 2. 修复「正在播放」沉浸页打不开/渲染异常（`ui-flutter/lib/main.dart`）
- **根因**：`ui-flutter/lib/main.dart` 第 544–598 行把 `Positioned.fill` 放进了 `AnimatedSwitcher` 内部。在 Flutter 中 `Positioned` 必须是 `Stack` 的直接子元素，放进 `AnimatedSwitcher`（外包 `FadeTransition` / `SlideTransition`）会导致 `ParentDataWidget` 异常，沉浸页无法正常打开。
- **修复要求**：
  - 改为 `Positioned.fill` 作为 `Stack` 的直接子元素，内部包 `IgnorePointer(ignoring: !_showNowPlaying, child: AnimatedSwitcher(...))`。
  - 确认 `NowPlayingOverlay` 在有播放或无播放时都能平滑展开与关闭；支持键盘 `Escape` 关闭以及点击顶部下拉收起按钮关闭。
  - 检查 `SymfoniumFloatingBar`（`ui-flutter/lib/widgets/symfonium_widgets.dart`）的点击触发区域，确保点击底栏封面、歌曲名或空白区域都能灵敏打开沉浸页。

### 3. 主页最上方一栏替换为 ECHO 功能结构（保留 Material 3 / Symfonium 深浅主题外观）
- **文件**：`ui-flutter/lib/pages/home_page.dart`、`ui-flutter/lib/main.dart`
- **要求**：替换掉主页顶部原有的「C 图标 + 三个小图标 + 曲目混播/专辑混播/年代混播」区块，改为 ECHO 的**功能结构**（外观严格延续 `SymfoniumPalette` 深/浅双主题、圆角卡片与动态主题色，不要做成刺眼白底）：
  - **上部 Hero 区**：
    - 左侧：大尺寸圆角封面图（约 156×156，圆角 14，带轻阴影；展示当前播放曲目封面，若尚未播放则展示最近播放或第一张专辑封面；点击可打开沉浸页或播放）。
    - 右侧：
      - 曲目标题（大号粗体，超长单行省略）
      - 副标题：`艺术家 · 专辑名`
      - 两个胶囊操作按钮：
        1. `继续播放`（若正在播放则显示 `暂停播放` 或 `继续播放`，主强调色 `FilledButton` / `TactilePress` 胶囊按钮，点击触发播放/继续播放）
        2. `生成随机队列`（Tonal 按钮，带 `Icons.shuffle_rounded` 图标，点击生成随机队列并立即播放）
      - 音质规格行：例如 `ALAC · 16 bit · 44.1 kHz · 1.4 Mbps`（从当前曲目 `TrackItem` 的 `codec`/`bits`/`sampleRate`/`bitrate` 或 `audioReadout` 自动拼接，字段为空时不显示多余分隔符）。
  - **下部 4 张统计入口卡片**（横排 4 等分，Material 3 `p.surface` 卡片，悬停高亮 + `TactilePress`）：
    1. `艺术家`（图标 `Icons.people_outline_rounded` + 真实艺术家总数）→ 点击进入全部艺术家页
    2. `专辑`（图标 `Icons.album_outlined` + 真实专辑总数）→ 点击进入全部专辑页
    3. `曲目`（图标 `Icons.music_note_outlined` + 真实曲目总数）→ 点击进入全部曲目页
    4. `文件夹`（图标 `Icons.folder_outlined` + 真实文件夹总数）→ 点击进入文件夹页

### 4. 主页各个分类区块点击进入「对应的分类」
- **文件**：`ui-flutter/lib/pages/home_page.dart`、`ui-flutter/lib/main.dart`
- **问题**：目前主页所有专辑区块的标题/右侧箭头全都跳到了「全部专辑」，没有展示对应的子分类。
- **修复要求**：
  - 在 `main.dart` 中增加 `_AlbumSubsetRoute(String title, List<AlbumGroup> albums)` 与 `_ArtistSubsetRoute(String title, List<ArtistGroup> artists)`（已有 `_TrackSubsetRoute`）。
  - 主页每个区块标题整行或右侧 `>` 点击后，进入**对应的分类页面**并显示该分类的标题与对应数据集合：
    - 「最近添加的专辑」→ 打开「最近添加的专辑」网格页（展示按最近添加顺序排列的专辑，不只是首页前几张，而是完整/扩展的对应排序列表）
    - 「重新发现专辑」→ 打开「重新发现专辑」网格页（展示重新发现专辑列表）
    - 「最后播放的专辑」→ 打开「最后播放的专辑」网格页（展示最近播放记录对应的专辑列表）
    - 「随机艺术家」→ 打开「随机艺术家」网格页（展示随机艺术家列表）
    - 「随机专辑」→ 打开「随机专辑」网格页（展示随机专辑列表）
    - 「继续播放专辑」→ 打开「继续播放专辑」网格页（展示继续播放专辑列表）
    - 「最常播放曲目」→ 打开「最常播放曲目」列表页（展示最常播放曲目列表）

### 5. PC 端专辑右键菜单（参考 ECHO 菜单内容 + PC 桌面操作逻辑）
- **新增文件**：`ui-flutter/lib/widgets/album_context_menu.dart`
- **接入位置**：
  - `ui-flutter/lib/widgets/symfonium_widgets.dart` 的 `AlbumCoverTile` 增加 `onSecondaryTapDown` 回调。
  - `ui-flutter/lib/pages/home_page.dart` 的所有专辑卡片（最近添加封面墙、重新发现大卡、最后播放横幅、随机专辑宽条、继续播放小卡）均支持右键弹出专辑菜单。
  - `ui-flutter/lib/pages/library_pages.dart` 的 `AlbumsGridPage` 专辑卡片也接入同一个专辑右键菜单。
- **菜单项清单**（严格对齐 ECHO 风格，适配 `SymfoniumPalette` 深浅主题，带图标与分隔线）：
  1. `播放`（播放整张专辑）
  2. `随机播放`（打乱整张专辑曲目后播放）
  3. `下一首播放`（将整张专辑插入到当前播放队列的下一首位置；请先查看 `CelesteMusicPlayer/MainWindow.WebQueue.cs` 确认 `queue` 管道命令的 `operation` 参数，如果 C# 后端已有对应操作就直接调用；若无则走合理回退并在 `CelestePipeBridgeServer.cs` 补充最小接口或本地队列操作）
  4. `整张加入歌单...`（点击弹出歌单选择对话框，通过 `browse` 后端列出已有歌单并支持加入或新建歌单；先查看 `CelesteMusicPlayer/WebBrowseService.cs` 确认协议字段）
  5. `加入队列 · ≈ mm:ss`（自动汇总 `album.tracks` 总时长格式化为 `mm:ss` 或 `h:mm:ss`，点击追加整张专辑到播放队列）
  6. *分隔线*
  7. `喜欢专辑`（切换专辑喜欢状态，实时更新图标为实心/空心并给出 SnackBar 提示）
  8. `在文件夹中显示`（使用 `Process.start('explorer.exe', ['/select,${track.filePath}'])` 打开资源管理器并定位到专辑第一首文件）
  9. `编辑专辑标签`（弹出专辑信息查看/编辑对话框，展示专辑名、艺术家、年份、流派与曲目数，若后端未开放写回接口则清晰提示并支持复制）
  10. `分析响度`（展示专辑曲目响度/音质概要对话框，或触发可用后端分析）
  11. `复制专辑信息`（点击展开子菜单或弹出复制选项：复制「艺术家 - 专辑名」、复制「完整曲目清单」，写入剪贴板并提示）
  12. `复制专辑封面`（通过 `client.sendCommand('coverPath', ...)` 获取本地缓存封面路径，在 Windows 上调用 PowerShell 将图片写入剪贴板，失败时回退复制封面文件路径并提示）
  13. *分隔线*
  14. `隐藏专辑`（将专辑加入隐藏集合，主页与专辑墙实时隐藏，并给出带「撤销」按钮的 SnackBar！）
  15. `合并专辑`（弹出选择目标专辑的合并对话框，支持在前端视图中合并两张专辑的曲目或给出清晰提示）

---

## 验收要求（Codex 完成前自检）
1. 在 `ui-flutter` 目录运行 `C:\flutter\bin\flutter.bat analyze` 与 `C:\flutter\bin\flutter.bat test`，确保无编译错误、无测试失败。
2. 如修改了任何 C# 文件，运行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保编译通过。
3. 最后给出简洁的改动文件清单与自检结果。
