# Codex 执行任务单：标签编辑 1 阶段 — 管道 `tags` 接通 + Mp3tag 风格双栏工作台（2026-12-14）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **头号红线**：**绝对禁止读写或测试用户的真实本地曲库文件！** 所有自动化测试必须只在系统临时目录（`Directory.systemTemp`）创建隔离的测试文件或使用 Mock 管道，测完立即清理。
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`；不要在 UI 中出现「ECHO」字样；不要执行 `git commit` 或 `git add -A`。

---

## 必读后端真相源（先读再写，不猜字段）
- `CelesteMusicPlayer/WebTagService.cs`（`list` / `read` / `write` / `coverSet` / `coverDelete` / `coverExtract` 等精确协议字段）
- `CelesteMusicPlayer/WebTagFileService.cs`（确认 `write` 请求中各字段名、`<keep>` 或空值/省略语义、多文件批量写回逻辑）
- `CelesteMusicPlayer/CelestePipeBridgeServer.cs` & `CelesteMusicPlayer/IWebPlayerServices.cs`

---

## 目标 1：C# 管道暴露 `tags` 命令（`CelestePipeBridgeServer.cs`）
- 在 `CelestePipeBridgeServer.cs` 新增 `case "tags":`：
  - 支持一个安全的本地工作集加载操作 `operation == "addPaths"`（传入 `paths: string[]`，若是文件夹则递归扫描支持的音频扩展名，上限 20000；通过 `_owner.WebTagFromPath(path)` 生成 `PlaylistItem` 并登记进 `_trackIndex`，返回新增的 `{ ids, rows }`），这样前端和用户都可以直接打开任意**独立测试文件夹/文件**进行标签编辑，完全独立于主曲库！
  - 其他全部操作（`list` / `read` / `write` / `coverSet` / `coverDelete` / `rename` / `onlineSearch` / `lyricSearch` 等）转发给 `_owner.WebTagsAsync(msg, _trackIndex)`。
  - 注意：`write` 返回后如果成功，不阻塞管道，确保错误消息清晰透传。

---

## 目标 2：Mp3tag 风格双栏标签编辑工作台（新增 `ui-flutter/lib/pages/tag_editor_page.dart`）
参考 **Mp3tag 的高效桌面操作习惯** + **Picard 3.0.6 的严谨元数据模型**（只用 `Material` 卡片，避免触发 Flutter 3.47 `ListTile` 断言）：

1. **顶部工作台工具栏**：
   - 标题「标签编辑」+ 返回按钮（从右键进入时显示）。
   - 快捷操作按钮组：
     - `添加文件夹/文件`（原地展开输入路径栏或加入独立测试目录，调用 `tags` `addPaths`，便于在测试文件夹里操作而不碰主曲库）
     - `保存 (Ctrl+S)`（高亮显示当前待保存曲目数，支持快捷键 `Ctrl+S`！）
     - `撤销未保存更改`
     - `刷新`
     - 页内过滤搜索框（按标题/艺术家/专辑/文件名即时过滤右侧表格）
     - 右侧状态徽章：`已选 N / 共 M 首`
2. **左侧「Mp3tag 标签面板」（宽约 320px，可独立滚动）**：
   - **核心多选 `<保留>` 语义（必须精准实现！）**：
     - 选中 1 首：直接填充该曲目从 `tags` `read` 读出的全部真实标签字段。
     - 选中多首：逐字段比对所有选中曲目——
       - 所有选中曲目值完全一致 → 直接显示该值；
       - 存在不同值 → 显示占位/标记 **`<保留>`**（sentinel 哨兵状态，不把 `<保留>` 当成真文本写入！）。
       - 当用户修改了某个字段，该字段标记为「已修改（脏）」，点击保存时**只把用户真正修改过的字段（或非 `<保留>` 的变更字段）写入后端 `tags` `write`**，其余 `<保留>` 字段原封不动！
   - 标准字段区（对齐 Mp3tag 常用字段顺序）：
     - `标题 (Title)`、`艺术家 (Artist)`、`专辑 (Album)`、`专辑艺术家 (AlbumArtist)`
     - 并排紧凑行：`年份 (Year)` + `轨道号 (Track)` + `碟号 (Disc)`
     - `流派 (Genre)`、`作曲家 (Composer)`、`注释 (Comment)`
     - `歌词 (Lyrics)`（可原地展开的多行文本框）
   - **左下角大封面面板**：
     - 展示选中曲目的真实内嵌封面（来自 `read` `cover: true` 返回的 dataUrl/bytes 或 `coverPath`），显示分辨率与大小；
     - 下方操作按钮：`替换本地封面`（原地展开路径输入并调用后端写封面）、`移除封面`、`刷新封面`。
3. **右侧「Mp3tag 高密度文件表格」**：
   - 列：`勾选框`、`状态点（未保存脏标记）`、`文件名`、`标题`、`艺术家`、`专辑`、`轨道`、`年份`、`流派`、`格式`、`时长`。
   - 交互：
     - 支持点击单选、`Ctrl+点击` 多选、`Shift+点击` 连续范围多选、表头全选/反选；
     - 支持点击任意列头升序/降序排序；
     - 支持双击行内快速聚焦对应曲目编辑。

---

## 目标 3：入口无缝打通（`main.dart`、`ui_profile.dart`、`album_context_menu.dart`、`track_context_menu.dart`）
- 在 `ui_profile.dart` 的可钉导航项里新增 `'tags': '标签编辑'`，让用户可以在左侧导航栏直接钉住「标签编辑」工作台！
- 在 `main.dart` 新增 `_TagEditorRoute(List<TrackItem> initialTracks)`：
  - 专辑右键菜单「编辑专辑标签」→ 直接打开标签工作台并载入该专辑全部曲目且默认全选（方便整张专辑一键批改！）。
  - 单曲右键菜单「编辑标签」→ 直接打开标签工作台并载入该单曲（或所属专辑并自动选中该曲）。
  - 在「媒体库」或「设置 → 界面」导航栏编辑中也能直接打开标签工作台。

---

## 验收与自检（严格隔离测试！）
1. 新增单元测试 `ui-flutter/test/tag_editor_stage1_test.dart`（**仅使用 Mock 管道与 `Directory.systemTemp` 临时目录，严禁访问用户曲库**）：
   - 验证单选读取字段填充正确；
   - 验证**多选 2 首不同标题、相同专辑的曲目**：标题显示 `<保留>`、专辑显示共同值；只修改「年份」并点保存（或 `Ctrl+S`）时，发往后端的 `tags` `write` 只更新年份，绝对不把 `<保留>` 覆盖写入标题！
   - 验证 `Shift` 范围多选、列排序、搜索过滤、撤销未保存修改、以及「添加独立测试路径 (`addPaths`)」流程；
   - 验证专辑/单曲右键「编辑标签」能路由进入 `TagEditorPage`。
2. 执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 0 错误。
3. 格式化所有修改的 Dart 文件，不要执行 `git commit`。


## Codex 执行记录（2026-12-14）

- 已实现管道 `tags` 转发和独立 `addPaths` 工作集：递归过滤音频文件、跳过链接、去重、20,000 文件上限；刷新主曲库索引时保留独立工作集。
- 已新增 Flutter 双栏工作台和独立状态模型：真实标签读取、多选 `<保留>` 哨兵、逐曲目字段草稿、Ctrl+S、失败保留草稿、撤销、搜索排序、Ctrl/Shift 多选、全选反选及内嵌封面面板。同步歌词依后端契约只读。
- 已接通专辑/单曲右键、媒体库直接入口和可钉导航项。封面使用新增 `coverSet(path)` / `coverDelete` 适配现有封面事务。
- 已新增 `ui-flutter/test/tag_editor_stage1_test.dart`：仅 Mock 管道；路径测试只创建系统临时目录并在 finally 清理。未连接或启动真实后台，未读写用户曲库。
- 已格式化全部修改的 Dart 文件；`git diff --check` 通过。
- 最终执行 `dotnet build CelesteMusicPlayer/CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained`：成功，0 错误，454 警告。日志：`outputs/tags-stage1-build.log`。
- **验证限制**：Flutter 测试和 Dart analyze 无法运行：SDK 子进程遭遇 Windows “拒绝访问”；沙箱外执行请求返回 `approval request failed`。新增测试尚未获得运行结果，不能视为通过。待环境允许后运行 `flutter test test/tag_editor_stage1_test.dart --no-pub` 和 Flutter 静态分析。
- 未修改网页源码及现行 dist，未发布，未执行 git add / git commit。
