# Codex 执行任务单：第 2 包 — 全量设置 + 全 7 种网络源 + 艺术家右键/多选 + 清理 UI 中 ECHO 字样（2026-12-14）

> **执行模型**：`gpt-6.1-sol`
> **工作目录**：`c:\Users\MSI\source\repos\CelesteMusicPlayer`
> **严禁触碰**：`outputs/webview2-shell/`、`dist/bugfix-20261104-borderless/`、`**/obj/**`、`**/bin/**`。
> **不要执行 `git commit` 或 `git add -A`**，完成后由总控统一验收、测试、编译与提交。

---

## 目标 1：清理 Flutter 用户界面中非必要的「ECHO」字样
- 搜索并替换 `ui-flutter/lib/` 下所有**面向用户的可见文案**中的 `ECHO`（例如 `audio_settings_page.dart`、`now_playing_overlay.dart`、`search_settings_pages.dart` 等）：
  - 改为「原生音频引擎」「音频输出链路」「原生解码与输出参数」等 Celeste 自身表述。
  - **注意**：不要改动后端协议字段名（如 `EchoNativePlayback`）和环境变量名（`CELESTE_ECHO_NATIVE`），确保前后端完全兼容。

---

## 目标 2：艺术家完整交互（右键悬停菜单 + 多选批量栏 + 艺术家详情页专辑右键）
### 2.1 新增 `ui-flutter/lib/widgets/artist_context_menu.dart`
- 复用 `showCascadingContextMenu`（桌面悬停展开级联菜单），提供：
  - `播放`（播放该艺术家全部曲目）
  - `随机播放`
  - `下一首播放`（调用 `trackAction` `next`）
  - `加入队列 · ≈ mm:ss`（汇总曲目时长，调用 `trackAction` `addQueue`）
  - `即兴混播`
  - 分隔线
  - `喜欢` / `取消喜欢`（调用 `trackAction` `favorite`）
  - `更改用户评分 >`（悬停展开 1–5 星）
  - `加入歌单 >`（悬停展开现有歌单 + `新建歌单...`）
  - 分隔线
  - `复制艺术家信息`（名称 + 专辑/曲目数）
  - `刷新/移除已缓存图像`（清除该艺术家封面缓存）
  - 可选：`进入多选`（在 `ArtistsGridPage` 中触发多选模式）
- 提供 `ArtistFavoriteButton` 供艺术家详情页使用。

### 2.2 更新 `ui-flutter/lib/pages/library_pages.dart` 与 `home_page.dart`
- **`ArtistsGridPage`（艺术家网格页）**：
  - 每个艺术家圆形头像卡片支持**鼠标右键**弹出 `showArtistContextMenu`。
  - 增加**多选模式**（顶栏提供「多选」切换按钮，也可从右键「进入多选」进入）：
    - 多选模式下，每个艺术家卡片左上角显示选中圆圈（`Icons.check_circle_rounded` / `Icons.radio_button_unchecked_rounded`），点击卡片切换选中状态（不跳详情页）。
    - 底部浮出半透明圆角批量操作条（Material 3 浮条）：左侧显示全选/反选按钮与 `已选 N / 总数`，右侧提供 `播放`、`下一首播放`、`加入队列`、`喜欢`、`加入歌单`、`即兴混播`、`关闭退出多选`。
- **`ArtistDetailPage`（艺术家详情页）**：
  - 右上角接通 `ArtistFavoriteButton`（心形收藏）和 `⋮` 省略号按钮（弹出 `showArtistContextMenu`）。
  - **补齐详情页中所有专辑卡片的右键菜单**：每张专辑卡片均支持 `onSecondaryTapDown` 弹出 `showAlbumContextMenu`！
- **`home_page.dart`**：主页「随机艺术家」圆形头像也接入右键 `showArtistContextMenu`。

---

## 目标 3：C# 管道暴露 `settings` 与 `sources`（`CelestePipeBridgeServer.cs`）
- 先阅读 `CelesteMusicPlayer/IWebPlayerServices.cs`、`CelesteMusicPlayer/MainWindow.WebSettings.cs`、`CelesteMusicPlayer/MainWindow.WebSources.cs`、`CelesteMusicPlayer/WebSettingsService.cs`、`CelesteMusicPlayer/WebSourcesService.cs`，确认精确方法签名。
- 在 `CelestePipeBridgeServer.cs` 的 `ExecuteCommandAsync` 中新增：
  - `case "settings":` 转发到 `_owner.WebSettingsAsync(msg, this)`（或对应的真实宿主方法；注意在无窗口模式下，确保 `get` / `patch` / `defaults` / `cache` / `credentials` / `fileAssoc` / `hotkeys` / `folders` / `clearRecent` / `reset` / `about` / `update` 全部正常工作，不依赖 WebView2 窗体）。
  - `case "sources":` 转发到 `_owner.WebSourcesAsync(msg)`（支持全部 7 种网络源：`webdav` / `baidu` / `jellyfin` / `emby` / `smb` / `sshfs` / `subsonic` 的 `list` / `save` / `toggle` / `sync` / `cancel` / `test` / `browse` / `clearCache` / `authorize` / `exchange`）。

---

## 目标 4：全量原版设置子页落地（新增 `ui-flutter/lib/pages/settings_subpages.dart` + 更新 `search_settings_pages.dart`）
延续现行 Symfonium 分组圆角 `Material` 卡片外观（**注意用 `Material` 不要用带背景色的 `Container`/`DecoratedBox` 包 `ListTile`**，防止触发 Flutter 3.47 断言），实现以下 4 个真实可用的设置子页，消灭设置主页上所有 `onTap: null` 占位项：

1. **歌词与封面页 (`LyricsSettingsPage`)**：
   - 接入 `settings` `get` / `patch`，涵盖 `lyrics` 与 `desktopLyrics` 现行有效项：歌词来源优先级、模糊匹配、隐藏空行、对齐、行距、时间偏移(ms)、主歌词字号/字体、译文与罗马音、保存策略、缺歌词/缺封面自动下载、优先内嵌封面、歌词/封面目录，以及桌面歌词开关、无歌词/暂停隐藏、锁定、鼠标穿透、横/竖排、字号、缩放、不透明度、配色模式、音乐响应光晕。
2. **管理媒体源页 (`MediaSourcesPage`)**：
   - **本地媒体源**：读取并展示 `folders` / `settings` 的监视文件夹列表，支持添加（输入路径或调后端选择）/ 删除媒体源，以及媒体库扫描规则（文件夹变化自动更新、自动展开 CUE、移除失效曲目、忽略过短文件及阈值、最近播放天数、禁止从磁盘删除）。
   - **网络音乐源（全部 7 种，接通 `sources` 命令）**：展示已配置的网络源列表（显示类型徽标：WebDAV / 百度网盘 / Jellyfin / Emby / SMB / SSHFS / Subsonic、名称、地址、启停开关、同步状态），支持**新建/编辑网络源弹窗**（按所选 provider 动态展示对应字段）、测试连接、立即同步/取消同步、清空网络缓存、百度网盘授权按钮。
3. **离线、缓存与系统集成页 (`CacheSystemSettingsPage`)**：
   - **缓存与存储**：调用 `settings` `cache` 查看并一键清理封面缓存 / 转码缓存（**绝对不展示已废弃的 DSD 预载/缓存项**），配置转码缓存上限(MB)、网络缓存上限(MB)、清理最近播放。
   - **在线服务**：在线搜索默认平台（MusicBrainz / iTunes）、Last.fm 开关与最少收听秒数/比例、账号凭据状态展示。
   - **Windows 桌面与系统集成**：点击关闭行为（退出/最小化/托盘）、随 Windows 启动、启动恢复曲库/播放/自动起播、任务栏播放条、接入系统媒体控制 SMTC、全局热键总开关与热键列表、文件关联状态、迷你播放器与零散播放窗背景偏好。
4. **高级与关于页 (`AdvancedAboutPage`)**：
   - 按分组恢复默认设置（`settings` `reset`）、连接与后台诊断信息（`diagnostics`）、版本信息与在线检查更新（`settings` `about` / `update`）。

---

## 验收与自检
1. 新增单元测试 `ui-flutter/test/pack2_settings_artists_test.dart`：
   - 验证 `ArtistsGridPage` 右键弹出级联菜单、多选模式选中与批量操作栏触发 `trackAction` / `playAll`；
   - 验证 `ArtistDetailPage` 专辑卡片右键弹出专辑菜单、顶部 `⋮` 弹出艺术家菜单；
   - 验证 `MediaSourcesPage` 渲染本地媒体源与全部 7 种网络源类型并发送 `sources` 命令；
   - 验证 `LyricsSettingsPage`、`CacheSystemSettingsPage`、`AdvancedAboutPage` 读写 `settings` 命令且不含废弃 DSD 缓存项与 `ECHO` 字样。
2. 执行 `dotnet build CelesteMusicPlayer\CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained` 确保 0 错误。
3. 格式化修改的 Dart 文件，不要执行 `git commit`。
