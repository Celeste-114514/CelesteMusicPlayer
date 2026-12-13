# TASK: 第 1 包 — 左下角音效入口、FluidEQ 布局修复、去除传统 DSP 入口、OPRA 在线耳机搜索、媒体库网格修复

## 目标与范围（全部在本次完成）

### 1. 左下角导航栏增加「音效处理（FluidEQ）」图标
- 文件：`ui-flutter/lib/main.dart`（查看底部左侧固定图标区，目前有「标签工作台」和「设置」）。
- 在左下角固定区增加 **音效处理** 图标（例如 `Icons.equalizer_rounded` 或 `Icons.graphic_eq_rounded`，tooltip `'音效处理'`），与「标签工作台」和「设置」整齐并列。
- 点击该图标直接进入 FluidEQ 工作台页（`DspPage` / `FluidEqWorkbench`），导航高亮状态正常，且不再需要先点设置再进 DSP。
- 同时保持底部沉浸播放页的音效按钮也能正常跳转过来。

### 2. 删除传统 DSP 模块 UI 入口（保留旧代码文件不删）
- 文件：`ui-flutter/lib/pages/fluid_eq_workbench.dart`、`ui-flutter/lib/pages/dsp_page.dart`、`ui-flutter/lib/pages/search_settings_pages.dart`（如设置根目录仍有独立入口可保持简洁或直接指向 FluidEQ，但绝不再暴露「传统 DSP 模块」按钮）。
- 移除 `fluid_eq_workbench.dart` 第 599 行的 `button('传统 DSP 模块', () => setState(() => legacy = true))`，以及当 `fluidEq` 正常时不再回退到 `legacy` UI；如果后端暂时未连接或报错，显示友好的重试/错误提示，不再切换到旧版 12 项 DSP 界面。
- 旧的传统 DSP 代码文件（如 `dsp_eq_curve.dart` 或旧 widget 类）可以保留在仓库里不删除，仅在 UI 层面完全移除入口。

### 3. 修复 FluidEQ 均衡器页截图中的不协调布局
- 文件：`ui-flutter/lib/pages/fluid_eq_workbench.dart`、`ui-flutter/lib/pages/fluid_rack.dart`、`ui-flutter/lib/widgets/studio_audio_widgets.dart`。
- 问题原因与必须修复项：
  1. **右侧精调面板悬空且底部裁切**：`eq()` 里的主 `Row`（约第 409 行）缺少 `crossAxisAlignment: CrossAxisAlignment.stretch`，导致右侧 `276px` 面板垂直居中悬在半空、顶部大片留白、底部「新建配置」按钮被截断。必须给该 `Row` 加上 `crossAxisAlignment: CrossAxisAlignment.stretch`，并让右侧 `details()` 从顶部自然贴齐、支持平滑垂直滚动，底部留足 padding，所有按钮完整显示不裁切。
  2. **底部 15 段推子卡片未撑满宽度**：`eq()` 下半区 `Column` 加上 `crossAxisAlignment: CrossAxisAlignment.stretch`，`faders()` 内让推子阵列在宽屏下均匀铺满（或居中带合理宽度并允许窄屏横向滚动），顶部工具栏（`15 段 · dB`、添加频段、清空、平坦复位）与切换胶囊整齐左/右对齐，整体视觉紧凑平衡。
  3. **不出现 `ECHO` 字样**。

### 4. 恢复「耳机校正」在线源搜索（OPRA + AutoEQ）
- C# 后端已有完整的 `OpraService.cs` + `MainWindow.WebOpra.cs`（数据源 `https://opra.roonlabs.net/database_v1.jsonl`，含官方与 AutoEQ 社区曲线）。
- **C# 管道桥接**（`CelesteMusicPlayer/CelestePipeBridgeServer.cs` & `CelesteMusicPlayer/FluidEqService.cs`）：
  - 在 `CelestePipeBridgeServer.cs` 暴露 `opra` 命令（或在 `fluidEq` 命令中扩展 `opraInit` / `opraRefresh` / `opraSearch` / `opraPresets` / `opraPreview` / `opraApply` / `opraFavorite`），直接复用 `OpraService` 与 `OpraHistoryStore`（注意：不要依赖 WinForms 窗口是否显示，可在 `CelestePipeBridgeServer` 或 `FluidEqService` 中安全调用 `OpraService` 实例）。
  - `opraApply` 时：解析 `correction.Curve`（包含 `PreampDb` 与所有启用的 `Bands`），直接把这些频段（`frequency`, `gainDb`, `q`, `enabled`）与 `preampDb` 应用到 `FluidEqService` 并开启 FluidEQ（同时记录到 `OpraHistoryStore` 最近使用），返回更新后的 FluidEQ 状态 + `appliedTitle`。
- **Flutter 前端**（`ui-flutter/lib/pages/fluid_rack.dart` 的 `convolution()` 页签「耳机校正与卷积」）：
  - 在「耳机校正」区域提供完整可用的在线搜索交互：
    - 顶部搜索输入框（按品牌/耳机型号实时搜索，支持一键刷新在线库按钮 + 显示库状态：厂商数/型号数/曲线数）。
    - 热门品牌快速筛选标签 + 最近使用 / 收藏快捷列表。
    - 搜索结果耳机型号列表 -> 点击某型号展开/展示该型号的所有校正曲线（带 `AutoEQ` 徽章区分社区曲线与 OPRA 官方曲线，带收藏星标按钮）。
    - 选中曲线可预览频段数、推荐前置增益（Preamp dB）、作者与说明，点击 **「应用到 FluidEQ」** 一键写入 FluidEQ 均衡器并提示成功；同时仍保留「导入本地 AutoEQ/APO 文本」作为补充。

### 5. 修复媒体库页面板块过大的问题
- 文件：`ui-flutter/lib/pages/library_pages.dart`（`LibraryHubPage`）。
- 目前使用 `SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: ..., childAspectRatio: 1.38)`，宽屏桌面下每张卡片被拉大到 400px+。
- 改为 `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 200, mainAxisExtent: 108, mainAxisSpacing: 12, crossAxisSpacing: 12)`（图标尺寸调至约 `32-34px`，文字 `13.5px`，圆角卡片紧凑精致），同时检查 `AlbumsGridPage` / `ArtistsGridPage` 是否存在类似超大卡片问题，确保桌面宽屏下尺寸舒适协调。

## 验收与测试要求
1. 绝不触碰用户本地真实曲库，所有测试用 Mock 管道。
2. 更新/补充 `ui-flutter/test/fluideq_studio_test.dart`（覆盖：左下角音效入口、无「传统 DSP 模块」按钮、OPRA 在线搜索与一键应用、右侧面板在宽屏下顶部对齐不溢出、媒体库卡片尺寸合理）。
3. 严禁出现 `ECHO` 用户可见字样；遵守 Flutter 3.47 规范（不在彩色 Container/DecoratedBox 里直接放 ListTile/SwitchListTile）。
4. 完成后汇报修改文件清单与自检结果（无需 git commit，由我统一跑全量测试、编译发布并提交）。
