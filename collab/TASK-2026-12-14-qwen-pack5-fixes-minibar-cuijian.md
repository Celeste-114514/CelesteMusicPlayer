# TASK: 第 5 包 — EQ 精调排版修复、耳机校正恢复默认与去 FluidEQ 字样、圆形艺术家头像、PC 底栏与进度条解耦、C# 孤立曲目清理

## 多 Agent 协作提醒
工作区可能有其他并行 agent 的未提交文件，**严禁修改或删除无关文件**，仅修改本任务单涉及的文件；**禁止 `git commit`**。

## 具体实现要求

### 1. 修复均衡器右侧「EQ 模式」按钮被挤占裁切
- 文件：`ui-flutter/lib/pages/fluid_eq_workbench.dart`
- 现状：右侧 `276px` 精调面板中 `EQ 模式` 使用了单行水平滚动 `choices(...)`，导致 `普通 / 录音室 ×0.5 / 强力 ×2` 最右侧被裁切挤占。
- 修复：为右侧精调面板新增支持自动换行的选项组（`Wrap(spacing: 6, runSpacing: 6)`），或使用紧凑内边距（`visualDensity: VisualDensity.compact` + 合理 `labelPadding`），确保 `普通 / 录音室 ×0.5 / 强力 ×2`、`恒定 / 比例 / 非对称`、`最小相位 / 线性相位`、`极致 Matched / 经典` 全部完整清晰可见、零裁切。

### 2. 耳机校正增加「恢复默认（不使用校正曲线）」+ 清理所有用户可见 `FluidEQ` 字样
- 文件：`ui-flutter/lib/pages/opra_panel.dart`、`ui-flutter/lib/pages/fluid_eq_workbench.dart`、`ui-flutter/lib/pages/fluid_rack.dart`、`ui-flutter/lib/pages/dsp_page.dart`、`ui-flutter/lib/pages/audio_settings_page.dart`、`ui-flutter/lib/pages/search_settings_pages.dart`、`ui-flutter/lib/pages/settings_search_index.dart`、`ui-flutter/lib/main.dart`。
- **耳机校正恢复默认**：
  - 在 `opra_panel.dart` 顶部操作区增加明确的 **「恢复默认」** 按钮（tooltip `'清除耳机校正曲线并恢复平坦默认'`）。
  - 点击后调用后端 `fluidEq` 的 `reset`（或 `replaceBands` 为默认平坦 15 段 + `setGlobal(preampDb: 0)`），同时清空当前已应用耳机名称状态并给出反馈提示「已恢复默认（未使用耳机校正曲线）」。
- **全面清理用户可见 UI 中的 `FluidEQ` 字样**（保留代码内部类名/文件名/管道命令 `fluidEq` 不变）：
  - 例如：`应用到 FluidEQ` -> `应用到均衡器`；`FluidEQ · 最小相位` -> `参数均衡器 · 最小相位`；导航提示/设置搜索词/副标题中的 `FluidEQ` 改为 `参数均衡器` 或 `音效处理`。
  - 同时也不要出现 `ECHO` 字样。

### 3. 艺术家头像默认恢复圆形
- 文件：`ui-flutter/lib/pages/library_pages.dart`（`ArtistsGridPage`、`ArtistDetailPage`）与 `ui-flutter/lib/pages/home_page.dart`、`ui-flutter/lib/widgets/artwork_generator.dart`。
- 现状：`ArtistsGridPage` 第 740 行使用了 `ProfileArtwork(...)`，它内部返回圆角矩形导致艺术家头像变成方形。
- 修复：为 `ProfileArtwork` 增加 `bool circle = false` 参数（当 `circle: true` 时使用 `ClipOval` 裁切，且无额外缝隙），在 `ArtistsGridPage`、首页艺术家横向列表及搜索结果艺术家头像处默认传入 `circle: true`，确保所有艺术家头像默认呈现完整圆形。

### 4. PC 桌面底栏布局与进度条样式解耦（解决 PC 播放器底栏功能与进度条样式的矛盾）
- 文件：`ui-flutter/lib/models/ui_profile.dart`、`ui-flutter/lib/pages/interface_customizer_page.dart`、`ui-flutter/lib/main.dart`、`ui-flutter/lib/pages/now_playing_overlay.dart`。
- 在 `UiProfile` 中新增 `String miniBarLayout` 字段（持久化并支持 JSON 导入导出），默认 `'pcStandard'`，共 3 种布局预设：
  1. `'pcStandard'`（**PC 标准三段式控制栏**，默认）：
     - 左侧：圆角专辑封面 + 歌名/艺术家 + 喜欢（红心）按钮；
     - 中间：上排播放控制（随机、上一首、播放/暂停、下一首、循环），下排 **可拖拽进度条**（左右两侧显示当前时间与总时长）；
     - 右侧：歌词/展开沉浸页、音效处理快捷按钮、音量静音+音量滑块、播放队列按钮。
  2. `'topProgress'`（**顶部通栏进度条模式**）：
     - 底栏最上方是一整条横跨全宽的可拖拽进度条（不占中间控制区空间）；
     - 下方左侧为封面+歌名/艺术家+时间，右侧为完整控制键（上一首/播放暂停/下一首、音量、音效、队列）。
  3. `'symfoniumCompact'`（**Symfonium 极简胶囊模式**）：
     - 保留原有的圆角悬浮胶囊样式（封面+歌名+队列+播放按钮），底缘附带精致细进度条。
- **进度条视觉样式 `seekBarStyle`（`basic` 基础直线 / `wave` 灵动波浪 / `waveform` 音频波形）** 独立于底栏布局，在底栏进度条和沉浸播放页进度条中统一复用渲染组件，彻底消除布局与进度条样式的冲突！
- 在 `interface_customizer_page.dart` 的「底栏与播放页」页签增加「底栏布局模式」三选一切换控件。

### 5. 修复 C# 曲库孤立幽灵曲目（如崔健《解决[FX 500762]》无法播放）与本地文件夹补扫
- 文件：`CelesteMusicPlayer/NetworkLibraryStore.cs`（或 `source_tracks` 加载所在文件）、`CelesteMusicPlayer/MainWindow.LibraryLoadHost.cs`（先用只读搜索确认确切文件名）。
- **只修改代码逻辑，绝不直接操作或删除用户磁盘上的真实音乐文件！**
- 修复 2 个根因：
  1. **清理/过滤孤立的 `source_tracks` 幽灵记录**：加载网络曲库 `source_tracks` 时，如果记录的 `SourceId` 为空、或该 `SourceId` 在 `sources` 表中已不存在、或 `Entry.Path` 为空导致无法定位数据源，自动跳过不载入曲库（并在同步/加载时清理孤立行），避免已删除的 `cue-...` 幽灵曲目出现在曲库且点击播放报错。
  2. **修复 `library_session` 长期停留在旧 `'files'` 快照导致新增文件夹（如 `崔健` 下的新专辑）扫不到**：当 `app-settings.json` 中已配置本地音乐文件夹（或 `LastFolder` 有效）且启动/刷新曲库时，若存在本地源目录，确保增量补扫本地目录中的新音频文件并剔除磁盘上已不存在的路径（`!File.Exists(path)`）。

## 验收与测试要求
1. 绝不触碰用户本地真实曲库文件，所有测试使用 Mock 管道或临时目录。
2. C#：`dotnet build CelesteMusicPlayer/CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 0 错误。
3. Flutter：更新/新增测试（覆盖：EQ 模式 4 组选项无溢出、耳机校正「恢复默认」按钮、UI 无 `FluidEQ` 字样、艺术家头像圆形 `ClipOval`、3 种底栏布局模式切换与进度条拖拽渲染）。
4. 严禁 `git commit`，完成后汇总改动文件与验证结果。
