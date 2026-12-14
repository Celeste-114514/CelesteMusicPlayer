# TASK: 第 7 包 — Symfonium 五层积木式高度自由外观引擎（1F~5F 全链路重构 + 7 套真 JSON 深度解析与正在播放页编排）

## 多 Agent 协作与防错红线（最高优先级，违反即任务失败）

1. **严禁触碰无关文件与用户真实曲库**：工作区存在其他未提交文件，仅允许新增/修改本任务单明确列出的 `ui-flutter/` 文件；**严禁 `git commit`**，严禁修改任何 C# 文件或用户本地音乐目录。
2. **默认出厂外观（`UiProfile()` 无参构造）100% 零漂移**：
   - 用户明确要求默认主页、左下角 3 个常驻图标（音效处理/标签工作台/设置）与默认播放体验不得意外走样！
   - `UiProfile()` 默认值必须完全保持现有出厂行为（例如 `themeMode: 'dark'`, `colorSource: 'defaultBlue'`, `seedColorValue: 0xff5b8cff`, `miniBarLayout: 'pcStandard'`, `seekBarStyle: 'waveform'`, `nowPlayingCoverRadius: 50`, `nowPlayingCoverRotate: true`, `nowPlayingPaneLayout: 'twoPaneSwitch'`，且默认播放页右栏可见积木顺序严格等价于现有的 `titleBlock → seekBar → mainControls → bottomBar`）。
3. **既有测试 100% 向后兼容（一条断言都不许破）**：
   - `test/pack3_customizer_test.dart`、`test/pack5_fixes_test.dart`、`test/pack6_presets_tray_windows_test.dart`、`test/settings_split_test.dart`、`test/celeste_dialog_test.dart`、`test/fluideq_studio_test.dart` 中的**所有既有测试与断言必须一字不改全部通过**！
   - 特别注意 `pack6_presets_tray_windows_test.dart` 第 146~206 行对 `builtInThemePresets` 7 套预设既有字段（`id`, `surfaceMaterial`, `seedColorValue`, `cornerRadius`, `seekBarStyle`, `miniBarLayout`, `lyricMainSize`, `lyricBold`, `lyricCentered`, `lyricLineSpacing`, `themeMode`, `highContrast`, `dynamicNowPlayingColor`, `miniBarFloating`, `nowPlayingBgBlur`）的精确断言：**保留这些既有字段原值不变**，在此基础上为这 7 套预设补齐本任务新增的五层正在播放页/底栏缩进/背景保护罩/胶囊/积木顺序参数！
   - 特别注意 `pack3_customizer_test.dart` 第 216~384 行对 `InterfaceCustomizerPage` 5 个分类标签（`'主题与材质'`, `'导航与首页'`, `'底栏与播放页'`, `'媒体库与详情'`, `'歌词外观'`）、开关文案（`'高对比度'`, `'导航轨放右侧'`, `'悬浮胶囊底栏'`, `'曲目编号'`, `'主歌词加粗'`）、预览文本 `'星光落在窗边'` 以及 `NowPlayingOverlay` 中 `ValueKey('rotating-disc')` 点击切歌词、`showAudioQualityBadge: false` 时不出现 `'无损'` 的精确断言：**全部严格保留**！

---

## 架构目标：把扁平开关升级为「Symfonium 五层积木式外观系统」

基于 `C:\Users\MSI\Downloads\` 下 7 份真实 Symfonium 导出 JSON（涵盖 v16 `schemaVersion: 1` 的 Qobuz / Stellar Material / Samsung Music / TIDAL，以及 v14~v15 Schema 的 Symphi 双胶囊 / Spotie / Apple Music），将 Celeste 外观系统构建为 **5 层清晰架构 + 2 种通用原子插槽**。

涉及文件：
- **新增**：`ui-flutter/lib/models/symfonium_template.dart`（5F 动态字符串与条件公式引擎）
- **修改**：
  1. `ui-flutter/lib/models/ui_profile.dart`（五层结构化视图访问器、新增五层字段校验与持久化、深度兼容 v16/v15 双 Schema 的 Symfonium JSON 导入器、补全 7 套内置预设的播放页与骨架参数）
  2. `ui-flutter/lib/theme/symfonium_theme.dart` & `ui-flutter/lib/widgets/profile_material.dart`（1F 字体族群与色板微调 + 2F 纯色/磨砂/液态玻璃材质与可读性保护遮罩组件）
  3. `ui-flutter/lib/widgets/symfonium_widgets.dart` & `ui-flutter/lib/main.dart`（3F 迷你播放条水平缩进 `miniBarMarginH`、进度条形态 `miniBarProgressStyle` 与表面材质联动）
  4. `ui-flutter/lib/pages/now_playing_overlay.dart`（2F 四种背景渲染+四种防晃眼保护罩、3F 双舱切换/PC宽屏三舱同屏/单列居中骨架、4F 可自由重排显隐的 7 大播放页积木垂直栈 `nowPlayingBlockOrder`、5F 主控按钮外壳样式+底栏工具槽选配+动态音质胶囊模板渲染）
  5. `ui-flutter/lib/pages/interface_customizer_page.dart`（可视化五层自定义控制面板：新增字体、背景与保护罩、底栏水平缩进与进度形态、播放页分舱模式、**播放页积木拖拽重排与显隐**、底栏工具槽开关、音质徽章公式模板与实时预览）
- **新增测试**：`ui-flutter/test/pack7_symfonium_5layer_test.dart`

---

## 五层逐层详细规格

### 第 1 层（1F · 全局底盘层 `ThemeLayerView`）
在 `UiProfile` 中新增字段（带严格默认值与校验）并提供只读分层视图 `ThemeLayerView get themeLayer`：
- `fontFamilyChoice`：`['system', 'sans', 'geometric', 'mono']`，默认 `'system'`。
  - `'system'` → `'Microsoft YaHei UI'`
  - `'sans'` → `'Segoe UI Variable'`（fallback `['Segoe UI', 'Inter', 'Microsoft YaHei UI']`，对应 TIDAL / Spotie / Apple Music）
  - `'geometric'` → `'Bahnschrift'`（fallback `['Outfit', 'Segoe UI', 'Microsoft YaHei UI']`，对应 Qobuz 硬朗几何风）
  - `'mono'` → `'Consolas'`（fallback `['Microsoft YaHei UI']`，录音室参数风）
  - 在 `SymfoniumPalette.toTheme()` 中应用对应 `fontFamily` 与 `fontFamilyFallback`（保证中文永不乱码或缺字）。

### 第 2 层（2F · 材质与保护罩层 `MaterialLayerView`）
在 `UiProfile` 中新增字段并提供 `MaterialLayerView get materialLayer`：
- `nowPlayingBgStyle`：`['aurora', 'flatAccent', 'coverBlur', 'glow']`，默认 `'aurora'`（保持现有三层弥散光晕默认外观）：
  - `'aurora'`：现有三层径向弥散光晕；
  - `'flatAccent'`（对应 Qobuz / Stellar / TIDAL 的 `style: "flat"`）：以封面强调色/主色与暗底平滑融合的纯净平面氛围底；
  - `'coverBlur'`（对应 Symphi / Apple Music 的封面高斯模糊背景）：在底层铺满当前曲目真实 `CoverImage`（放大 `1.18` 防白边）并叠加 `ImageFilter.blur`；无封面时优雅回退至 `'aurora'`；
  - `'glow'`（对应 Samsung Music 的 `style: "glow"`）：纯暗底中央放射状封面聚光辉光。
- `nowPlayingProtection`（可读性保护遮罩）：`['none', 'solid', 'verticalBottom', 'verticalTop']`，默认 `'none'`：
  - `'solid'`：全屏均匀暗色保护层（按 `nowPlayingProtectionOpacity` 百分比压暗）；
  - `'verticalBottom'`（对应 Stellar Material `vertical-bottom`）：从上透明向下加权压暗渐变，强化下半截控制区可读性；
  - `'verticalTop'`（对应 Samsung Music `vertical-top`）：顶部向下渐变压暗；
  - `'none'`：不额外叠加保护层。
- `nowPlayingProtectionOpacity`：`0 ~ 90`（`double`，默认 `35`）。
- 在 `profile_material.dart` 中新增可复用的 `ProtectionScrim` 小组件（或静态构建方法），并确保 `ProfileMaterial` 支持可选 `surfaceModeOverride` 参数。

### 第 3 层（3F · 窗口与导航骨架层 `ShellLayerView`）
在 `UiProfile` 中新增字段并提供 `ShellLayerView get shellLayer`：
- **迷你播放条几何捏脸（还原 Symfonium `compact.layout`）**：
  - `miniBarMarginH`：`0 ~ 180`（`double`，默认 `10`）。当 `miniBarFloating == true` 时，控制悬浮底栏左右两侧水平缩进像素（例如 Symphi 双胶囊设为 `96` 呈现短胶囊，Stellar 设为 `100`，TIDAL 设为 `40`，Qobuz 设为 `24`，Samsung 设为 `0` 满宽大药丸）。注意：在窄屏下自动 `clamp` 确保底栏最小可用宽度 `>= 320px`，绝不发生 `RenderFlex overflow`！
  - `miniBarProgressStyle`：`['fill', 'bottomLine', 'topLine', 'none']`，默认 `'fill'`（仅对 `symfoniumCompact` 胶囊底栏控制背景进度渲染方式：`fill` 为经典动态色块填充+顶部拖动热区；`bottomLine` 如 Qobuz 关掉背景色块改为底缘高亮细进度线+保留顶部热区；`topLine` 仅顶部亮色进度线；`none` 如 Samsung/TIDAL 隐藏进度线保持纯净药丸，仍保留拖动热区）。
  - 同时将 `miniBarCornerRadius` 上限从 `(8, 32)` 放宽到 `(4, 64)`（默认仍为 `14`！向后兼容所有 `8~32` 旧值，同时支持 Qobuz 的 `5` 硬方角与 Samsung `64` / Stellar `56` / TIDAL `62` 满圆角药丸！）。
- **桌面端正在播放详情页分舱骨架**：
  - `nowPlayingPaneLayout`：`['twoPaneSwitch', 'threePaneStudio', 'centeredStack']`，默认 `'twoPaneSwitch'`：
    - `'twoPaneSwitch'`（默认）：左舱显示大封面（点击 `ValueKey('rotating-disc')` 或点左下角按钮丝滑切换为歌词），右舱显示控制区垂直栈；
    - `'threePaneStudio'`（桌面宽屏三舱工作台）：当可用宽度 `>= 1080px` 时，**左舱常驻封面 + 中舱常驻实时同步歌词 + 右舱常驻控制垂直栈**（三舱同屏无需来回切！宽度 `< 1080px` 时自动回退为 `twoPaneSwitch` 防拥挤溢出）；
    - `'centeredStack'`（单列居中沉浸）：上方居中封面（或切歌词），下方居中限宽（`maxWidth: 620`）渲染控制垂直栈，还原竖屏 Symfonium 经典居中海报感。
  - `nowPlayingLeftPanePercent`：`35 ~ 58`（`double`，默认 `48`，控制双舱模式下左舱宽度权重占比）。

### 第 4 层（4F · 楼层积木排队层 `LayoutOrderLayerView`）
在 `UiProfile` 中新增播放页积木重排配置并提供 `LayoutOrderLayerView get layoutLayer`：
- 定义标准积木 ID 常量列表 `nowPlayingBlocks = ['topBar', 'titleBlock', 'qualityCapsule', 'seekBar', 'mainControls', 'volumeBar', 'bottomBar']` 及中文标签 `nowPlayingBlockLabels`：
  - `'topBar'`：`顶栏来源信息`（渲染播放来源标题/自定义模板 + 右侧收起按钮）
  - `'titleBlock'`：`曲目标题与收藏`（歌名、艺术家、专辑 + 红心收藏 + 更多菜单）
  - `'qualityCapsule'`：`独立音质胶囊行`（Symphi 双胶囊标志性的独立居中/左对齐音质规格徽章行）
  - `'seekBar'`：`进度波形与时间`（`CelesteSeekBar` + 左已播 / 中间可选内联音质 / 右剩余或总时长；注意：当 `qualityCapsule` 处于显示状态时，时间行中间不再重复渲染同一串音质文字，避免双份重复；当 `qualityCapsule` 隐藏且 `showAudioQualityBadge == true` 时，完全保持现有时间行中间音质文字！）
  - `'mainControls'`：`五键主播控排`（循环、上一首、主播放键、下一首、随机）
  - `'volumeBar'`：`常驻音量滑块`（启用显示后直接常驻在积木流中；隐藏时仍可由底栏音量图标弹出折叠音量条）
  - `'bottomBar'`：`快捷功能工具栏`（按 5F `nowPlayingBottomSlots` 渲染的底部工具图标排）
- `nowPlayingBlockOrder`：`List<String>`，校验时去重并自动将缺失的标准积木补齐到末尾，默认顺序：`['topBar', 'titleBlock', 'qualityCapsule', 'seekBar', 'mainControls', 'volumeBar', 'bottomBar']`。
- `nowPlayingHiddenBlocks`：`List<String>`（允许隐藏非核心积木；为防用户把播放键全关掉迷路，`'mainControls'` 与 `'titleBlock'` 不可被加入隐藏列表，若传入则自动剔除），**默认值：`['topBar', 'qualityCapsule', 'volumeBar']`** —— 这样默认 `UiProfile()` 可见积木正好是 `['titleBlock', 'seekBar', 'mainControls', 'bottomBar']`，与现有界面 100% 像素级一致！
- 在 `NowPlayingOverlay._buildRightControlColumn` 中，严格按照 `nowPlayingBlockOrder` 过滤掉 `nowPlayingHiddenBlocks` 后的顺序动态组装垂直栈（在 `mainControls` 前后合理插入弹性间距或紧凑间距，在小高度窗口或 `centeredStack` 下用 `LayoutBuilder` 保护，绝不出现纵向 `RenderFlex overflow`！）。

### 第 5 层（5F · 原子插槽与动态公式层 `SlotLayerView` + `SymfoniumStringFormatter`）
1. **新建 `ui-flutter/lib/models/symfonium_template.dart`**：
   - 实现纯 Dart、零外部依赖、带完整容错的 `SymfoniumStringFormatter.format(String template, Map<String, dynamic> vars)`：
   - **变量替换**（大小写不敏感）：支持 `%title%`, `%artist%`, `%album%`, `%album.title.raw%`, `%year%`, `%codec%`, `%format.codec%`, `%bitdepth%`, `%format.bitdepth%`, `%samplerate%`, `%format.samplerate%`（自动统一为 kHz 数值字符串，如 `96000` → `'96'`，`44100` → `'44.1'`，若本身已是 `< 1000` 如 `96` 则保持 `'96'`），`%bitrate%`, `%format.bitrate%`, `%channels%`, `%format.channels%`, `%position%`, `%player.position%`, `%duration%`, `%player.duration%`, `%bool1%`, `%bool2%`。
   - **Symfonium 条件块 `{%|条件表达式% 输出文本}`**：
     - 支持 `&&` 与 `||` 逻辑组合；
     - 支持运算符：`==`, `!=`, `>=`, `<=`, `>`, `<`（两边若可解析为数字则按数值比较，否则按去引号字符串比较）、`+=`（字符串包含，不区分大小写）、`-=`（字符串不包含）、`[] "min".."max"`（数值区间闭区间包含，如 `format.samplerate[]"40".."50"`）；
     - 条件成立时输出块内文本（并继续做 `%var%` 替换），不成立时输出空串。
   - **Symfonium 普通可选块 `{前缀 %var% 后缀}`**（不含 `%|`）：
     - 若块内引用的所有 `%var%` 均非空且非 `'0'`，则输出替换后的块文本；若任一 `%var%` 为空或 `'0'`，整个 `{...}` 静默隐藏输出空串！
   - **安全兜底**：遇到语法残缺或括号不匹配时绝不抛异常崩溃，原样安全清理输出，并对最终结果合并多余空白行、`trim()`。
2. **在 `UiProfile` 中新增 5F 插槽字段并提供 `SlotLayerView get slotLayer`**：
   - `mainControlButtonStyle`：`['circleAccent', 'roundedOutline', 'minimalFlat']`，默认 `'circleAccent'`：
     - `'circleAccent'`：默认 60×60 主题色圆形发光主播放键；
     - `'roundedOutline'`（对应 Qobuz `filled-outline` + `38%` 圆角）：圆角方形（圆角约 22px）半透明填充 + 描边高质感主播放键；
     - `'minimalFlat'`（对应 TIDAL / Apple Music）：无底框大号高对比纯粹图标键。
   - `qualityCapsulePill`：`bool`，默认 `false`（当为 `true` 时，无论是 `qualityCapsule` 独立行还是时间行中间的音质文字，均包裹在带半透明底板与细描边的圆角胶囊保护罩内，点击胶囊同样可弹出音频链路或切换简详读数！）。
   - `qualityBadgeTemplate`：`String`，默认 `''`（为空时沿用现有 `_qualityCenterLabel()` 默认文案如 `'无损'` / `'Hi-Res · 24/96kHz'`，保证旧测试 `find.text('无损')` 行为不变；非空时走 `SymfoniumStringFormatter.format(qualityBadgeTemplate, vars)` 实时渲染，若公式结果为空则回退默认文案）。
   - `topBarTitleTemplate`：`String`，默认 `'正在播放 · %album%'`（供 `topBar` 积木渲染，支持公式）。
   - `nowPlayingBottomSlots`：`List<String>`，候选动作池 `nowPlayingActionPool = ['sleep', 'output', 'quality', 'queue', 'lyrics', 'dsp', 'volume', 'favorite']`，默认 `['sleep', 'output', 'quality', 'queue', 'lyrics', 'dsp', 'volume']`（与现有底部 7 枚按钮完全一致！用户可在自定义中心勾选开启/关闭或增减 `'favorite'` 等槽位，至少保留 1 个或全空时自动隐藏底栏）。

---

## 深度升级 Symfonium JSON 导入器与 7 套内置预设

### 1. 升级 `UiProfileController.importFromJson`（兼容 v16 `schemaVersion: 1` 与 v14/15 旧 Schema）
在保持 `pack3_customizer_test.dart` 第 147~215 行既有导入测试 100% 通过（包括 `{"style":"{}"}` 仍抛 `FormatException`）的前提下，增强解析能力，使其导入 `C:\Users\MSI\Downloads\full_application_style_*.json` 全部 7 份真实文件时都能精准映射五层参数：
- **1F**：
  - `dark.mode`: `'on'` → `'dark'`, `'black'` / `'auto_black'` → `'amoled'`, `'off'` → `'light'`, `'auto'` → `'system'`。
  - `theme.color.palette`: `'Monochrome'` → `'monochrome'`, `'Neutral'` → `'neutral'`, `'Vibrant'` → `'vibrant'`, `'Expressive'` → `'expressive'`, `'TonalSpot'` / `'Fidelity'` → `'tonalSpot'`。
  - `theme.color.contrast`: `'high'` / `'very.high'` → `'high'`, `'low'` → `'low'`。
  - `theme.color.now.playing.style`: `'dominant'` / `'vibrant'` → `dynamicNowPlayingColor = true`。
  - `typography.custom` / `typography`: 含 `'Outfit'` → `fontFamilyChoice = 'geometric'`；含 `'Inter'` 或 `'IBM Plex'` → `fontFamilyChoice = 'sans'`；含 `'Mono'` → `'mono'`。
  - `theme.corner.size.custom`（数值 clamp 到 4~20）或旧版 `theme.corner.size` 枚举（1→6, 2→12, 3→16）。
- **2F**：
  - 解析 `style['d']['top.bar.background.effect']` 或 `navigation.background.effect`（JSON 字符串解包后看 `kind`）：`'GLASS'` → `surfaceMaterial = 'liquidGlass'`，`'BLUR'` → `'frosted'`，`'SOLID'` → `'solid'`。
  - 解析播放页背景：`portrait.background.style` 为 `'flat'` → `nowPlayingBgStyle = 'flatAccent'`，`'glow'` → `'glow'`；旧版 `portraitConfiguration.backgroundStyle` 为 `11` 或 `12` → `'coverBlur'`。
  - 解析播放页保护罩：`portrait.background.protection` 为 `'solid'` → `'solid'`，`'vertical-bottom'` → `'verticalBottom'`，`'vertical-top'` → `'verticalTop'`；不透明度读取 `protectionTransparencyPercent` 或 `backgroundProtectionTransparency`（clamp 到 0~90）。
- **3F**：
  - `home.rows` 与 `home.rows.hidden`：**同时支持分号 `';'` 与逗号 `','` 分隔字符串**（真实 Symfonium JSON 用的是分号 `';'`，如 `"s:icon;q:recentalbums;q:lastplayedalbums"`！）。
  - 迷你底栏：`compact.layout.margins.horizontalDp` 或 `compactConfiguration.playerMargins.horizontal` → 映射为 `miniBarMarginH`（×1.6 适配桌面宽度并 clamp 0~180）；`compact.layout.cornerRadiusDp` 或 `playerCornerRadius` → `miniBarCornerRadius`（clamp 4~64）；`compact.progress.style`: `'bottom'` → `miniBarProgressStyle = 'bottomLine'`, `'disabled'` → `'none'`。
- **4F**：
  - 解析 `portrait.controls.layout.order`（v16 数组，如 `['top-bar', ..., 'bottom-bar', 'progress', ...]`）：
    - 将 `'top-bar'` → `'topBar'`, `'progress'` → `'seekBar'`, `'main'` → `'mainControls'`, `'volume'` → `'volumeBar'`, `'bottom-bar'` → `'bottomBar'`, 首个可见的 `'control-text.*'` → `'titleBlock'`，按其在数组中出现的先后相对顺序重排 `nowPlayingBlockOrder`！
- **5F**：
  - 封面圆角：v16 `portrait.cover.presentation.shape.playing.customCorners.topStartPercent` 或旧版 `portraitConfiguration.coverArtRoundedCornerPercent` → `nowPlayingCoverRadius`（clamp 0~50，同时同步 `nowPlayingDiscStyle`: `== 50 ? 'disc' : 'square'`，注意不要覆盖已显式解析出的 `nowPlayingCoverRadius` 具体百分比，如 Qobuz 的 `3`、Samsung 的 `7`、TIDAL 的 `1`！检查 `UiProfile.fromJson` 第 103 行：`if (json['nowPlayingDiscStyle'] == 'square' && !json.containsKey('nowPlayingCoverRadius'))` 才设默认 `5`，防止显式传入的 `nowPlayingCoverRadius: 1` 或 `3` 被硬改写成 `5`！）。
  - 主按钮样式：若 `portrait.controls.main.slots` 中存在 `treatment == 'filled-outline'` → `mainControlButtonStyle = 'roundedOutline'`。
  - 胶囊与音质公式：若旧版 `controlText1.protection == 1` 或含 `%format.codec%` 公式 → 开启 `qualityCapsulePill = true` 并将 `'qualityCapsule'` 移出 `nowPlayingHiddenBlocks`，同时提取可安全运行的音质模板赋给 `qualityBadgeTemplate`！

### 2. 升级 7 套 `builtInThemePresets`（在不改动任何既有断言字段值的前提下注入五层灵魂！）
检查 `pack6_presets_tray_windows_test.dart` 第 150~205 行的既有断言字段，**那些字段保持原值不动**，额外为每套预设补入对应的五层正在播放页与骨架参数：
1. `studioFrosted`（源自 **Qobuz**）：补入 `'fontFamilyChoice': 'geometric'`, `'nowPlayingBgStyle': 'flatAccent'`, `'nowPlayingProtection': 'solid'`, `'nowPlayingProtectionOpacity': 40`, `'nowPlayingCoverRadius': 3`, `'nowPlayingCoverRotate': false`, `'mainControlButtonStyle': 'roundedOutline'`, `'miniBarCornerRadius': 8`, `'miniBarProgressStyle': 'bottomLine'`, `'nowPlayingHiddenBlocks': ['qualityCapsule']`（显示顶栏+常驻音量条）。
2. `deepSeaCapsule`（源自 **Symphi 双胶囊**）：补入 `'nowPlayingBgStyle': 'coverBlur'`, `'nowPlayingProtection': 'solid'`, `'nowPlayingProtectionOpacity': 47`, `'nowPlayingCoverRadius': 4`, `'nowPlayingCoverRotate': false`, `'miniBarMarginH': 96`, `'miniBarCornerRadius': 30`, `'qualityCapsulePill': true`, `'qualityBadgeTemplate': '{%|format.bitdepth>"16"%Hi-Res Lossless · %format.codec% (%format.bitdepth%-bit/%format.samplerate%kHz)}{%|format.bitdepth<="16"%CD Lossless · %format.codec%}'`, `'nowPlayingBlockOrder': ['qualityCapsule', 'titleBlock', 'seekBar', 'mainControls', 'bottomBar', 'topBar', 'volumeBar']`, `'nowPlayingHiddenBlocks': ['topBar', 'volumeBar']`。
3. `emeraldContrast`（源自 **Spotie**）：补入 `'fontFamilyChoice': 'sans'`, `'paletteStyle': 'neutral'`, `'nowPlayingBgStyle': 'coverBlur'`, `'nowPlayingProtection': 'verticalBottom'`, `'nowPlayingProtectionOpacity': 55`, `'nowPlayingCoverRadius': 4`, `'nowPlayingCoverRotate': false`, `'miniBarMarginH': 48`, `'miniBarCornerRadius': 30`。
4. `crimsonImmersive`（源自 **Apple Music**）：补入 `'fontFamilyChoice': 'sans'`, `'nowPlayingBgStyle': 'coverBlur'`, `'nowPlayingProtection': 'solid'`, `'nowPlayingProtectionOpacity': 28`, `'nowPlayingCoverRadius': 4`, `'nowPlayingCoverRotate': false`, `'miniBarFloating': false`, `'mainControlButtonStyle': 'minimalFlat'`, `'nowPlayingHiddenBlocks': ['topBar', 'qualityCapsule']`（常驻音量条显示）。
5. `stellarWaveform`（源自 **Stellar Material**）：补入 `'fontFamilyChoice': 'sans'`, `'nowPlayingBgStyle': 'flatAccent'`, `'nowPlayingProtection': 'verticalBottom'`, `'nowPlayingProtectionOpacity': 75`, `'nowPlayingCoverRadius': 4`, `'nowPlayingCoverRotate': false`, `'miniBarMarginH': 100`, `'miniBarCornerRadius': 56`, `'miniBarProgressStyle': 'none'`, `'nowPlayingBlockOrder': ['titleBlock', 'topBar', 'seekBar', 'bottomBar', 'volumeBar', 'mainControls', 'qualityCapsule']`, `'nowPlayingHiddenBlocks': ['qualityCapsule']`。
6. `ultraBlackHalo`（源自 **Samsung Music**）：补入 `'nowPlayingBgStyle': 'glow'`, `'nowPlayingProtection': 'verticalTop'`, `'nowPlayingProtectionOpacity': 35`, `'nowPlayingCoverRadius': 7`, `'nowPlayingCoverRotate': false`, `'miniBarMarginH': 0`, `'miniBarCornerRadius': 64`, `'miniBarProgressStyle': 'none'`, `'nowPlayingBlockOrder': ['topBar', 'titleBlock', 'bottomBar', 'seekBar', 'mainControls', 'volumeBar', 'qualityCapsule']`, `'nowPlayingHiddenBlocks': ['volumeBar', 'qualityCapsule']`。
7. `pureBlackHiFi`（源自 **TIDAL**）：补入 `'fontFamilyChoice': 'sans'`, `'nowPlayingBgStyle': 'flatAccent'`, `'nowPlayingProtection': 'none'`, `'nowPlayingCoverRadius': 2`, `'nowPlayingCoverRotate': false`, `'mainControlButtonStyle': 'minimalFlat'`, `'miniBarMarginH': 40`, `'miniBarCornerRadius': 62`, `'miniBarProgressStyle': 'none'`, `'qualityCapsulePill': true`, `'nowPlayingBlockOrder': ['titleBlock', 'seekBar', 'mainControls', 'qualityCapsule', 'topBar', 'bottomBar', 'volumeBar']`, `'nowPlayingHiddenBlocks': ['volumeBar']`。

---

## 可视化自定义中心（`InterfaceCustomizerPage`）增强要求

保持原有 5 个顶部分类 Chip 文案不变（`'主题与材质'`, `'导航与首页'`, `'底栏与播放页'`, `'媒体库与详情'`, `'歌词外观'`），在对应页签按五层逻辑清晰分组（注意不在彩色 `Container` 里直接裸放 `ListTile`/`SwitchListTile`，外层已有 `ProfileMaterial` 卡片包裹 `Material`）：
1. **Tab 0（主题与材质 — 1F & 2F）**：
   - 在现有配色与材质基础上，增加 **「全局字体风格」**（系统雅黑 / 现代无衬线 / 几何硬朗 / 录音室等宽）。
2. **Tab 2（底栏与播放页 — 2F & 3F & 4F & 5F 核心升级）**：
   - **卡片 A · 悬浮底栏骨架（3F）**：保留现有 `底栏布局模式`、`悬浮胶囊底栏`、`底栏圆角`（范围升级 `4 ~ 64`），新增 `底栏左右缩进`（`0 ~ 180`）与 `胶囊进度样式`（动态填充 / 底缘细线 / 顶缘细线 / 纯净隐藏）。
   - **卡片 B · 正在播放骨架与背景保护罩（2F & 3F）**：新增 `播放页分舱骨架`（双舱封面切歌词 / PC 三舱同屏工作台 / 单列竖向居中）、`左舱宽度占比 %`（`35 ~ 58`）、`播放页背景渲染`（弥散光晕 / 平面强调色 / 真实封面模糊 / 中心聚光辉光）、`可读性保护遮罩`（无 / 全屏压暗 / 底部渐变压暗 / 顶部渐变压暗）+ `遮罩浓度 %`（`0 ~ 90`），保留现有 `进度条`、`封面旋转`、`封面圆角 %`、`背景模糊`。
   - **卡片 C · 播放页积木楼层编排（4F）**：使用 `ReorderableListView`（`shrinkWrap: true, physics: NeverScrollableScrollPhysics()`）展示 `nowPlayingBlockOrder` 7 大积木，支持拖拽上下换顺序 + 左侧眼睛按钮切换显隐（`titleBlock` 与 `mainControls` 常亮锁死防误关）+ 一键「重置播放页积木顺序」。
   - **卡片 D · 原子插槽与动态音质公式（5F）**：
     - `主播放键外壳`（圆形发光 / 圆角描边块 / 极简纯图标）；
     - `音质胶囊底板开关`（`qualityCapsulePill`）与现有 `显示音质徽章`；
     - `音质动态公式模板`：提供 3 个快捷模板胶囊按钮（`默认智能分级` / `Symphi 双胶囊完整规格` / `极简编码采样率`）+ `TextFormField` 允许输入 `%codec%`、`{%|format.bitdepth>"16"%...}` 公式，并在下方实时显示用示例曲目（`FLAC · 24-bit / 96kHz`）计算出的预览效果！
     - `底部工具栏插槽开关`（`FilterChip` 多选控制 `nowPlayingBottomSlots` 中的 8 个动作开关）。

---

## 验收与测试要求

新增 `ui-flutter/test/pack7_symfonium_5layer_test.dart`，全面覆盖：
1. **5F 动态公式引擎单元测试**：覆盖 `%title%`、`%format.samplerate%`（96000Hz→96kHz）、`{可选块空值隐藏}`、以及 Symphi JSON 风格的多条件 `{%|format.codec+="flac" && format.samplerate>"50" && format.bitdepth>"23"% Ultra Hi-Res}`、`[]` 区间运算、非法残缺括号不崩溃兜底。
2. **五层模型与默认值零漂移断言**：验证 `UiProfile()` 默认 `nowPlayingVisibleBlocks` 严格为 `['titleBlock', 'seekBar', 'mainControls', 'bottomBar']`，分层访问器 `themeLayer / materialLayer / shellLayer / layoutLayer / slotLayer` 字段一致，磁盘与 JSON 往返无损。
3. **7 份真实 Symfonium JSON 文件实测导入测试**：在测试中检测若 `C:\Users\MSI\Downloads\full_application_style_*.json` 存在则逐一真实读取导入（同时内置一份 v16 Qobuz/Samsung 精简夹具与一份 v15 Symphi 分号 `home.rows` + 公式夹具保证离线可测），验证分号 `home.rows`、液态玻璃 `GLASS`、底栏圆角 `64`、播放页积木重排（如 `bottomBar` 排在 `seekBar` 前）、封面圆角 `3%`/`1%` 不被 `square` 覆盖等全部精准映射！
4. **正在播放页与自定义中心 Widget 测试**：
   - 验证 `NowPlayingOverlay` 在切换 7 套内置预设（含 `deepSeaCapsule` 独立音质胶囊置顶、`ultraBlackHalo` 工具栏前置、`stellarWaveform` 主按钮置底、以及 `threePaneStudio` 1400×1000 宽屏三舱同屏显示封面+歌词+控制区、窄窗 800×900 自动退回双舱）时**全部正常渲染且 `tester.takeException()` 为 `null`（零溢出）**！
   - 验证 `InterfaceCustomizerPage` 中拖拽重排播放页积木顺序、切换音质公式快捷模板实时预览正常生效。
5. 确保 `pack3_customizer_test.dart`、`pack5_fixes_test.dart`、`pack6_presets_tray_windows_test.dart` 等全部既有测试套件 100% 通过！
