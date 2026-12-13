# Codex 执行任务单：真实媒体源分层文件夹页 + 播放列表页（2026-12-13）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，完成后由总控统一验收、测试、编译与提交。

---

## 目标 1：真实文件夹页（根目录 = 媒体源，进入后按文件夹逐级分层钻取）

### 后端真相源（先读确认字段名，不猜）
- `CelesteMusicPlayer/MainWindow.WebFolders.cs`
- `CelesteMusicPlayer/WebFolderBrowseService.cs`
- `CelesteMusicPlayer/WebLibraryService.cs`（确认 `RegisterNode` 返回的字段名，如 `id`/`name`/`path`/`isFolder`/`kind` 等）
- `CelesteMusicPlayer/CelestePipeBridgeServer.cs`（已暴露 `folders` 命令）

### 新增页面：`ui-flutter/lib/pages/folders_page.dart`
- **根目录视图（媒体源层）**：
  - 进入「媒体库 → 文件」或主页「文件夹」统计卡片时，调用 `client.sendCommand('folders', {'operation': 'roots'})`。
  - 根目录清晰列出所有已配置的**媒体源文件夹**（如 `D:\Music`、`E:\HiRes` 等，展示文件夹名、完整路径、来源标签）。
  - 若 `roots` 为空，则友好提示并回退展示从曲库聚合出的根目录列表（保证不空白）。
- **逐层钻取视图（子目录 + 当前目录音频文件）**：
  - 顶部保留 `SymfoniumSubHeader` 返回按钮，同时增加**面包屑路径栏**（例如 `媒体源 > Music > 2024 > Album`，点击任意层级直接跳回该层，点击返回逐级回退到根目录后再退出页面）。
  - 顶部带 `SymfoniumActionBar`（播放当前文件夹全部曲目 / 随机播放当前文件夹 / 刷新）与页内过滤搜索。
  - 列表分为清晰的上下两部分（或文件夹置顶、音频文件在后）：
    1. **子文件夹行**：带文件夹图标、文件夹名称、悬停高亮、点击继续钻取下一层（调用 `folders` `operation: 'children'`），右侧提供「播放此文件夹」快捷按钮和右键菜单（播放 / 随机播放 / 加入队列 / 在资源管理器中打开）。
    2. **当前层音频文件行**：直接匹配本地曲库 `TrackItem`（匹配不到的也能展示文件名与封面），点击直接播放，并**接入已有的 `TrackMenuRegion`**（支持悬停级联右键菜单与 `⋮` 按钮！）。
  - 视觉延续 `SymfoniumPalette` 深/浅主题与 `CelesteMotion` / `TactilePress`。

---

## 目标 2：播放列表页（Symfonium 风格网格 + 歌单详情完整管理）

### 后端真相源（先读确认全部 `browse` 操作名，不猜）
- `CelesteMusicPlayer/WebLibraryBrowseService.cs`
- `CelesteMusicPlayer/WebTrackActionService.cs`（查看 `BrowseAsync` 支持的 `createPlaylist`、`renamePlaylist`、`deletePlaylist`、`removeFromPlaylist`、`playPlaylist`、`queuePlaylist` 等全部操作）
- `CelesteMusicPlayer/CelestePipeBridgeServer.cs`（已暴露 `browse` 和 `albumPlaylist`）

### 新增页面：`ui-flutter/lib/pages/playlists_page.dart`
- **歌单总览页 (`PlaylistsHubPage`)**：
  - 进入「媒体库 → 播放列表」时，调用 `client.sendCommand('browse', {'operation': 'get'})` 加载全部真实歌单（以及一个置顶/常驻的「我喜欢的音乐」智能歌单，汇总 `favorite == true` 的曲目！）。
  - 顶部 `SymfoniumSubHeader` 右侧提供明显的「新建歌单」按钮（弹窗输入名称，调用 `browse` `createPlaylist` 并立即刷新）。
  - 网格卡片采用 **Symfonium 风格 2×2 四宫格拼贴封面**（取歌单前 4 首不同封面的曲目拼贴；不足 4 首时显示单张封面或优雅占位图标），下方显示歌单名称与「N 首曲目 · 总时长」。
  - 卡片支持悬停显示播放圆标按钮（点击直接播放整张歌单）、**右键悬停级联菜单**（播放、随机播放、加入队列、重命名歌单、删除歌单带二次确认）。
- **歌单详情页 (`PlaylistDetailPage`)**：
  - 顶部 Hero 区：左侧 2×2 拼贴大封面，右侧歌单名、曲目数、总时长，以及操作按钮组（播放、随机播放、加入队列、重命名、删除歌单）。
  - 曲目列表：接入 `TrackMenuRegion`（支持右键悬停级联菜单），并且为普通歌单的每首歌额外提供「从本歌单移出」快捷图标或菜单操作（调用后端移出接口并立即刷新）。
  - 如果后端 `BrowseAsync` 缺少某个简单操作（例如移出单曲或删除/重命名），可检查 `WebTrackActionService.cs` 并在保持原有接口兼容的前提下最小补齐。

---

## 目标 3：接入 `main.dart` 与单元测试
- 修改 `ui-flutter/lib/main.dart`：
  - `LibraryCategory.files` 接入新的 `FoldersPage`（替换原来的 `SimpleGroupGridPage<FolderGroup>`）。
  - `LibraryCategory.playlists` 接入新的 `PlaylistsHubPage`（消灭「将在下一阶段接入」占位文案！）。
  - 主页统计卡片的 `folderCount` 若能从 `folders roots` 或现有 `_folders` 准确展示媒体源数量则同步优化。
- 新增单元测试 `ui-flutter/test/folders_playlists_test.dart`：
  - 验证 `FoldersPage` 展示根目录（媒体源），点击进入子文件夹、面包屑逐级返回；
  - 验证 `PlaylistsHubPage` 展示歌单网格与「我喜欢的音乐」，支持新建歌单与进入歌单详情页；
  - 确保旧测试（`home_fixes_test.dart`、`details_batch2_test.dart`、`widget_test.dart`）不受破坏。
- 若修改了任何 C# 文件，执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 0 错误。
- 格式化修改的 Dart 文件，不要执行 `git commit`。
