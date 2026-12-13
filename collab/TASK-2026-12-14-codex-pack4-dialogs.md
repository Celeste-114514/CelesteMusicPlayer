# TASK: 第 4 包 — 全仓零散弹窗统一重新设计（CelesteDialog 桌面视觉体系）

## 背景与目标
目前全仓多处弹窗仍直接使用原生无修饰的 `AlertDialog` / `SimpleDialog`（如封面生成与裁切窗口、新建/重命名/删除歌单、网络媒体源配置、曲目/专辑信息与评分、操作确认框等），样式零散、与 Celeste 现有的 Material 3 桌面视觉体系不统一。
本包统一设计并落地 `CelesteDialog` 桌面弹窗体系，全面替换这些零散弹窗。

## 多 Agent 协作提醒
工作区中可能有其他并行 agent 正在维护无关文件（如 `compact_search_field.dart`、`cascading_context_menu.dart`、`windows/runner/file_picker.*` 等）。**请勿修改、回退或删除这些无关文件**，仅聚焦本任务单涉及的文件。

## 具体实现要求

### 1. 创建统一桌面弹窗组件库
- 新增文件：`ui-flutter/lib/widgets/celeste_dialog.dart`
- 提供统一的桌面端弹出窗口规范与便捷函数：
  - `CelesteDialog`：
    - 基于 `Dialog` + `ProfileMaterial`（适配当前 `SymfoniumPalette` 与全局圆角 `UiProfileController.instance.profile.cornerRadius`、表面材质与细腻边框 `p.border`）。
    - 合理约束宽度（默认 `maxWidth: 460`，复杂编辑窗口如封面编辑器/媒体源配置支持 `maxWidth: 560`），绝不在 2K 宽屏被拉伸成超宽条。
    - 统一结构：**顶部标题栏**（左侧可选主题色图标徽章 + 标题/副标题，右侧圆形关闭 `Icons.close_rounded` 按钮）+ **细分隔线** + **可滚动主体内容区** + **底部操作栏**（右对齐次要按钮 `TextButton` + 主操作按钮 `FilledButton`，危险操作如删除使用 `error` 红色样式）。
  - 便捷封装函数：
    - `showCelesteConfirmDialog(...)`（支持 `destructive: true` 红色确认按钮）
    - `showCelesteInputDialog(...)`（圆角填充输入框、支持初始值、校验、回车直接提交）
    - `showCelesteInfoDialog(...)`（结构化信息/详情展示，支持长文本滚动与复制）

### 2. 重点重设计 5 类零散窗口
1. **封面与头像编辑器**（`ui-flutter/lib/widgets/artwork_generator.dart`）：
   - 使用 `CelesteDialog(maxWidth: 560)` 重新设计：
   - 顶部或左侧清晰的大尺寸实时预览框（圆形/方形自适应），搭配清晰的来源切换胶囊（`生成封面` / `本地图片` / `网络链接`）、4 种生成样式选择（含新的 UAPP 叠层样式）、缩放与位置微调滑块，底部明确提供「移除自定义」「取消」「保存应用」。
2. **播放列表弹窗**（`ui-flutter/lib/pages/playlists_page.dart`）：
   - 新建播放列表、重命名播放列表、删除确认弹窗全部迁移为 `showCelesteInputDialog` / `showCelesteConfirmDialog(destructive: true)`。
3. **媒体源与设置弹窗**（`ui-flutter/lib/pages/settings_subpages.dart`）：
   - 7 种网络媒体源配置对话框、删除媒体源确认、诊断/备份结果提示、文本输入弹窗全部迁移为 `CelesteDialog` 体系（不破坏原地展开的下拉与滑块）。
4. **专辑与曲目右键菜单弹窗**（`ui-flutter/lib/widgets/album_context_menu.dart`、`ui-flutter/lib/widgets/track_context_menu.dart`）：
   - 曲目/专辑详细信息窗口、新建歌单输入、评分/删除确认弹窗全部迁移为 `CelesteDialog` 体系。
5. **界面自定义相关提示弹窗**（`ui-flutter/lib/pages/interface_customizer_page.dart`，如有残留 `AlertDialog` 一并替换）。

### 3. 规范约束
- 严禁出现 `ECHO` 用户可见字样。
- 遵守 Flutter 3.47 规范（不在彩色 `Container`/`DecoratedBox` 中直接放 `ListTile`/`SwitchListTile`）。
- 保证原有交互文案与测试断言兼容（例如按钮文字「删除」「取消」「保存」等保持清晰直观）。

## 验收与测试要求
1. 绝不触碰用户本地真实曲库。
2. 新增测试文件 `ui-flutter/test/celeste_dialog_test.dart`，覆盖：
   - `CelesteDialog` 标题、关闭按钮、宽度约束（宽屏下不超过 maxWidth）；
   - `showCelesteConfirmDialog`（含危险删除样式）与 `showCelesteInputDialog`（输入提交与取消）；
   - 封面编辑器窗口打开、切换来源与保存不报错无溢出；
   - 播放列表新建/删除弹窗正常使用新样式并保持原有功能测试通过。
3. 严禁 `git commit`，完成后总结修改文件与验证结果。
