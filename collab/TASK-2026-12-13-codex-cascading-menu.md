# Codex 执行任务单：桌面级悬停展开级联右键菜单（2026-12-13）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，完成后由总控统一验收、测试、编译与提交。

---

## 目标
把专辑右键菜单（`album_context_menu.dart`）与单曲右键菜单（`track_context_menu.dart`）中所有的二级菜单，从「点击后单独弹出居中 `SimpleDialog` 窗口」改为 **PC 桌面级「鼠标悬停即在旁侧自动展开」的级联子菜单**（参考 ECHO 图1–3 视觉与交互）。

---

## 具体要求

### 1. 新增通用级联右键菜单组件：`ui-flutter/lib/widgets/cascading_context_menu.dart`
- 提供清晰的数据结构：
  - `ContextMenuEntry`（支持普通动作项 `ContextMenuAction`、分隔线 `ContextMenuDivider`、带二级子菜单项 `ContextMenuSubmenu`）
  - `showCascadingContextMenu<T>(BuildContext context, {required Offset position, required SymfoniumPalette palette, required List<ContextMenuEntry<T>> items, double minWidth = 240, double maxWidth = 310})`
- **核心交互体验（必须像真正的桌面原生/ECHO 菜单）**：
  1. **悬停展开二级菜单**：鼠标移入带 `>` 箭头的菜单项，立即（或极短 60ms 延迟）在其右侧（若右侧空间不足则自动在左侧）紧贴弹出二级菜单卡片，垂直方向与父项对齐并自动夹紧不超出屏幕上下边界。
  2. **防误关闭（斜向移动宽容）**：鼠标从父项移向子菜单时不会瞬间闪关；如果鼠标移到其他普通父项上停留超过 ~120ms，再平滑切换/关闭旧子菜单。
  3. **外观**：复用 `SymfoniumPalette`（`p.surfaceHigh` 背景、14px 圆角、柔和阴影、细边框 `p.border`、悬停项用 `p.accent.withValues(alpha: 0.12)` 或 `p.surface` 高亮、`p.onBg` 文字、`p.accent` 或 `p.muted` 图标、危险项如删除支持红色高亮）。
  4. **关闭方式**：点击菜单外部遮罩、按 `Escape` 键、或点击任意叶子动作项，立即关闭全部层级菜单并返回选中值（同时支持异步子菜单或预先异步加载好的子菜单项）。
  5. **测试友好**：支持在 WidgetTest 中通过 `tester.tap` 或鼠标 `hover`（`TestGesture.moveTo`）触发子菜单展开并点击子项，不留悬挂 `Timer`（`dispose` 时必须取消所有 `Timer`）。

### 2. 升级单曲菜单（`ui-flutter/lib/widgets/track_context_menu.dart`）
- 改用 `showCascadingContextMenu`，并在打开菜单前并发轻量读取所需数据（如喜欢状态 + 歌单列表 `browse`），把以下二级菜单全部做成**悬停展开子菜单**：
  - `更改用户评分 >`：悬停展开 1–5 星列表（直接点选即评分，不再单独弹弹窗！）
  - `加入歌单 >`：悬停展开现有歌单列表 + 底部分隔线 + `新建歌单...`（点现有歌单直接加入，仅点「新建歌单...」才弹输入框）
  - `查看与查找 >`：悬停展开 `定位到专辑`、`查看封面`、`详细信息 / 音频体检`、`收在哪些歌单`、`网络搜索`、`Genius 搜索`
  - `管理歌曲 >`：悬停展开 `禁播这首歌` / `解除禁播`、`从个人混播中排除` / `恢复个人混播`、`标记为已播放`、`重扫内嵌标签`、分隔线、`在曲库中隐藏`、`删除文件`（红色高亮，点击后仍有安全二次确认）

### 3. 升级专辑菜单（`ui-flutter/lib/widgets/album_context_menu.dart`）
- 同样改用 `showCascadingContextMenu`，将以下二级项全部做成**悬停展开子菜单**：
  - `整张加入歌单 >`：悬停展开现有歌单列表 + `新建歌单...`
  - `更改用户评分 >`：悬停展开 1–5 星
  - `复制专辑信息 >`：悬停展开 `复制「艺术家 - 专辑名」`、`复制完整曲目清单`
  - `更多操作 >`（或 `查看与管理 >`）：悬停展开 `Genius 搜索`、`刷新/移除已缓存封面`、`隐藏专辑`、`合并专辑`

### 4. 单元测试验收
- 更新 `ui-flutter/test/details_batch2_test.dart`（并确保 `ui-flutter/test/home_fixes_test.dart` 兼容）：
  - 新增测试：验证悬停到带子菜单的父项（如 `查看与查找` 或 `管理歌曲`）后，二级菜单在 `Overlay` 中自动展开（而非 `SimpleDialog`），点击子菜单项能正确触发对应操作并关闭全部菜单；按 `Escape` 可关闭。
- 格式化修改的 Dart 文件。不要执行 `git commit`。
