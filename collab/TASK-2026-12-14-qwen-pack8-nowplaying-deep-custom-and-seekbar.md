# TASK: 第 8 包 — 修复全页面底栏进度条违和感 + 正在播放详情页 Symfonium 级深度自定义与 7 套预设强差异化重塑

## 执行铁律（最高优先级）
1. **沙箱提速铁律**：你在沙箱内写完代码后，**只需运行 `C:\flutter\bin\dart.exe analyze lib` 确认 0 错误即可立即结束汇报**！**绝对不要**在沙箱内运行 `flutter test` 或手动折腾 `flutter_tester` / `frontend_server`（外部指挥官会在宿主直接跑真实 `flutter.bat test` 与 Windows Release 编译）。
2. **防回归红线**：
   - 不碰无关文件、不碰 C#、**禁止 `git commit`**。
   - 默认 `UiProfile()` 无参构造保持现有默认主页与左下角导航轨不变。
   - 既有测试 `pack3_customizer_test.dart`、`pack5_fixes_test.dart`、`pack6_presets_tray_windows_test.dart`、`pack7_symfonium_5layer_test.dart` 的所有既有断言必须 100% 继续通过（特别注意：`pack5_fixes_test.dart` 第 191~198 行断言 `topProgress` 底栏内仍存在 `find.byType(CelesteSeekBar)` 且宽度 `> 1500`；`pack6_presets_tray_windows_test.dart` 第 146~205 行对 7 套预设既有字段值的断言不得改动原值！）。

---

## 问题一根因与彻底修复：其他页面底栏播放进度条严重不协调（基于用户实机截图复盘）

### 截图暴露的 4 个根因
1. `_barSeekBar`（`symfonium_widgets.dart:656`）调用 `CelesteSeekBar` 时未传 `peaks`（为空列表），而 `CelesteSeekPainter.paint`（`celeste_seek_bar.dart:110`）写了 `style == 'waveform' && peaks.isEmpty ? 'wave' : style` —— 导致默认的 `waveform` 在底栏全部退化成了振幅高达 `10px` 的巨型卡通正弦波浪线！
2. 在 `topProgress`（顶部通栏进度条模式，如 `纯黑 HiFi` 预设）下，`miniBarCornerRadius` 被设到了 `62`（半圆大药丸），而顶部又塞了一条 `14px` 高的巨型正弦波浪线，波浪线左右两端直接撞上大圆角被斜着截断，且紧贴下方封面毫无呼吸感！
3. `CelesteSeekPainter.paint` 第 121 行写了 `canvas.drawCircle(point((hoverRatio ?? progress) * size.width), 5, pen..color = activeColor)` —— 鼠标只要悬停在进度条任意位置，**实心主进度圆点竟然瞬移到了鼠标位置，和左侧已播放色线彻底脱节**（截图里黄色波浪停在 21%，实心黄点却悬空飘在 69% 音质徽章上方）！
4. `wave` 样式从 0% 到 100% 全程都在剧烈扭动，不符合 Material 3 / Symfonium 原生波浪进度条美学（正宗 M3 波浪条**只有左侧已播放段柔和微浪，右侧未播放段必须是平静直线**）。

### 进度条与底栏修复要求（`celeste_seek_bar.dart` + `symfonium_widgets.dart`）
1. **重塑 `CelesteSeekBar` 与 `CelesteSeekPainter`（`ui-flutter/lib/widgets/celeste_seek_bar.dart`）**：
   - 新增可选参数 `bool edgeTrack = false`（专为 `topProgress` 底栏顶缘内嵌通栏进度条设计）与 `bool showReflection = false`（专为播放页声波镜像倒影设计）。
   - **修复悬停圆点脱节 Bug**：
     - 实心主指针（圆点或竖向胶囊）**永远严格锚定在 `progress * size.width`**！
     - 当 `hoverRatio != null` 时，仅在 `hoverRatio * size.width` 处绘制一枚**低透明度预览光标环/细竖线**（`activeColor.withValues(alpha: 0.32)`），绝不把实心主圆点移走！
   - **升级 4 种精致进度条样式（`style` 支持 `'basic'`, `'thickCapsule'`, `'wave'`, `'waveform'`）**：
     - 当 `edgeTrack == true` 时（无论全局 `seekBarStyle` 是什么）：统一绘制**贴合顶缘的极简现代线性进度带**——平时紧贴顶部 `y = 0..3px`（悬停时平滑增厚到 `5px`），未播段 `Colors.white.withValues(alpha: 0.14)`，已播段 `activeColor`，仅在悬停时于 `progress` 处浮现精致小圆点、于 `hoverRatio` 处显示半透明预览点。彻底消灭顶缘波浪线撞圆角奇观！（因为仍是 `CelesteSeekBar` 实例且占满宽度，`pack5_fixes_test.dart` 的 `find.byType(CelesteSeekBar)` 与 `width > 1500` 100% 兼容通过！）
     - `'basic'`（精致细滑轨）：`3px` 圆角直线滑轨 + `progress` 处 `4.5px` 半径精致实心圆点（外圈带 `10px` 柔和微光晕）。
     - `'thickCapsule'`（Apple Music 标志性无圆点粗胶囊滑轨）：高度 `7px`（悬停时 `9px`）的圆角胶囊轨道（`RRect` 圆角 `4.5px`），内部左侧按 `progress` 裁切填充高亮 `activeColor`，**无突兀外露圆点**，极简高级。
     - `'wave'`（正宗 Material 3 / Symfonium 灵动波浪）：
       - **仅左侧已播放段（`0 .. progressX`）绘制柔和优雅的正弦波**（振幅根据高度自适应：`math.min(2.6, size.height * 0.15)`，波长约 `26px`，线宽 `2.8px`）；
       - **右侧未播放段（`progressX .. size.width`）绘制干净平直的水平细线**（`y = midY`，线宽 `2.5px`）；
       - 在分界点 `progressX` 处绘制一枚 **Material 3 标志性圆角竖向胶囊指针**（宽 `4px`，高 `math.min(16.0, size.height * 0.62)`，圆角 `2px`）！
     - `'waveform'`（72 段柱状音频声波）：
       - 若传入 `peaks` 为空（例如在 `pcStandard` 底栏中），**绝不退化为 `'wave'` 正弦波**！而是基于确定性温和包络生成平顺克制的静态微柱状纹理（或在高度 `<= 24` 的紧凑底栏中限制柱高为 `3..13px`、柱宽 `2.2px`），既精致协调又保持声波质感！
       - 当 `showReflection == true` 且高度 `>= 36` 时（播放页开启声波倒影）：上半区 `68%` 绘制主声波柱，下半区 `28%`（留 `2px` 间隙）绘制透明度 `0.26 → 0.04` 向下衰减的**镜像声波倒影**（还原 Symfonium `Symphi` / `Stellar` 的招牌 `sliderBarReflection`）！
2. **协调底栏圆角与内边距（`ui-flutter/lib/widgets/symfonium_widgets.dart`）**：
   - 在 `_barShell` 中：当 `widget.layout == 'topProgress'` 时，将实际渲染圆角优雅限制为 `math.min(widget.cornerRadius, 16.0)`（顶缘带通栏直线进度条的底栏配 `8~16px` 现代卡片圆角最协调，绝不出现 62px 半圆切掉顶缘进度条）；当 `widget.layout == 'pcStandard'` 时限制在 `math.min(widget.cornerRadius, 24.0)`；`symfoniumCompact` 极简胶囊模式完整支持 `4..64` 任意药丸大圆角！
   - 在 `_pcStandardBar` 中：将中间进度条高度设为紧凑协调的 `18px`，并向 `_barSeekBar` 传入基于 `widget.playback.trackId` 生成的稳定微波形 `peaks`，彻底消除 `pcStandard` 底栏出现突兀大波浪的问题。

---

## 问题二根因与重塑：正在播放详情页深度自定义 & 7 套预设一眼看出强烈风格差异

### 为什么之前切换 7 套预设在播放页看不出明显区别？
1. 7 套预设全都用了同一套 `twoPaneSwitch` 左右对半分栏、无卡片裸悬浮文字、标题前全都写死同一个白色 `[C]` 小方块、全都渲染差不多的 `#131921` 灰蓝底色、同一排 5 个圆形图标！
2. Symfonium 播放页真正拉开视觉差距的高自由度维度（控制舱卡片外壳/双胶囊容器、背景纯黑/Spotify顶部渐变/高饱和封面模糊、封面黑胶唱盘/四角叠加胶囊角标、文字左对齐vs居中对齐與字号尺度、无圆点粗胶囊进度条/声波镜像倒影/时间左右内联、M3 Expressive 宽药丸播放键/Spotify纯白实心圆键+激活绿点、额外自定义公式文本行、底部悬浮工具胶囊坞）还没有开放！

### 新增/扩展 `UiProfile` 正在播放页深度自定义字段（`ui-flutter/lib/models/ui_profile.dart`）
全部带默认值（**保证默认 `UiProfile()` 外观与既有测试 100% 不变**），并加入 `toJson` / `fromJson` 校验与分层视图：
1. **分舱骨架 `nowPlayingPaneLayout`** 扩展为 4 种：`['twoPaneSwitch', 'threePaneStudio', 'centeredStack', 'splitReversed']`（默认 `'twoPaneSwitch'`；新增 `'splitReversed'`：左控制舱 + 右巨幅封面海报舱）。
2. **控制区容器外壳 `nowPlayingDeckStyle`**：`['none', 'frostedCard', 'doubleCapsule', 'expressiveBlocks']`，默认 `'none'`：
   - `'none'`：纯净无框悬浮（默认 / Apple / Spotify / TIDAL）；
   - `'frostedCard'`：整块圆角磨砂毛玻璃控制舱卡片（带半透明底板、高光细描边与柔和内边距，Qobuz 录音室风）；
   - `'doubleCapsule'`：**正宗 Symphi 双胶囊上下分舱容器**——将控制区拆成上下两枚独立大圆角（`26px`）半透明磨砂胶囊卡：上胶囊承载「标题/副文本/音质徽章」，下胶囊承载「进度声波 + 主播控 + 工具栏」；
   - `'expressiveBlocks'`：Material 3 Expressive 分组色调卡片（标题组与控制组各自拥有独立柔和容器色块，Stellar Material 风）。
3. **背景画布 `nowPlayingBgStyle`** 扩展为 6 种：`['aurora', 'pureBlack', 'topGradient', 'coverBlur', 'glow', 'flatAccent']`（默认 `'aurora'`）：
   - `'pureBlack'`：**真 `#000000` 纯黑 OLED 画布**（绝不混入 `#131921` 灰蓝底！）；
   - `'topGradient'`：**Spotify 经典纵向渐变**（顶部 `0.0 → 0.58` 由浓郁封面主色平滑过渡到底部 `#0F1012` 深黑底）；
   - `'coverBlur'`：**Apple Music 鲜活高饱和封面大图模糊**（底层铺满真实封面放大 `1.22` + 高斯模糊，叠加一层 `fill.withValues(alpha: 0.25)` 提亮色彩饱和度，无封面时用高饱和三色流光兜底）；
   - `'glow'`：**Samsung 纯黑 `#030406` 画布 + 封面所在方位高饱和径向霓虹光晕（`alpha: 0.68`）**；
   - `'flatAccent'`：深邃封面色平面染色录音室暗底。
4. **封面造型与四角叠加角标槽**：
   - `nowPlayingCoverStyle`：`['standard', 'vinylRecord', 'floating3D']`，默认 `'standard'`：
     - `'vinylRecord'`：外圈渲染精致黑胶同心圆沟槽纹理环 + 中心封面圆标 + 中心唱盘轴孔；
     - `'floating3D'`：封面带同色系彩色弥散长投影（`accent.withValues(alpha: 0.42), blurRadius: 56, offset: Offset(0, 20)`）。
   - `nowPlayingCoverOverlays`：`List<String>`，候选池 `['lyricsBtn', 'qualityCorner', 'favoriteCorner']`，默认 `['lyricsBtn']`（保持默认仅左下角歌词切换圆钮！勾选 `'qualityCorner'` 时在封面右上角叠放一枚精致毛玻璃音质胶囊；勾选 `'favoriteCorner'` 时在封面右下角叠放半透明红心圆钮）。
5. **标题排版、对齐与额外自定义公式行（5F `TextSlot` 扩展）**：
   - `nowPlayingTextAlign`：`['start', 'center']`，默认 `'start'`（设为 `'center'` 时，标题、艺术家、专辑、独立音质胶囊、额外公式行全部优雅居中排版！）。
   - `nowPlayingTitleScale`：`0.85 ~ 1.35`（`double`，默认 `1.0`，缩放标题/副标题字号）。
   - `nowPlayingShowTitlePrefixBadge`：`bool`，默认 `true`（默认保持标题前小角标兼容旧习惯，但文案可根据音质智能显示 `HR` / `DSD` / `C`；在 7 套流媒体预设中可设为 `false` 彻底去掉标题前多余白方块！）。
   - `nowPlayingExtraTextTemplate`：`String`，默认 `'%album%{ • %year%}'`；并在 `nowPlayingBlocks` 中新增积木 `'extraText'`（中文标签 `'自定义副文本公式行'`，默认放入 `defaultNowPlayingHiddenBlocks = ['topBar', 'qualityCapsule', 'extraText', 'volumeBar']`，确保默认 `UiProfile().nowPlayingVisibleBlocks` **依然严格等于 `['titleBlock', 'seekBar', 'mainControls', 'bottomBar']`**，不破 `pack7` 既有测试！）。
6. **进度条高级选项与主播控/底栏造型**：
   - `seekBarStyle` 校验列表扩展为 `['basic', 'thickCapsule', 'wave', 'waveform']`（默认 `'waveform'`）。
   - `nowPlayingSeekReflection`：`bool`，默认 `false`（开启声波/波浪底部镜像倒影）。
   - `nowPlayingTimeInline`：`bool`，默认 `false`（开启后已播时间与剩余时间直接排在进度条左右两端同一行：`01:04  [━━━━━━]  -03:20`，录音室与三星 OneUI 标志性排版！）。
   - `mainControlButtonStyle` 扩展为 5 种：`['circleAccent', 'whiteContrast', 'm3Expressive', 'roundedOutline', 'minimalFlat']`（默认 `'circleAccent'`）：
     - `'whiteContrast'`：纯白实心高对比圆形大播放键（黑/深色三角图标）+ 随机/循环激活时下方亮起 `4px` 主题色状态小圆点（Spotify / TIDAL 招牌细节）；
     - `'m3Expressive'`：`86×56` 宽胶囊药丸主播放键 + `48×48` 圆角软方块（`borderRadius: 16`, 半透明色调底板）包裹上下曲按钮（Symfonium v16 / Stellar Material 招牌造型）；
     - `'roundedOutline'`：主播放键与上下曲均带圆角描边半透明方块外壳（Qobuz 器材感）；
     - `'minimalFlat'`：无底框超大号（主键 `46px`、上下曲 `36px`）纯粹图标组（Apple Music 极简风）。
   - `nowPlayingBottomBarCapsule`：`bool`，默认 `false`（开启后底部工具图标排包裹在一条半透明毛玻璃圆角悬浮坞胶囊内）。

---

## 重新调校 7 套内置预设的播放页组合（一眼切换出 7 种截然不同的播放器！）

**严守铁律**：`pack6_presets_tray_windows_test.dart` 第 150~205 行断言过的既有字段值（如 `id`、`seedColorValue`、`cornerRadius`、`seekBarStyle`、`miniBarLayout`、`lyricMainSize` 等）**一个字都不许改**！在此前提下，用上面的深度字段把 7 套预设的正在播放页拉开强烈视觉反差：

1. **`studioFrosted`（录音室磨砂 · Qobuz）**：
   - 保持既有断言字段不变；
   - 播放页：`nowPlayingBgStyle: 'flatAccent'`, `nowPlayingDeckStyle: 'frostedCard'`（整块磨砂玻璃控制舱卡片！）, `nowPlayingTextAlign: 'center'`（居中精致排版）, `nowPlayingShowTitlePrefixBadge: false`, `nowPlayingCoverRadius: 3`（锐角封套）, `nowPlayingCoverRotate: false`, `nowPlayingTimeInline: true`（时间左右内联进度条）, `mainControlButtonStyle: 'roundedOutline'`（圆角描边器材按键）, `nowPlayingBottomBarCapsule: true`, `qualityCapsulePill: true`, `nowPlayingBlockOrder: ['topBar', 'titleBlock', 'qualityCapsule', 'seekBar', 'mainControls', 'volumeBar', 'bottomBar', 'extraText']`, `nowPlayingHiddenBlocks: ['extraText']`。
2. **`deepSeaCapsule`（深海双胶囊 · Symphi）**：
   - 保持既有断言字段不变；
   - 播放页：`nowPlayingBgStyle: 'pureBlack'`（纯黑 OLED 衬托双胶囊！）, **`nowPlayingDeckStyle: 'doubleCapsule'`**（真正上下双磨砂胶囊分舱卡片！）, `nowPlayingShowTitlePrefixBadge: false`, `nowPlayingCoverRadius: 6`, `nowPlayingCoverRotate: false`, `nowPlayingCoverOverlays: ['lyricsBtn', 'qualityCorner']`（封面右上角叠音质胶囊！）, `qualityCapsulePill: true`, `nowPlayingExtraTextTemplate: '正在播放专辑 · %album%'`, `nowPlayingBlockOrder: ['qualityCapsule', 'titleBlock', 'extraText', 'seekBar', 'mainControls', 'bottomBar', 'topBar', 'volumeBar']`, `nowPlayingHiddenBlocks: ['topBar', 'volumeBar']`, `miniBarMarginH: 96`, `miniBarCornerRadius: 30`。
3. **`emeraldContrast`（翡翠高对比 · Spotie）**：
   - 保持既有断言字段不变；
   - 播放页：**`nowPlayingBgStyle: 'topGradient'`**（Spotify 顶部翡翠/封面色渐变入黑底！）, `nowPlayingDeckStyle: 'none'`, `nowPlayingTextAlign: 'start'`, `nowPlayingShowTitlePrefixBadge: false`, `nowPlayingCoverRadius: 4`, `nowPlayingCoverRotate: false`, **`mainControlButtonStyle: 'whiteContrast'`**（纯白圆播放键 + 激活小绿点！）, `nowPlayingCoverOverlays: ['lyricsBtn', 'favoriteCorner']`。
4. **`crimsonImmersive`（绯红沉浸 · Apple Music）**：
   - 保持既有断言字段不变（注意 `miniBarLayout: 'topProgress'` 配合修复后的平顺顶缘细进度带 + `miniBarCornerRadius: 14` 将极其优雅）；
   - 播放页：**`nowPlayingBgStyle: 'coverBlur'`**（高饱和真实封面全屏液态柔光模糊！）, **`nowPlayingCoverStyle: 'floating3D'`**（大投影立体悬浮封面）, `nowPlayingCoverRadius: 10`, `nowPlayingCoverRotate: false`, `nowPlayingShowTitlePrefixBadge: false`, `nowPlayingTitleScale: 1.18`, **`mainControlButtonStyle: 'minimalFlat'`**（超大无底框果味播控图标！）, `nowPlayingHiddenBlocks: ['topBar', 'qualityCapsule', 'extraText']`（常驻底部内嵌音量滑条！）。
5. **`stellarWaveform`（星曜波形 · Stellar Material）**：
   - 保持既有断言字段不变；
   - 播放页：**`nowPlayingPaneLayout: 'threePaneStudio'`**（默认直接开启 **PC 宽屏三舱同屏：左封面 + 中大字歌词 + 右控制舱**！）, **`nowPlayingDeckStyle: 'expressiveBlocks'`**（M3 分块色调卡）, **`nowPlayingSeekReflection: true`**（72 段真实声波 + 镜像倒影！）, **`mainControlButtonStyle: 'm3Expressive'`**（宽药丸主播放键 + 圆角软方块上下曲！）, `nowPlayingCoverRadius: 6`, `nowPlayingCoverRotate: false`, `nowPlayingShowTitlePrefixBadge: false`, `nowPlayingBlockOrder: ['titleBlock', 'seekBar', 'bottomBar', 'volumeBar', 'mainControls', 'topBar', 'qualityCapsule', 'extraText']`, `nowPlayingHiddenBlocks: ['topBar', 'qualityCapsule', 'extraText']`, `miniBarMarginH: 100`, `miniBarCornerRadius: 32`。
6. **`ultraBlackHalo`（极黑光晕 · Samsung Music）**：
   - 保持既有断言字段不变；
   - 播放页：**`nowPlayingPaneLayout: 'centeredStack'`**（**竖向居中海报构图**：上方聚光光晕封面 + 下方居中控制区！）, **`nowPlayingBgStyle: 'glow'`**（纯黑底 + 封面后方强烈霓虹光晕！）, `nowPlayingTextAlign: 'center'`, `nowPlayingTimeInline: true`, `nowPlayingCoverRadius: 16`, `nowPlayingCoverRotate: false`, `nowPlayingShowTitlePrefixBadge: false`, `nowPlayingBlockOrder: ['titleBlock', 'bottomBar', 'seekBar', 'mainControls', 'topBar', 'volumeBar', 'qualityCapsule', 'extraText']`（OneUI 标志性工具图标排在进度条上方！）, `nowPlayingHiddenBlocks: ['topBar', 'volumeBar', 'qualityCapsule', 'extraText']`, `miniBarCornerRadius: 20`。
7. **`pureBlackHiFi`（纯黑 HiFi · TIDAL）**：
   - 保持既有断言字段不变（`miniBarLayout: 'topProgress'`, `cornerRadius: 8`）；
   - **修复截图违和感**：将 `miniBarCornerRadius` 设为 `10`（配合 `topProgress` 极简顶缘 3px 细线进度带，彻底告别 62px 大药丸切波浪线！）；
   - 播放页：**`nowPlayingBgStyle: 'pureBlack'`**（极致纯黑 `#000000` OLED 画布！）, **`nowPlayingCoverRadius: 1`**（1% 刀锋直角巨幅封面！）, `nowPlayingCoverRotate: false`, `nowPlayingTitleScale: 1.22`, `nowPlayingShowTitlePrefixBadge: false`, **`mainControlButtonStyle: 'whiteContrast'`**（纯白高对比主控键）, `qualityCapsulePill: true`, `qualityBadgeTemplate: 'MAX · %format.codec% %format.bitdepth%-bit/%format.samplerate%kHz'`, `nowPlayingBlockOrder: ['titleBlock', 'qualityCapsule', 'seekBar', 'mainControls', 'bottomBar', 'topBar', 'volumeBar', 'extraText']`, `nowPlayingHiddenBlocks: ['topBar', 'volumeBar', 'extraText']`。

---

## 自定义管理中心（`InterfaceCustomizerPage`）同步开放全部新控件

在 `ui-flutter/lib/pages/interface_customizer_page.dart` 的 **「底栏与播放页」** 页签中，把新增的深度自定义能力全部直观开放给用户随时微调：
- **播放页分舱骨架**：4 选 1（双舱封面切歌词 / PC 三舱同屏工作台 / 单列竖向居中 / 镜像左控右封面）
- **控制区容器外壳**：4 选 1（无框纯净悬浮 / 磨砂玻璃控制舱 / Symphi 上下双胶囊 / M3 分块色卡）
- **播放页背景画布**：6 选 1（弥散极光 / 纯黑 OLED / Spotify 顶部渐变 / 真实封面模糊 / 中心聚光光晕 / 平面强调色）
- **封面造型与叠加角标**：封面形态 3 选 1（标准高清 / 黑胶唱盘纹路 / 立体彩色长投影）+ 封面叠加角标 `FilterChip` 多选（左下歌词钮 / 右上音质胶囊 / 右下收藏红心）
- **文字排版与公式槽**：文字对齐（左对齐 / 居中对齐）、标题字号缩放滑块（`85% ~ 135%`）、标题前等级角标开关、以及 **「自定义副文本公式模板」** 输入框
- **进度条深度捏脸**：样式 4 选 1（基础细轨 / Apple 粗胶囊轨 / M3 灵动波浪 / 真实柱状声波）+ **「声波底部镜像倒影」** 开关 + **「时间左右内联排版」** 开关
- **主播控与工具坞**：主播放键造型 5 选 1（主题色发光圆 / 纯白高对比圆+激活点 / M3 宽药丸+软方块 / 录音室圆角描边 / Apple 超大纯图标）+ **「底部工具栏悬浮胶囊坞」** 开关

注意：在 `centeredStack` 或 `doubleCapsule` 等模式下做好紧凑间距适配（小高度或单列下自适应 `SingleChildScrollView` 或合理 `Spacer`/`SizedBox`），确保全部 7 套预设在 `1360×900`、`1400×1000`、`960×900`、`820×860` 窗口尺寸下 **100% 零 `RenderFlex overflow`**！
