# Codex 执行任务单：标签编辑 2 阶段 — Picard 原值对比 + Mp3tag 模板/自动编号 + 在线匹配与批量歌词（2026-12-14）

> **执行模型**：`gpt-6.3-astra`（`model_reasoning_effort = "low"`）
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **头号红线**：**绝对禁止读写或测试用户的真实本地曲库文件！** 所有自动化测试必须仅使用 Mock 管道或系统临时目录，测完清理。
> **交互硬规矩**：工具面板优先在标签工作台内**原地展开/折叠**（不要动不动弹居中大窗口）；所有卡片用 `Material` 不要用带背景色 `DecoratedBox` 包 `ListTile`；界面不要出现「ECHO」字样；不要执行 `git commit` 或 `git add -A`。

---

## 必读后端真相源（先读再写，不猜字段）
- `CelesteMusicPlayer/WebTagService.cs` 第 315–643 行（重点核对 `searchOnline`、`onlineDetail`、`coverOnline`、`searchLyrics`、`lyricPreview`、`lyricSave`、`lyricBatchStart`、`lyricBatchStatus`、`lyricBatchStop`、`rename`、`batchTransform` 的精确入参与返回字段）
- `ui-flutter/lib/models/tag_editor_model.dart`
- `ui-flutter/lib/pages/tag_editor_page.dart`

---

## 目标 1：Picard 风格「原值 ↔ 新值对比栏」
- 在 `TagEditorPage` 底部增加可原地展开/收起的 **变更对比栏**（仅在有未保存草稿或手动展开时显示，顶部徽章显示 `N 项待写变更`）：
  - 表格/列表清晰展示：`文件名` | `字段` | `原值`（柔和删除线/灰显）→ `新值`（强调色高亮）。
  - 每一条变更或每个文件支持单独「撤销此项」，底部提供「全部写入 (`Ctrl+S`)」「全部放弃」。

---

## 目标 2：Mp3tag 高频批量工具（原地展开工具抽屉，切换 Tab 操作）
在工作台顶部工具栏增加 4 个原地切换按钮，点击后在表格上方/下方原地展开对应的工具条（再次点击收起）：

1. **自动编号向导**：
   - 配置项：起始编号（默认 1）、轨道位数补零（如 `01` / `1`）、写入总轨数（`01/12`）、按碟号重置开关。
   - 点击「应用到选中曲目（进草稿）」：按右侧表格当前排序为选中曲目批量生成轨道号草稿，自动在「原值 ↔ 新值对比栏」里呈现，用户确认后再 `Ctrl+S` 写回！
2. **模板互转（标签 ↔ 文件名 + 批量转换）**：
   - **标签 → 文件名（重命名）**：输入框 + 常用模板快捷芯片（`%track% - %title%`、`%track% - %artist% - %title%`、`%artist% - %album% - %track% - %title%`），实时预览「原文件名 → 新文件名」，点击「执行重命名」调用 `tags` `operation: 'rename'`（严格对齐 `WebTagService.RenameAsync` 参数）。
   - **批量转换（`batchTransform`）**：按 `WebTagService.cs` 中 `batchTransform` 的真实操作类型提供快捷操作（如从文件名提取标签、大小写规范、查找替换、清除空白等），实时反馈结果并刷新工作集。
3. **在线标签 & 封面匹配（Picard 风格）**：
   - 接入 `tags` `searchOnline`（支持按当前选中曲目自动填充查询词 + 选择平台 MusicBrainz / iTunes）→ 列出候选发行版（封面、标题、艺人、专辑、年份、曲目数）。
   - 点选候选调用 `onlineDetail` 展示详情；提供：
     - 「应用标签到草稿」→ 将匹配到的标题/艺人/专辑/年份/流派/轨道写入选中曲目草稿并展开「原值 ↔ 新值对比栏」，供用户核对后保存！
     - 「应用在线封面」→ 调用 `tags` `coverOnline` 写入内嵌封面并刷新预览。
4. **歌词搜索与批量抓取**：
   - 单曲：接入 `tags` `searchLyrics` → 列表展示候选歌词 → 点选调用 `lyricPreview` 原地预览正文 → 点「保存歌词」调用 `lyricSave`。
   - 批量：对当前选中的多首曲目，接入 `tags` `lyricBatchStart` 启动批量下载，定时器轮询 `lyricBatchStatus` 展示实时进度条与成功/跳过/失败统计，提供「停止 (`lyricBatchStop`)」按钮（`dispose` 时必须取消轮询定时器！）。

---

## 验收与自检
1. 新增严格隔离的单元测试 `ui-flutter/test/tag_editor_stage2_test.dart`（**仅使用 Mock 管道，绝对不访问本地曲库**）：
   - 验证「原值 ↔ 新值对比栏」正确展示变更并支持单项撤销与保存；
   - 验证「自动编号向导」按顺序生成补零/带总轨数的轨道号草稿（不直接写盘，确认后才发 `write`）；
   - 验证「标签 → 文件名」实时预览与 `rename` 命令发送、以及 `batchTransform` 调用；
   - 验证「在线标签匹配」`searchOnline` → `onlineDetail` → 写入草稿进对比栏 + `coverOnline`；
   - 验证「批量歌词抓取」启动、轮询进度、停止及 `dispose` 无悬挂定时器。
2. 若修改了 C# 文件，执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 0 错误。
3. 格式化所有修改的 Dart 文件，不要执行 `git commit`。
