# TASK: Pack 15 — 完整程序自动更新链路 + 关于与更新页面 + 媒体库多维分类扩展

> **架构师（L1）**：Antigravity
> **执行者（L2）**：`qwen4-max`（`model_reasoning_effort="high"`）
> **验收者（L1）**：Antigravity（在宿主执行 `dotnet build`、`UpdateVersioningTests`、`EqRegression`、`TagEditTests`、`flutter.bat test`、`flutter.bat build windows --release` 与 `dist` 同步）

---

## 0. 执行硬规矩

1. **绝对不要在沙箱内运行 `flutter test` 或修改 `flutter_tools`**！写完代码后只需做静态检查（`dart format --output=none`、import/类型核对、C# 语法核对）即可立即结束汇报。
2. **绝对不要运行 `git commit` / `git add -A` / `git reset` / `git checkout`**，严禁触碰无关 agent 的文件。
3. **100% 向后兼容**：
   - 保留现有 `WebUpdateService.BuildWire` 的所有旧字段（不改名、不删除，只追加）；
   - 保留现有 Flutter Widget 构造函数的所有必选参数不变，新增参数一律带默认值，确保现有全部测试无需修改即可通过；
   - 严禁编造假数据：所有新增媒体库分类均由真实曲库与 `TrackStatsStore` 数据实时派生。

---

## 1. 任务 A：构建完整程序自动更新链路（C# 后端 + 管道桥接 + 更新助手 + CI/打包）

### A1. 补齐 GitHub Release 更新日志与发布时间（`CelesteMusicPlayer/UpdateChecker.cs`、`UpdateService.cs`、`WebUpdateService.cs`）
1. **`UpdateChecker.cs`**：
   - `ReleaseEnvelope` 新增 `public string? ReleaseNotes;`、`public string? PublishedAt;`；
   - `FetchReleaseAsync` 解析 GitHub Release JSON 的 `body`（字符串，写入 `envelope.ReleaseNotes`）和 `published_at`（字符串，写入 `envelope.PublishedAt`）；
   - `UpdateInfo` 新增可选属性 `ReleaseNotes`（`string` 默认空）与 `PublishedAt`（`string` 默认空），构造函数给默认参数 `string? releaseNotes = null, string? publishedAt = null` 保持所有旧调用点兼容；
   - `CheckAsync` 与 `FetchLatestAsync` 构造 `UpdateInfo` 时传入 `release.ReleaseNotes` 与 `release.PublishedAt`。
2. **`UpdateService.cs`**：
   - `UpdateStatus` 新增属性：
     - `public string ReleaseNotes { get; set; } = string.Empty;`
     - `public string PublishedAt { get; set; } = string.Empty;`
     - `public string LastInstallSummary { get; set; } = string.Empty;`（记录启动时读到的上次安装结果，便于关于页提示）
     - `public bool LastInstallSucceeded { get; set; }`
     - `public string Architecture { get; set; } = string.Empty;`
   - `UpdateTransaction` 新增属性 `public int FrontendProcessId { get; set; }`（用于通知更新助手同时等待 Flutter 前端退出）。
   - `UpdateService` 新增静态属性 `public static int FrontendProcessId { get; set; }`（由 `App.xaml.cs` 在 `--parent-pid=` 解析时写入）；
   - 构造 `UpdateService()` 时：
     - 设置 `_status.Architecture = UpdateChecker.CurrentArchitecture();`
     - 设置 `_status.PackageKind = UpdateChecker.InstalledVariant() == UpdateChecker.VariantSelfContained ? "自包含版" : "框架依赖版";`
     - `LogLastInstallResult()` 将上次结果摘要同时保存到 `_status.LastInstallSummary` / `_status.LastInstallSucceeded`（例如 `"上次已成功更新至 v26.12.15"` 或 `"上次更新至 v26.12.15 失败：..."`），读完依然删掉 `update-last-result.json`。
   - `CheckAsync` 中把 `info.ReleaseNotes`、`info.PublishedAt` 同步到 `_status.ReleaseNotes` / `_status.PublishedAt`；同时确保 `Architecture` 始终有值。
   - **修复 Flutter 模式重启目标（关键！）**：
     - 在 `CreateTransaction` 中：
       - 检查 `string flutterExe = Path.Combine(AppContext.BaseDirectory, "celeste_ui.exe");`
       - 若 `File.Exists(flutterExe)` 则 `RestartPath = flutterExe`，否则回退到 `Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "CelesteMusicPlayer.exe")`；
       - 设置 `FrontendProcessId = FrontendProcessId`。
   - **修复安装交接参数（关键！）**：
     - 在 `BeginInstallAsync` 启动 `CelesteUpdater.exe` 时，若 `transaction.FrontendProcessId > 0`，追加参数 `--frontend-pid <FrontendProcessId>`。
   - 新增安全方法 `public static bool OpenUrl(string? url)`：仅允许 `https://github.com/Celeste-114514/CelesteMusicPlayer` 开头的 URL，用 `Process.Start(new ProcessStartInfo(url) { UseShellExecute = true })` 打开系统浏览器。
3. **`WebUpdateService.cs`**：
   - `BuildWire(UpdateStatus status)` 保留全部老字段，追加：
     - `["releaseNotes"] = status.ReleaseNotes`
     - `["publishedAt"] = status.PublishedAt`
     - `["architecture"] = status.Architecture`
     - `["lastInstallSummary"] = status.LastInstallSummary`
     - `["lastInstallSucceeded"] = status.LastInstallSucceeded`
     - `["variant"] = UpdateChecker.InstalledVariant()`
   - **解决大文件下载管道超时（关键！）**：
     - 在 `HandleAsync` 的 `case "download":` 中：检查 `msg` 是否带有 `"async": true`（Flutter 前端传 `{'action': 'download', 'async': true}`）：
       - 当 `async == true` 时，不阻塞等待整个下载完成，先校验状态（若已在下载/校验则直接返回当前快照；若无候选包或无哈希直接返回 `Fail` 快照），否则用 `_ = Task.Run(() => UpdateService.Shared.DownloadAsync());` 立即后台启动下载，并让 `UpdateService.Shared.Changed` 通过管道实时推送下载进度；同时立即返回当前快照（或稍等 30ms 让状态切到 `downloading` 后返回）。
       - 当未传 `async: true` 时保持原有 `await UpdateService.Shared.DownloadAsync()` 行为，完全兼容旧 WebView2 与冒烟测试！
   - 新增 `case "openRelease":`：读取 `msg` 的 `url`（为空时回退到 `UpdateService.Shared.Current.ReleaseUrl`，仍为空则回退到 `"https://github.com/Celeste-114514/CelesteMusicPlayer/releases"`），调用 `UpdateService.OpenUrl(url)`，返回 `{ opened = ok, url }`。

### A2. 打通 C# → Flutter 管道实时推送与启动父进程记录（`App.xaml.cs`、`CelestePipeBridgeServer.cs`、`MainWindow.UpdateHost.cs`）
1. **`App.xaml.cs`**：
   - 在 `--pipe-bridge` 分支解析 `--parent-pid=` 后，若 `parentPid > 0`，立即赋值 `UpdateService.FrontendProcessId = parentPid;`。
2. **`CelestePipeBridgeServer.cs`**：
   - 新增内部方法：
     ```csharp
     internal void PushEventData(string name, object data)
     {
         if (_disposed) return;
         SendEnvelope(new { kind = "celeste.event", version = 1, @event = name, data });
     }
     ```
   - 在命令路由 `switch (command)` 中新增直达命令 `case "update":`（与 `settings` 的 `operation: "update"` 复用同一份 `_owner.WebSettingsAsync` 或调用更新服务），确保不管调用 `settings(operation: 'update', ...)` 还是 `update(action: ...)` 都能直达 `WebUpdateService`。
   - 同时检查 `ui-flutter/lib/bridge/pipe_client.dart`：`sendCommand` 的超时时间对 `settings` / `update` 放宽到 30 秒（防止 GitHub 慢网 check 超时）。
3. **`MainWindow.UpdateHost.cs`**：
   - `IUpdateHost.PublishUpdateStatus(object wire)` 改为同时推送给 WebShell 与 Flutter 管道：
     ```csharp
     void IUpdateHost.PublishUpdateStatus(object wire)
     {
         _webShellWindow?.NotifyUpdateStatus(wire);
         _pipeBridge?.PushEventData("update.status", wire);
     }
     ```

### A3. 更新助手 `CelesteUpdater` 适配 Flutter + C# 双进程架构（`CelesteUpdater/Program.cs`）
1. `UpdateRequest` 新增 `public int FrontendProcessId { get; private init; }`，解析 `--frontend-pid <pid>` 参数，并在 `Describe()` 中输出。
2. `UpdateTransaction` 新增 `public int FrontendProcessId { get; set; }`。
3. **`WaitForAppExit` 升级为双进程等待 + 双文件解锁**：
   - 既等待 `request.ParentProcessId`（C# 后台 `CelesteMusicPlayer.exe`）退出，也等待 `frontendPid = request.FrontendProcessId > 0 ? request.FrontendProcessId : transaction.FrontendProcessId`（Flutter 前端 `celeste_ui.exe`）退出；
   - 文件解锁检查：先等 `CelesteMusicPlayer.exe` 解锁；若安装目录下存在 `celeste_ui.exe`，同样调用 `WaitForFileUnlocked`（超时则按同路径 `KillSamePathInstances(frontendExe)` 再复检），确保 NSIS 静默覆盖 `celeste_ui.exe` 与 `flutter_windows.dll` 不会因文件占用失败！
4. **`VerifyInstall` 适配 Flutter 前端**：
   - 必查 `CelesteMusicPlayer.exe` 存在且版本不倒退；
   - 若 `transaction.RestartPath` 指向 `celeste_ui.exe`（或安装前目录已有 `celeste_ui.exe`），则必查安装后 `celeste_ui.exe` 存在；仅当非 Flutter 安装包时才要求 `WebShell/index.html` 存在。
5. **`RestartApp` 优先重启 Flutter 前端**：
   - 若 `restartPath` 非空且存在则启动它；否则优先检查 `Path.Combine(installDir, "celeste_ui.exe")` 存在即启动，否则回退 `CelesteMusicPlayer.exe`。

### A4. 打包体检与 CI 自动发布闭环（`tools/package-installers.ps1`、`.github/workflows/ci.yml`）
1. **`tools/package-installers.ps1`**：
   - 在 `Assert-PublishHealthy` 中增加对 `CelesteUpdater.exe` 的存在性校验（缺它自动更新安装必败！）；
   - 日志摘要同时打印 `Flutter前端=已并入/未并入` 与 `更新助手=就绪`。
2. **`.github/workflows/ci.yml`**：
   - 在 `打包双安装包（框架依赖 + 自包含）` 步骤之前，增加：
     - `Setup Flutter`（`subosito/flutter-action@v2`，`channel: 'stable'`）
     - `Build Flutter Windows Release`（在 `ui-flutter` 目录执行 `flutter pub get` 与 `flutter build windows --release`），使 CI 与 tag Release 自动产出的双安装包完整包含 `celeste_ui.exe` + `CelesteMusicPlayer.exe` + `CelesteUpdater.exe` + `SHA256SUMS.txt`！

---

## 2. 任务 B：Flutter 关于与软件更新页面 + 启动静默检查

### B1. 新增独立的 `UpdatePanel` / `AboutUpdateSection` 与升级 `AdvancedAboutPage` & `AboutCelesteDialog`
**文件**：
- 新增 `ui-flutter/lib/widgets/update_panel.dart`（或在 `settings_subpages.dart` / `auxiliary_dialogs.dart` 复用，建议独立文件 `ui-flutter/lib/widgets/update_panel.dart` 保持代码整洁）
- `ui-flutter/lib/pages/settings_subpages.dart`
- `ui-flutter/lib/widgets/auxiliary_dialogs.dart`
- `ui-flutter/lib/pages/search_settings_pages.dart`
- `ui-flutter/lib/pages/settings_search_index.dart`
- `ui-flutter/lib/models/ui_profile.dart`（新增 `bool autoCheckUpdates` 字段，默认 `true`，完整接入 `copyWith` / `toJson` / `fromJson`）
- `ui-flutter/lib/main.dart`

**具体要求**：
1. **`UpdatePanel`（`ui-flutter/lib/widgets/update_panel.dart`）**：
   - 接收 `CelestePipeClient client`、`SymfoniumPalette palette`、`Map<String, dynamic> about`、`Map<String, dynamic>? initialStatus`；
   - `initState` 时：
     - 订阅 `widget.client.events`，过滤 `e['kind'] == 'celeste.event' && e['event'] == 'update.status'`，实时更新 UI（下载进度条、校验中、就绪、错误等）；
     - 调用一次 `settings('update', {'action': 'status'})` 同步后台当前状态（比如刚从别的页面切回来正在下载、或上次已下载好待安装）。
   - **顶部关于卡片**：
     - 渐变音符徽章 + `Celeste Music Player` + 当前版本号芯片（如 `v26.12.15`）+ 安装变体芯片（`自包含版` / `框架依赖版`）+ 架构芯片（`x64`）+ 「自动检查更新」开关（绑定 `UiProfileController.instance.profile.autoCheckUpdates`）；
     - 若存在 `lastInstallSummary`（非空），展示一条紧凑的提示条（成功为绿色勾、失败为琥珀/红色提示）。
   - **交互式更新状态机区**：
     - `idle` / `up-to-date`：显示「当前已是最新版本」（含上次检查时间 `checkedAt`）+ `FilledButton.icon('检查更新')` + `TextButton('打开发布页')`；
     - `checking`：显示 `LinearProgressIndicator()` + 「正在连接 GitHub 检查新版本…」；
     - `available`：
       - 高亮卡片显示 `发现新版本 ${latest}`、包型与 SHA-256 校验状态标签（`verified` → 「官方 SHA-256 已验证」，否则 → 「缺少哈希清单，建议手动下载」）；
       - 若 `releaseNotes` 非空，展示可滚动的「更新说明」区块（限高 180px，带 `SelectableText`）；
       - 操作按钮：`canDownload == true` 时主按钮 **「下载更新」**（发 `settings('update', {'action': 'download', 'async': true})`），辅助按钮 **「前往发布页」**（发 `settings('update', {'action': 'openRelease', 'url': releaseUrl})`）；若不可自动下载则主按钮为 **「前往发布页手动下载」**。
     - `downloading`：
       - 真实进度条 `LinearProgressIndicator(value: total > 0 ? received / total : null)`；
       - 显示格式化进度（如 `18.4 MB / 64.2 MB · 28%`）+ **「取消下载」**按钮（发 `action: 'cancel'`）；
     - `verifying`：
       - 不确定进度条 + 「正在校验安装包 SHA-256 完整性…」；
     - `ready`：
       - 绿色就绪卡片：「新版本 ${latest} 已下载并校验通过，随时可以安装」；
       - 主按钮 **「立即重启并安装」**（弹出 `showCelesteConfirmDialog` 确认后发 `action: 'install'`），次按钮 **「放弃安装包」**（发 `action: 'discard'`）；
     - `preparing` / `installing`：
       - 「正在启动更新助手并保存设置，程序即将重启…」；
     - `cancelled` / `failed`：
       - 清晰中文错误原因（`error`）+ 若 `stale == true` 且 `lastKnownTag` 非空提示「上次发现新版本 ${lastKnownTag}」；
       - 按钮 **「重新检查」** + **「前往发布页」**。
2. **`AdvancedAboutPage`（`settings_subpages.dart`）**：
   - 将原来粗糙的「版本信息 + 弹 JSON 的在线检查更新」替换为上述精美的 `UpdatePanel` 卡片 + 保留「关于 Celeste 详情弹窗」「快捷键速查」「配置目录」信息！
   - 同时把 `AdvancedAboutPage` 的标题更新为 `'关于、更新与诊断'`（同步更新 `search_settings_pages.dart` 的设置项标题/副标题，让用户一眼就能在设置页找到「关于与更新」）。
3. **`AboutCelesteDialog`（`auxiliary_dialogs.dart`）**：
   - 新增可选参数 `CelestePipeClient? client` 与 `VoidCallback? onOpenUpdate`（全可选，保持旧测试 100% 兼容）；
   - 显示版本、引擎、开源许可，并在底部提供「检查更新」快捷按钮（有 `onOpenUpdate` 时跳转关于更新页，或有 `client` 时直接触发检查并展示结果摘要）。
4. **启动时静默自动检查（`ui-flutter/lib/main.dart`）**：
   - 在 `_connectAndLoad` 成功连接后，若 `UiProfileController.instance.profile.autoCheckUpdates == true`，延迟 3 秒静默发起一次 `settings('update', {'action': 'check'})`（吞掉网络异常，绝不打扰播放）；
   - 在 `_handleBridgeEvent` 中监听 `update.status`，维护 `_hasAvailableUpdate` 与 `_availableUpdateVersion` 状态；
   - 当发现新版本时，在侧边栏「设置」入口显示一个小圆点徽标（badge），并在 `SnackBar` 中温和提示「发现新版本 vX.Y.Z」，带「查看」按钮一键直达设置 → 关于与更新页！

---

## 3. 任务 C：媒体库多维分类扩展（后端统计字段 + Flutter 19 个真实分类）

### C1. 后端补齐统计与来源字段（`CelesteMusicPlayer/CelestePipeBridgeServer.cs`）
在 `BuildLibraryPayloadAsync()` 中，`statsBatch = TrackStatsStore.Load()` 已经批量加载过一次，只需扩展 `trackDtos[i]` 查一次 `TryGetTrackStats(statsBatch, t)` 即可零额外磁盘 IO 补齐：
- `isFavorite = stats?.IsFavorite ?? false`
- `rating = stats != null && stats.Rating > 0 ? stats.Rating : t.Rating`
- `playCount = stats?.PlayCount ?? 0`
- `lastPlayedUtc = stats?.LastPlayedUtc?.ToString("O") ?? string.Empty`
- `sourceName = t.SourceName ?? string.Empty`

### C2. Flutter `TrackItem` 与分组模型（`ui-flutter/lib/models/library_models.dart`）
1. `TrackItem` 新增带默认值的字段（不破坏任何现有构造函数调用！）：
   - `final int rating;`（默认 `0`）
   - `final int playCount;`（默认 `0`）
   - `final String lastPlayedUtc;`（默认 `''`）
   - `final String sourceName;`（默认 `''`）
   - `fromJson` 分别解析 `rating`、`playCount`、`lastPlayedUtc`、`sourceName`。
   - 新增辅助 getter：
     - `bool get isDsd`：`codec.toUpperCase()` 包含 `DSD`/`DSF`/`DFF` 或 `sampleRate >= 2822400`；
     - `bool get isLossless`：`isDsd` 或 `codec.toUpperCase()` 属于 `{'FLAC', 'WAV', 'ALAC', 'APE', 'TTA', 'WV', 'WAVPACK', 'AIFF', 'AIF', 'PCM'}`；
     - `bool get isHiRes`：`isDsd` 或 (`isLossless` && (`bits >= 24` || `sampleRate > 48000`))；
     - `String get qualityTier`：返回 `'DSD 母带'` / `'Hi-Res 无损'` / `'CD 无损'` / `'有损音频'` / `'其他规格'`；
     - `String get sampleRateLabel`：如 `isDsd` → `'DSD'`，`sampleRate >= 1000` → `${khz} kHz`（如 `192 kHz`、`96 kHz`、`88.2 kHz`、`48 kHz`、`44.1 kHz`），否则 `'未知采样率'`。
2. 新增轻量通用曲目分组模型（或复用统一类 `TrackBucketGroup`）：
   ```dart
   class TrackBucketGroup {
     final String id;
     final String name;
     final String subtitle;
     final String coverTrackId;
     final List<TrackItem> tracks;
     final List<AlbumGroup> albums;
     const TrackBucketGroup({
       required this.id,
       required this.name,
       this.subtitle = '',
       required this.coverTrackId,
       required this.tracks,
       this.albums = const [],
     });
   }
   ```

### C3. 扩展 `LibraryCategory` 与 `LibraryHubPage`（`ui-flutter/lib/pages/library_pages.dart`、`ui-flutter/lib/main.dart`）
1. **`LibraryCategory` 枚举新增 10 个实用分类**（保留原有枚举值不改名不删）：
   - `favorites`（我喜欢的）
   - `recentlyPlayed`（最近播放）
   - `mostPlayed`（最多播放）
   - `rated`（高分评分）
   - `unplayed`（从未播放）
   - `hiRes`（Hi-Res / 无损）
   - `formats`（音频格式）
   - `sampleRates`（采样率）
   - `decades`（年代）
   - `sources`（媒体来源）
2. **`LibraryHubPage` 升级（保持完全向后兼容）**：
   - 新增可选参数 `final Map<LibraryCategory, int> counts;`（默认 `const {}`）；
   - 将媒体库分类按 3 个清晰分区展示（每个分区带小标题 + 自适应卡片网格，卡片显示图标、名称与真实数量角标如 `42 张` / `128 首` / `4 类`，无数量时不显示角标）：
     - **核心曲库**：专辑、专辑艺术家、所有艺术家、曲目、流派、播放列表、文件
     - **精选与习惯**：我喜欢的、最近播放、最多播放、高分评分、从未播放
     - **HiFi 与维度**：Hi-Res / 无损、音频格式、采样率、年份、年代、合辑、媒体来源
3. **`main.dart` 全部 10 个新分类的真实路由与数据构建**：
   - 新增通用曲目子集路由 `_TrackSubsetRoute(String title, List<TrackItem> tracks, {IconData icon = Icons.music_note_rounded})`（直接复用 `TracksListPage` 展示，完整支持播放、排序、搜索、右键菜单！）；
   - 在 `_buildCategoryPage(LibraryCategory cat)` 中实现全部 10 个新分类：
     - `favorites`：`TracksListPage` 展示 `_tracks.where((t) => t.isFavorite)`（标题 `'我喜欢的'`）；
     - `recentlyPlayed`：`TracksListPage` 展示 `_tracks.where((t) => t.lastPlayedUtc.isNotEmpty)` 按 `lastPlayedUtc` 降序（标题 `'最近播放'`）；
     - `mostPlayed`：`TracksListPage` 展示 `_tracks.where((t) => t.playCount > 0)` 按 `playCount` 降序（标题 `'最多播放'`）；
     - `unplayed`：`TracksListPage` 展示 `_tracks.where((t) => t.playCount == 0)`（标题 `'从未播放'`）；
     - `rated`：`SimpleGroupGridPage<TrackBucketGroup>` 按星级分组（`5 星`、`4 星`、`3 星`、`2 星`、`1 星`），点击星级进入 `_TrackSubsetRoute`；
     - `hiRes`：`SimpleGroupGridPage<TrackBucketGroup>` 按 `qualityTier` 分组（`DSD 母带`、`Hi-Res 无损`、`CD 无损`、`有损音频`），点击进入 `_TrackSubsetRoute`；
     - `formats`：`SimpleGroupGridPage<TrackBucketGroup>` 按 `codec.toUpperCase()` 分组（`FLAC`、`DSF`、`WAV`、`ALAC`、`MP3` 等），点击进入 `_TrackSubsetRoute`；
     - `sampleRates`：`SimpleGroupGridPage<TrackBucketGroup>` 按 `sampleRateLabel` 降序分组（`DSD`、`192 kHz`、`96 kHz`、`48 kHz`、`44.1 kHz` 等），点击进入 `_TrackSubsetRoute`；
     - `decades`：`SimpleGroupGridPage<TrackBucketGroup>` 按年代降序分组（`2020s`、`2010s`、`2000s`、`1990s`、`1980s`、`更早`），点击进入 `_AlbumSubsetRoute`（展示该年代所有专辑）；
     - `sources`：`SimpleGroupGridPage<TrackBucketGroup>` 按 `sourceName.isEmpty ? '本地音乐' : sourceName` 分组，点击进入 `_TrackSubsetRoute`；
   - 向 `LibraryHubPage` 传入真实 `counts` 映射表。

---

## 4. 测试覆盖要求

新增 `ui-flutter/test/pack15_update_and_library_categories_test.dart`（**仅编写文件，绝不在沙箱内运行 `flutter test`**），覆盖：
1. **`UpdatePanel` 全状态渲染与交互**：
   - `up-to-date` 态显示当前版本与「检查更新」按钮；
   - `available` 态显示新版本、`releaseNotes`、SHA-256 已验证标签，点击「下载更新」发送 `settings` (`operation: 'update', action: 'download', async: true`)；
   - `downloading` 态实时显示进度百分比与「取消下载」按钮；
   - `ready` 态显示「立即重启并安装」与「放弃安装包」按钮。
2. **`UiProfile.autoCheckUpdates` 持久化**：`toJson` / `fromJson` / `copyWith` 正确保留 `autoCheckUpdates` 默认 `true` 与切换 `false`。
3. **`TrackItem` 新字段与 HiFi 分类逻辑**：`rating`、`playCount`、`lastPlayedUtc`、`sourceName` 解析正确，`isDsd` / `isHiRes` / `isLossless` / `qualityTier` / `sampleRateLabel` 对 DSD、24-bit/96kHz FLAC、16-bit/44.1kHz FLAC、320kbps MP3 分类精确。
4. **`LibraryHubPage` 19 分类渲染与回调**：展示三大分区（核心曲库 / 精选与习惯 / HiFi 与维度）与新增分类卡片（我喜欢的、最近播放、最多播放、高分评分、从未播放、Hi-Res / 无损、音频格式、采样率、年代、媒体来源），并正确回调 `onSelectCategory`。

---

## 5. 交付汇报格式
完成后请简明列出：
1. 修改/新增文件清单与改动摘要；
2. 静态检查结果（`dart format --output=none`、C# 语法核对、未运行 `flutter test`、未执行 `git commit`）。
