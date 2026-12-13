# Codex 执行任务单：沉浸页封面旋转 + 主页横向翻页按钮 + 圆形头像无缝 + 综合专辑/单曲菜单（2026-12-13）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，完成后由总控统一验收、测试、打包并提交。

---

## 目标总览（共 5 项，全部必须落地）

### 1. 播放详情页（沉浸页）圆形专辑封面匀速旋转（`ui-flutter/lib/pages/now_playing_overlay.dart`）
- 需求：在 `NowPlayingOverlay` 中，当 `widget.playback.isPlaying == true` 且 `!CelesteMotion.reduced` 时，圆形专辑封面（唱片）匀速缓慢旋转（约 24 秒一圈，`AnimationController(vsync: this, duration: const Duration(seconds: 24))`）。
- 暂停时调用 `_discCtrl.stop(canceled: false)`，平滑定格在当前旋转角度，不跳回 0；恢复播放时调用 `_discCtrl.repeat()` 从当前角度无缝续转。
- 切歌时保持平滑不报错；`dispose()` 必须释放 `_discCtrl`。
- 保留点击封面切换歌词的功能；切到歌词视图时封面不在画面上，可暂停或保持轻量不影响性能。
- 注意：`NowPlayingOverlay` 已有 `SingleTickerProviderStateMixin` 时若再加 controller 需改为 `TickerProviderStateMixin`。

### 2. 主页横向拖动区块两侧增加左右滑动按钮（`ui-flutter/lib/pages/home_page.dart`）
- 需求：主页中所有横向滚动的区块（重新发现专辑、最后播放的专辑、随机艺术家、随机专辑、继续播放专辑）左右两侧增加悬浮翻页按钮（圆角/圆形半透明深浅自适应按钮，带 `<` / `>` 箭头图标，悬停高亮）。
- 封装一个可复用的 `_HorizontalShelfScroller`（`StatefulWidget`）：
  - 内部持有一个 `ScrollController` 并监听滚动位置与 `ScrollMetricsNotification`。
  - **最左侧时（`offset <= 2.0`）左侧按钮不显示**（`AnimatedOpacity` + `IgnorePointer`）。
  - **最右侧时（`offset >= maxScrollExtent - 2.0` 或无溢出内容）右侧按钮不显示**。
  - 点击左/右按钮时，使用 `animateTo` 平滑滑动约 72% 视口宽度（`duration: CelesteMotion.emphasized`, `curve: CelesteMotion.emphasizedDecel`）。
  - 仍保留原有鼠标拖拽与横向滚轮能力，按钮只是桌面端更顺手的快捷翻页操作。

### 3. 艺术家圆形头像无缝铺满（`ui-flutter/lib/widgets/symfonium_widgets.dart`、`ui-flutter/lib/pages/library_pages.dart`）
- 根因：`CoverImage` 在 `widget.size == null` 时未向 `Image.file` 与 `_placeholder()` 传入 `width: double.infinity, height: double.infinity`，且 `AnimatedSwitcher` 默认 `Stack(alignment: Alignment.center)` 未用 `StackFit.expand`，导致非正方形或小图专辑封面在 `ClipOval` 内产生留边/缝隙。
- 修复要求：
  - 在 `CoverImage` 中：
    - `Image.file` 与 `_placeholder()` 使用 `width: widget.size ?? double.infinity`、`height: widget.size ?? double.infinity`、`fit: BoxFit.cover`。
    - `AnimatedSwitcher` 指定 `layoutBuilder: (currentChild, previousChildren) => Stack(fit: StackFit.passthrough, alignment: Alignment.center, children: [...previousChildren, if (currentChild != null) currentChild])`（或在 `widget.size == null` 时外包 `SizedBox.expand` + `StackFit.expand`）。
  - 确保 `ArtistsGridPage`、`ArtistDetailPage`、主页「随机艺术家」中的所有艺术家头像均为无缝正圆，无任何黑边/白缝。

### 4. 综合单曲选择菜单（右键 + 详情页 `⋮` 省略号）（新增 `ui-flutter/lib/widgets/track_context_menu.dart`）
- 参考用户提供的 ECHO 单曲菜单（图1–3）与 Symfonium 单曲省略号菜单（图5–6），做一套清晰、无重复、PC 桌面化的综合单曲菜单：
  - **第一组（播放与队列）**：
    1. `播放`（立即播放该单曲）
    2. `下一首播放`（调用 `trackAction` `operation: 'next'`）
    3. `加入队列 · ≈ mm:ss`（显示该曲时长，调用 `trackAction` `operation: 'addQueue'`）
    4. `即兴混播（找相似歌曲）`（基于同艺人/同流派/同专辑随机生成相似队列并播放）
  - **第二组（收藏、评分与歌单）**：
    5. `喜欢` / `取消喜欢`（实时查询状态并切换）
    6. `更改用户评分...`（弹出 1–5 星评分选择弹窗，调用后端或本地同步并提示；若 C# 管道未暴露单曲评分接口，请检查 `CelesteMusicPlayer/WebTrackActionsService.cs` 或 `CelestePipeBridgeServer.cs`，能在 `trackAction` 里直接接通评分就顺手接通！）
    7. `加入歌单...`（列出已有歌单 + 新建歌单，复用已有 `browse`/`albumPlaylist` 通道）
  - **第三组（跳转与查看）**：
    8. `前往艺术家`（跳转到该曲艺术家详情页）
    9. `定位到专辑`（跳转到该曲所属专辑详情页）
    10. `查看与查找...`（弹出二级操作菜单/对话框：查看封面大图、详细信息 / 音频体检、收在哪些歌单、网络搜索、Genius 搜索 — 搜索用 `explorer.exe` / `cmd /c start` 打开默认浏览器搜索）
  - **第四组（文件与管理）**：
    11. `编辑标签`（弹出单曲标签详情与复制对话框）
    12. `在文件夹中显示`（`explorer.exe /select,<filePath>`）
    13. `复制歌名与艺术家`（写入剪贴板并 SnackBar 提示）
    14. `管理歌曲...`（弹出二级操作菜单/对话框：从个人混播中排除 / 禁播这首歌、标记为已播放、重扫内嵌标签、在曲库中隐藏（支持撤销）、删除文件（带红色警告与二次确认对话框，确认后移入回收站或安全删除））
- **接入位置**（全部接入右键 `onSecondaryTapDown` + 行右侧 `⋮` 按钮点击）：
  - 主页「最常播放曲目」行（`home_page.dart`）
  - 全部曲目页 / 曲目子集页 `TracksListPage`（`library_pages.dart`）
  - 专辑详情页 `AlbumDetailPage` 曲目列表（`library_pages.dart`）
  - 艺术家详情页 `ArtistDetailPage` 曲目列表（`library_pages.dart`）
  - 搜索页 `SymfoniumSearchPage` 曲目结果（`search_settings_pages.dart`）
- 维护全局 `TrackViewState`（与 `AlbumViewState` 同风格）支持会话级隐藏单曲（带撤销）与混播排除集合。

### 5. 综合专辑菜单（专辑卡片右键 + 专辑详情页 `⋮` 省略号）（更新 `ui-flutter/lib/widgets/album_context_menu.dart` 与 `library_pages.dart`）
- 在现有 ECHO 专辑菜单基础上，融合 Symfonium 专辑详情页 `⋮` 省略号菜单（图4）的独有项：
  - 新增 `前往 [艺术家]`（跳转到该专辑的艺术家详情页）
  - 新增 `更改用户评分...`（1–5 星评分对话框）
  - 将次要维护项收纳清晰（或直接列出并分组）：`Genius 搜索`、`刷新/移除已缓存封面`（清除 `client` 封面内存缓存并刷新显示）、`隐藏专辑`、`合并专辑`。
- **接入专辑详情页右上角 `⋮` 按钮**：在 `AlbumDetailPage` 中把原本占位或无回调的 `⋮` 省略号按钮接入同一个 `showAlbumContextMenu`，同时接入专辑收藏心形按钮！

---

## 验收与自检要求
1. 补充单元测试到 `ui-flutter/test/home_fixes_test.dart`（或新建 `ui-flutter/test/details_batch2_test.dart`）：
   - 验证 `NowPlayingOverlay` 播放时封面旋转动画启动、暂停时停止不报错；
   - 验证主页横向区块在最左侧时左按钮不可见，点击右按钮后向右滑动且左按钮显现；
   - 验证 `CoverImage(circle: true)` 在无固定 `size` 的正方容器内撑满。
2. 如修改了 C# 文件，确保 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 通过。
3. 格式化修改的 Dart 文件并汇报改动清单。不要执行 `git commit`。
