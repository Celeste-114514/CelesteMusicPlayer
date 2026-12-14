# TASK: Pack 9 — BiliPai 级全域液态玻璃光学升级 + 悬浮透明播放条 + 零散窗口 GDI+ 字体根治

> **架构师（L1）**：Antigravity（已完成根因诊断与架构方案）
> **执行者（L2）**：`qwen4-max`（`model_reasoning_effort="high"`）
> **验收者（L1）**：Antigravity（在宿主执行 `dotnet build`、`NativeDesktopPopupRegression`、`flutter test`、`flutter build windows --release` 与 `dist` 同步）

---

## 0. 执行硬规矩（极其重要）

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（检查 import、括号、类型匹配）即可立即结束并汇报修改清单；外部指挥官会在宿主直接跑 `flutter.bat test` 和 `dotnet build`。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，也不要改动与本任务无关的文件（仓库中存在其他并行 agent 的未提交改动，必须完整保留）。
3. 严守底栏导航区红线：左侧导航栏底部依然只保留「音效处理 / 标签工作台 / 设置」三个固定入口。

---

## 1. 四大核心改造目标与精确方案

### 模块 A：重塑 `ProfileMaterial` 光学模型，逼近 BiliPai 液态玻璃实机效果
**文件**：`ui-flutter/lib/widgets/profile_material.dart`

**当前问题**：
- 深色模式下 `baseAlpha` 偏高（`0.36 + tintNorm * 0.30 ≈ 0.53`），加上 `sigma` 偏低，导致液态玻璃像一块深灰半透明泥块，缺少 BiliPai 截图中「晶莹柔焦 + 高明度通透底 + 锐利银白玻璃折光边缘 + 悬浮阴影」的通透感。

**改造方案**：
1. **调优 `liquidGlass` 与 `frosted` 光学参数**：
   - `liquidGlass` 模式下：
     - 模糊半径 `sigma`：
       - `'clear'`：`10.0 + blurNorm * 8.0`（10~18px，背景色块与封面轮廓依然灵动可见）
       - `'balanced'`（默认）：`14.0 + blurNorm * 12.0`（14~26px，匹配 BiliPai 右侧面板的柔美水彩虚化）
       - `'frosted'`：`20.0 + blurNorm * 14.0`（20~34px）
     - 色彩提振矩阵（Vibrancy + 微量提亮）：在 `_saturationMatrix(saturation)` 基础上增加亮度微提参数 `brightnessLift`（深色模式 `liquidGlass` 为 `+0.045`，`saturation = 1.42`；`frosted` 为 `+0.02`，`saturation = 1.18`），避免暗色封面透过玻璃后变死黑。
       - 矩阵第 4、9、14 项（偏移量）加上 `brightnessLift * 255.0`。
     - **降低暗色模式遮罩不透明度**（这是通透感的核心）：
       - `liquidGlass` 深色模式：`baseAlpha = (interactive ? 0.16 : 0.22) + tintNorm * 0.20`（clamp `0.14..0.46`）；浅色模式：`0.46 + tintNorm * 0.24`（clamp `0.42..0.78`）。
       - `frosted` 深色模式：`baseAlpha = (interactive ? 0.36 : 0.44) + tintNorm * 0.26`（clamp `0.32..0.76`）；浅色模式：`0.58 + tintNorm * 0.22`。
   - **增加可选悬浮阴影参数 `final bool elevated`**（默认 `false`）：
     - 在非 `solid` 模式下，当 `elevated == true` 时，在外层包裹一层轻盈的悬浮 `DecoratedBox`（`BoxShadow(color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.14), blurRadius: glass ? 28 : 20, spreadRadius: -2, offset: const Offset(0, 8))`），让玻璃面板像 BiliPai 的右侧菜单与底部胶囊一样真正「浮」在画面上方。
   - **打磨 `_BiliPaiGlassRimPainter`**：
     - 外沿 `1.15px` 亮银白镜面折射边：左上高光更锐利清亮（深色模式 `alpha: 0.62 * highlightStrength` -> 侧面 `0.18` -> 底部微反光 `0.32`），去掉过花哨的强粉蓝彩虹色，改为克制的冷银蓝内光晕（`0.14 * highlightStrength`），更接近真实玻璃折射边。
     - 顶部内光弧（specular sheen）：柔和渐变白色高光，高度 `min(28.0, size.height * 0.32)`。

---

### 模块 B：让底部播放条真正「悬浮透视」在页面内容上方 + 告别不透明死板进度条
**文件**：
- `ui-flutter/lib/main.dart`
- `ui-flutter/lib/widgets/symfonium_widgets.dart`

**当前根因**：
1. 在 `main.dart:815-920` 中，`Expanded(child: CelestePageSwitcher(...))` 和 `SymfoniumFloatingBar(...)` 是放在同一个 `Column` 里的上下排列！导致 `SymfoniumFloatingBar` 背后永远只有纯色 `Scaffold.backgroundColor`，没有任何页面封面/列表能滚到它背后被玻璃虚化！
2. 在 `symfonium_widgets.dart` 中：
   - `SymfoniumFloatingBar` 内部在非 `solid` 模式下依然保留了不透明/高不透明的色块与进度底条，且 `pcStandard` / `topProgress` / `symfoniumCompact` 三种布局中进度区域显得发闷不透。

**改造方案**：
1. **`main.dart` 改为 `Stack` 悬浮覆盖架构**：
   - 将右侧主内容区的 `Column(children: [CelesteTitleBar, Expanded(child: page), SymfoniumFloatingBar])` 改为：
     ```dart
     Column(
       children: [
         CelesteTitleBar(...),
         Expanded(
           child: Stack(
             children: [
               Positioned.fill(
                 child: MediaQuery(
                   data: MediaQuery.of(context).copyWith(
                     padding: MediaQuery.of(context).padding.copyWith(
                       bottom: MediaQuery.of(context).padding.bottom +
                           (profile.miniBarLayout == 'symfoniumCompact' ? 76.0 : 94.0),
                     ),
                   ),
                   child: CelestePageSwitcher(...),
                 ),
               ),
               Positioned(
                 left: 0,
                 right: 0,
                 bottom: 0,
                 child: SymfoniumFloatingBar(...),
               ),
             ],
           ),
         ),
       ],
     )
     ```
   - 注意：因为绝大多数页面里的 `ListView` / `GridView` / `CustomScrollView` / `SingleChildScrollView` 默认会自动读取 `MediaQuery.padding.bottom` 作为底部安全留白（或者在没有 `SafeArea` 吃掉它的情况下，Flutter 的 `ScrollView` 会自动把 `MediaQuery.padding.bottom` 加到滚动底部内边距），这样**滚动到最底端时最后一行不会被播放条遮挡，同时滚动过程中封面和卡片会丝滑地从半透明液态玻璃播放条背后穿过并产生实时折射虚化！**
2. **`SymfoniumFloatingBar`（`symfonium_widgets.dart`）通透化与进度条精致化**：
   - `_barShell` 中当 `material != 'solid'` 时：
     - 使用 `ProfileMaterial(color: widget.palette.surfaceHigh, borderRadius: radius, interactive: true, elevated: true, child: child)`（用 `surfaceHigh` 替代偏暗的 `barBg`，并在 `liquidGlass` 下呈现晶莹玻璃浮条）。
   - **修复播放进度条不透明色块问题**：
     - 在 `symfoniumCompact` 布局里，`progressStyle == 'fill'` 时，不要铺满一整块高不透明深色块，而是改为极轻盈的半透明主题色光晕填充（`accentColor.withValues(alpha: material == 'solid' ? 0.24 : 0.16)`）+ 顶部 `2.5px` 发光进度细线（hover 时 `4px`），并保证文字/按钮始终清晰可读。
     - 在 `pcStandard` / `topProgress` 布局里，确保 `CelesteSeekBar` 的非激活轨道使用通透的半透明白/灰轨道（深色模式 `Colors.white.withValues(alpha: 0.18)`，浅色模式 `Colors.black.withValues(alpha: 0.14)`），绝不使用不透明实心矩形块包住进度条；音质徽章（`qualityLabel`）在非 `solid` 模式下也使用通透微玻璃胶囊（`Colors.white.withValues(alpha: 0.10)` + `0.7px` 玻璃细边）。
     - 保持 `SymfoniumFloatingBar` 所有回调、按键 tooltip、高度约束与现有单测（`pack5` / `pack7` / `pack8`）100% 兼容。

---

### 模块 C：全域材质覆盖（让 `ProfileMaterial` 用在全应用高频界面元素上）
把统一材质体系（`solid` / `frosted` / `liquidGlass`）接入以下 6 处核心界面（严格遵循：当 `surfaceMaterial == 'solid'` 时保持原样纯净 Material 3，切换到 `frosted` / `liquidGlass` 时自动全盘呈现统一材质美学）：

1. **右侧播放队列抽屉 `QueueDrawerPanel`**（`ui-flutter/lib/pages/queue_drawer.dart` + `ui-flutter/lib/main.dart`）：
   - 在 `main.dart` 中打开队列抽屉时，改为悬浮圆角面板样式（如 `top: 42, bottom: 96, right: _showQueueDrawer ? 12 : -410` 当非 `solid` 时，或给面板外层留出精致边距），并在 `QueueDrawerPanel.build` 外层使用 `ProfileMaterial(color: p.surface, borderRadius: BorderRadius.circular(radius), elevated: true, child: ...)`，使其呈现 **BiliPai 截图 2 右侧悬浮液态玻璃菜单** 的惊艳质感！
   - 保持内部队列列表、拖拽排序、切歌、关闭按钮等全部功能不变。
2. **右键级联菜单 `CascadingContextMenu`**（`ui-flutter/lib/widgets/cascading_context_menu.dart`）：
   - **注意**：只替换单个菜单面板 `panel(int depth)` 的背景容器外壳（原来是 `Material(color: p.surfaceHigh, ...)`），在非 `solid` 模式下包裹为 `ProfileMaterial(color: p.surfaceHigh, borderRadius: BorderRadius.circular(radius), elevated: true, child: ...)`；**完全保留**原有级联定位、懒加载、键盘 Esc、hover 延迟切换等所有逻辑，不破坏任何现有行为。
3. **左侧导航栏与选中态胶囊 `_buildLeftRail`**（`ui-flutter/lib/main.dart`）：
   - 当 `surfaceMaterial != 'solid'` 时，导航栏本身采用轻透 `ProfileMaterial`（无多余圆角，贴边平滑过渡）或半透明玻璃底色；
   - **选中态图标按钮**采用 `ProfileMaterial(color: p.tonal, borderRadius: BorderRadius.circular(14), interactive: true)`（类似 BiliPai 截图 1 左侧栏的选中玻璃胶囊）。
4. **搜索框 `CompactSearchField`**（`ui-flutter/lib/widgets/compact_search_field.dart`）：
   - 当 `surfaceMaterial != 'solid'` 时，外层用 `ProfileMaterial(color: Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(height / 2), interactive: true)` 包裹，内部 `InputDecoration` 设为 `border: InputBorder.none`，变成 BiliPai 截图 1 顶部的晶莹搜索胶囊；`solid` 模式保持原样。
5. **对话框 `CelesteDialog`**（`ui-flutter/lib/widgets/celeste_dialog.dart`）：
   - 当 `surfaceMaterial != 'solid'` 时，将 `ProfileMaterial` 设置 `elevated: true`，并移除内层重复绘制的实心 `Border.all(color: p.border)`（避免把 `_BiliPaiGlassRimPainter` 的液态玻璃高光边盖成死灰边框）。
6. **正在播放详情页 `NowPlayingOverlay`**（`ui-flutter/lib/pages/now_playing_overlay.dart`）：
   - 确保详情页内的控制胶囊/信息卡片/顶部按钮组在 `frosted`/`liquidGlass` 模式下使用更新后的 `ProfileMaterial(interactive: true)`，视觉上与主界面悬浮条完全统一。

---

### 模块 D：彻底根治 C# 零散窗口 / 托盘菜单 / 任务栏播放器的字体与渲染问题
**文件**：
- `CelesteMusicPlayer/DesktopPopupDrawing.cs`
- `CelesteMusicPlayer/DesktopMaterial.cs`
- `CelesteMusicPlayer/TrayMenuWindow.cs`
- `CelesteMusicPlayer/TaskbarPlayerWindow.cs`
- `CelesteMusicPlayer/MaterialPlayerDeck.cs`
- `ui-flutter/lib/main.dart`（`_syncDesktopTheme` 字体映射辅助）

**已查明的 100% 真实根因**：
1. `ui-flutter/lib/main.dart:750-754` 发送了 `'Segoe UI Variable'` / `'Bahnschrift'` / `'Consolas'` 给 C#。
2. **GDI+ (`System.Drawing.Font`) 根本不认识 `'Segoe UI Variable'`**（那是 DirectWrite 可变字体，GDI+ 会静默回退成丑陋的 `Microsoft Sans Serif`！），而且 `'Segoe UI'` / `'Bahnschrift'` / `'Consolas'` **没有任何中文字符字形**，GDI+ `Graphics.DrawString` 绘制中文时会强行回退到锯齿感极重的老旧 **宋体（SimSun）**！
3. `DesktopPopupDrawing.cs:28` 在 32bpp ARGB 离屏位图上使用了 `TextRenderingHint.ClearTypeGridFit`，在 ARGB 位图上 ClearType 无法正常子像素渲染，会导致边缘发虚发黑或字形发糙。

**根治方案**：
1. **`DesktopPopupDrawing.cs` 新增 CJK 感知 + 系统已安装字体校验解析器**：
   - 缓存系统已安装字体集合（`HashSet<string>` 忽略大小写，来自 `FontFamily.Families`）。
   - 定义现代 CJK 字体白名单优先级：`Microsoft YaHei UI`、`Microsoft YaHei`、`DengXian`、`HarmonyOS Sans SC`、`MiSans`、`Noto Sans SC`、`PingFang SC`、`Sarasa UI SC`。
   - 提供 `internal static string ResolveFontFamily(string? requested, string? sampleText = null)`：
     - 检测 `sampleText` 是否包含非纯 ASCII 字符（`c > 0x024F`，即中日韩/中文标点等）。
     - 若 `requested` 是 `"Segoe UI Variable"`（GDI+ 不可用）或未安装，或（文本含中文/CJK 且 `requested` 不在 CJK 字体白名单内）：**强制解析为已安装的首选现代 CJK 字体（默认 `"Microsoft YaHei UI"`）**！
     - 仅当文本为纯 ASCII 数字/英文（如 `01:04 / 05:06`、`ALAC`）且 `requested` 已在系统中安装（如 `Consolas`、`Bahnschrift`、`Segoe UI`）时，才使用该英文字体；控件级字体（如 `ContextMenuStrip.Font`、`CreateFont(size, bold)` 无 `sampleText` 时）同样优先使用 CJK 安全的现代无衬线字体（若 `requested` 在 CJK 白名单中且已安装则用它，否则用 `"Microsoft YaHei UI"`），彻底杜绝右键菜单和托盘菜单出现宋体或 Microsoft Sans Serif！
   - **渲染质量升级**：
     - 在 `DesktopPopupDrawing.Text(...)` 中，将 `g.TextRenderingHint` 改为 `TextRenderingHint.AntiAliasGridFit`（在 32bpp ARGB 位图上最清晰锐利、无 ClearType 彩边/黑边），并设置 `g.InterpolationMode = InterpolationMode.HighQualityBicubic`（如需要）。
     - 使用 `CreateFont(size, bold, text)`，根据当前文本精准挑选字体；使用 `StringFormat` 保留 `Alignment`、`LineAlignment = StringAlignment.Center`、`Trimming = StringTrimming.EllipsisCharacter`、`FormatFlags = StringFormatFlags.NoWrap`。
2. **`TrayMenuWindow.cs`（`PaintMaterial`）与 `TaskbarPlayerWindow.cs`（`Paint`）外观统一**：
   - 在 `TrayMenuWindow.PaintMaterial` 中，将 `g.Clear(m.Surface)` 升级为 `m.PaintLayeredBackground(g, new RectangleF(0, 0, 282, _height))`，并在绘制完菜单项后调用 `m.PaintSurfaceChrome(g, new RectangleF(0.5f, 0.5f, 281f, _height - 1f), Math.Clamp(m.CornerRadius, 8f, 20f))`，让托盘右键菜单也拥有与迷你播放器一致的柔和底色与液态玻璃/磨砂高光边框！
   - 在 `TaskbarPlayerWindow.cs` 的 Material 分支中，确保所有文字都经由修复后的 `DesktopPopupDrawing.Text` 绘制，且背景圆角与边框跟随 `m.PaintSurfaceChrome` 细腻收边。
3. **`MaterialPlayerDeck.cs`**：
   - 确认右键菜单 `ContextMenuStrip`（以及任何其他控件 `Font`）都调用 `DesktopPopupDrawing.CreateFont(...)`（不传英文专用字体导致中文菜单变宋体），且在 `ApplyTheme()` 时同步刷新右键菜单字体。
   - 检查 `tools/NativeDesktopPopupRegression/MaterialTestHost.cs` 和 `TestHost.cs` 是否受到新增/修改方法签名影响；尽量保持 `DesktopPopupDrawing.CreateFont(float size, bool bold = false)` 兼容重载（新增可选参数 `string? sampleText = null` 即可做到 100% 向后兼容！）。

---

## 2. 测试覆盖要求

新增轻量单测文件 `ui-flutter/test/pack9_bilipai_glass_everywhere_test.dart`（**仅编写文件，不要在沙箱里运行 `flutter test`**），覆盖：
1. `ProfileMaterial` 在 `solid` / `frosted` / `liquidGlass`（含 `elevated: true`）三种模式下均正常渲染且无异常，`frosted` / `liquidGlass` 包含 `BackdropFilter`。
2. `SymfoniumFloatingBar` 在 `liquidGlass` 模式下三种布局（`pcStandard` / `topProgress` / `symfoniumCompact`）均可正常渲染且不溢出、点击回调正常。
3. `CompactSearchField` 与 `CelesteDialog` 在 `liquidGlass` 模式下包裹 `ProfileMaterial` 且正常渲染。

---

## 3. 交付汇报格式
完成后请简明列出：
1. 修改/新增的所有文件路径与关键改动摘要；
2. 静态自检结论（确认无语法/导入/类型错误，且未改动无关文件、未执行 git commit）。
