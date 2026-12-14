# TASK: Pack 13 — P0 修复 CI 编译红灯 + P1 大曲库搜索懒加载与玻璃/进度条重绘隔离 + P2 睡眠定时/快捷键/隐藏占位分类

> **架构师（L1）**：Antigravity（已完成 P0 根因复现与 P1/P2 代码审计）
> **执行者（L2）**：DeepSeek `deepseek-flash`（Flash 4.1 1214）
> **验收者（L1）**：Antigravity（在宿主执行 `dotnet test TagEditTests` + `EqRegression` + `flutter.bat test` + `flutter.bat build windows --release` + `dist` 同步）

---

## 0. 执行硬规矩

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（`dart format --output=none`、import/类型核对）即可立即结束汇报。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，严禁触碰无关 agent 的文件。

---

## 1. P0 — 立刻止血：修复 CI `TagEditTests` 编译红灯

**文件**：`CelesteMusicPlayer.Core/CelesteMusicPlayer.Core.csproj`

**已复现根因**：
- CI 的 `Run tag editing regression tests` 步骤编译 `CelesteMusicPlayer.Core.csproj`，该工程显式列出了 `ManagedDspSourceProvider.cs`（第 58 行），但漏列了 `FluidEqService.cs`，导致报错：
  `ManagedDspSourceProvider.cs(548,27): error CS0246: 未能找到类型或命名空间名“FluidEqService”`

**精确修复**：
- 在 `CelesteMusicPlayer.Core/CelesteMusicPlayer.Core.csproj` 的 `<ItemGroup>` 编译清单中（紧邻 `FftProcessor.cs` / `ManagedDspSourceProvider.cs` 处）补充：
  ```xml
  <Compile Include="../CelesteMusicPlayer/FluidEqService.cs" Link="FluidEqService.cs" />
  ```
- 核查 `FluidEqService.cs` 是否引用了 `CelesteMusicPlayer.Core.csproj` 里缺失的其他源文件或命名空间；如全部已在清单中则仅补这一行即可。

---

## 2. P1 — 大曲库性能、右键菜单补齐与玻璃/进度条重绘隔离

### P1-1. 搜索页改 `CustomScrollView` + `SliverList.builder` 懒加载 + 补齐专辑/艺术家右键菜单
**文件**：`ui-flutter/lib/pages/search_settings_pages.dart`、`ui-flutter/lib/pages/library_pages.dart`

1. **`SymfoniumSearchPage`（`search_settings_pages.dart`）**：
   - 将原本一次性构建全部曲目的 `ListView(children: [...matchedTracks.map(...)])` 重构为 **`CustomScrollView(cacheExtent: 600, slivers: [...])`**：
     - 艺术家横向列表与专辑横向列表放入 `SliverToBoxAdapter`；
     - 曲目结果排序头放入 `SliverToBoxAdapter`；
     - 曲目列表改用 **`SliverFixedExtentList`**（`itemExtent: 58`）配合 `SliverChildBuilderDelegate` 懒加载构建（彻底根治几千上万首歌搜常见字瞬间掉帧的问题！）；
     - 末尾保留 `SliverToBoxAdapter(child: SizedBox(height: 20 + bottomInset))` 底部安全留白。
   - **补齐右键菜单**：
     - 搜出来的**艺术家卡片**包裹 `GestureDetector(onSecondaryTapDown: (d) => showArtistContextMenu(context, position: d.globalPosition, artist: artist, client: widget.client, palette: p))`（导入 `../widgets/artist_context_menu.dart`）；
     - 搜出来的**专辑卡片**补齐 `onSecondaryTapDown`（调用 `showAlbumContextMenu` 或 `AlbumCoverTile` 传入 `onSecondaryTapDown` 触发专辑右键菜单：播放、下一首播放、加入队列等，参考 `library_pages.dart` 中的专辑右键用法）。
2. **`TracksListPage`（`library_pages.dart`）**：
   - 给 `ListView.builder` 显式加上 `itemExtent: 58`（或与当前行高严格匹配的值，防止溢出）和 `cacheExtent: 600`，大幅提升大曲库高速滚动时的帧率与封面预热流畅度。
3. **`home_page.dart`**：
   - 检查顶部已导入的 `showTrackContextMenu` / `TrackMenuRegion`，确认首页的曲目行（如最近播放/随机曲目）均已挂上右键菜单；若存在未挂右键的曲目行则补上，若均已通过 `TrackMenuRegion` 挂上则去掉冗余无用 import。

### P1-2. 液态玻璃与进度条重绘隔离 + 动效开关规范化
**文件**：
- `ui-flutter/lib/widgets/profile_material.dart`
- `ui-flutter/lib/widgets/celeste_seek_bar.dart`

1. **`ProfileMaterial`（`profile_material.dart`）**：
   - 在非 `solid` 分支（`frosted` / `liquidGlass`）外层包裹 **`RepaintBoundary`**，将 `BackdropFilter` 与玻璃高光边绘制隔离在独立图层内，避免子组件局部动画触发整层背景模糊反复重算。
   - 在 `liquidGlass` 深色模式下，为了防止纯白/高对比封面从背后滚过时导致小字发糊，给内部文字区加一层极柔和的底部对比度保护微渐变（或在 `DefaultTextStyle.merge` 上叠加极轻微的柔和暗影 `Shadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 4, offset: Offset(0, 1))`），既保留晶莹通透感又保证极端封面下文字清晰可读！
2. **`CelesteSeekBar`（`celeste_seek_bar.dart`）**：
   - 导入 `../theme/motion_system.dart`；
   - 将 `TweenAnimationBuilder` 中写死的 `const Duration(milliseconds: 160)` 改为 `CelesteMotion.reduced ? Duration.zero : CelesteMotion.scale(160)`，完整响应「减弱动态效果」与动效速度设置；
   - 在 `CustomPaint` 外层包裹 **`RepaintBoundary`**，确保播放时进度条高频刷新不会向上波及父级 `BackdropFilter`！

---

## 3. P2 — 补齐睡眠定时、隐藏未完工分类、补齐桌面快捷键

### P2-1. 接通真实可用的睡眠定时（告别占位提示）
**文件**：
- `ui-flutter/lib/main.dart`
- `ui-flutter/lib/pages/now_playing_overlay.dart`

1. 在 `main.dart`（`_CelesteHomeState`）中维护真实睡眠定时状态：
   - `Timer? _sleepTimer;`
   - `DateTime? _sleepEndTime;`
   - `bool _sleepAfterCurrentTrack = false;`
   - 提供清晰方法：
     - `void _setSleepTimer({Duration? duration, bool afterCurrentTrack = false})`：
       - 若 `duration != null`：取消旧定时器，记录 `_sleepEndTime = DateTime.now().add(duration)`，启动 `Timer(duration, () { _client.sendCommand('pause'); _clearSleepTimer(); ... })`；
       - 若 `afterCurrentTrack == true`：标记 `_sleepAfterCurrentTrack = true`，在切歌检测到 `trackId` 变化时立刻发 `_client.sendCommand('pause')` 并重置标记；
       - 若两者都为空：取消睡眠定时。
   - 将 `DateTime? sleepEndTime`、`bool sleepAfterCurrentTrack` 与 `VoidCallback onOpenSleepTimer` 回调传给 `NowPlayingOverlay`（参数全部可选，保持向后兼容，不破坏现有单测调用！）。
   - 在 `_showSleepTimerDialog()` 中使用 `CelesteDialog` 展示简洁直观的定时选项：
     - 15 分钟 / 30 分钟 / 45 分钟 / 60 分钟 / 90 分钟
     - 播完当前曲目后暂停
     - 取消定时（仅在已开启定时时显示，并展示剩余分钟数）
2. 在 `now_playing_overlay.dart` 中：
   - 点击「睡眠定时」按钮（包括底部 7 键栏与 Stellar/Qobuz 等风格中的定时按钮）时，优先调用 `widget.onOpenSleepTimer?.call()`；若在独立预览/单测中未传回调，则直接弹出内置轻量选择对话框或友好提示，彻底消除「睡眠定时将在设置页接入」的未完成占位文案！
   - 当睡眠定时处于激活状态时，睡眠定时图标高亮为主题强调色 `accent`。

### P2-2. 隐藏 3 个“施工中”占位曲库分类
**文件**：`ui-flutter/lib/pages/library_pages.dart`

- 在 `LibraryHubPage` 的分类列表项中，**隐藏**目前仅渲染占位页的 3 个未完工分类：`LibraryCategory.internetRadios`（网络收音机）、`LibraryCategory.composers`（作曲家）、`LibraryCategory.recordLabels`（音乐厂牌）；
- 保留 `LibraryCategory` enum 定义与 `main.dart` switch 路由不变（保证编译与兼容性 100% 稳定），仅让面向用户的曲库入口干净纯粹、全员可用！

### P2-3. 补齐桌面端高频肌肉记忆快捷键
**文件**：`ui-flutter/lib/main.dart`

- 在 `CallbackShortcuts` 中补齐以下 4 个桌面高频快捷键（注意：当焦点在文本输入框内时，不要拦截 `M` 键以免影响打字搜索！可在回调内检测 `FocusManager.instance.primaryFocus?.context?.widget is EditableText` 跳过）：
  - `Ctrl+F`：跳转到搜索页（`_switchTab(2)`）
  - `Ctrl+ArrowUp`：音量 +5%（上限 100%，同步发 `setVolume`）
  - `Ctrl+ArrowDown`：音量 -5%（下限 0%，同步发 `setVolume`）
  - `M`（非输入框焦点时）：一键静音 / 恢复静音前音量（同步发 `setVolume`）
- 同步在 `_showShortcutsGuide`（`F1` 快捷键速查窗）中补上这 4 条新快捷键说明！

---

## 4. 测试覆盖要求

新增 `ui-flutter/test/pack13_perf_sleep_shortcuts_test.dart`（**仅编写文件，绝不在沙箱内运行 `flutter test`**），覆盖：
1. `CelesteSeekBar` 包含 `RepaintBoundary` 且在 `CelesteMotion.reduced = true` 时正常渲染零异常。
2. `ProfileMaterial` 在 `liquidGlass` / `frosted` 模式下包含 `RepaintBoundary` 与 `BackdropFilter`。
3. `LibraryHubPage` 不再展示「网络收音机」「作曲家」「音乐厂牌」3 个占位入口，保留专辑/专辑艺术家/曲目/流派/年份/文件夹等核心入口。
4. `SymfoniumSearchPage` 使用 `CustomScrollView` + `SliverFixedExtentList` 渲染曲目结果且支持大列表零溢出。
5. `NowPlayingOverlay` 点击睡眠定时按钮会触发 `onOpenSleepTimer` 回调（不再显示「睡眠定时将在设置页接入」）。

---

## 5. 交付汇报格式
完成后请简明列出：
1. 修改/新增文件清单与改动摘要；
2. 静态检查结果（`dart format --output=none`、import/类型核对、未运行 `flutter test`、未执行 `git commit`）。
