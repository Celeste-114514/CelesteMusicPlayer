<img src="CelesteMusicPlayer/Assets/AppIcon.png" alt="Celeste" width="84" />

# CelesteMusicPlayer

**一个采用 Flutter Windows 原生桌面界面 + .NET 10 原生 HiFi 音频后端的本地音乐播放器。**

全新界面以 **Symfonium（平板端）** 高度自由的五层外观体系为设计蓝本，融合 **BiliPai** 风格的液态玻璃（Liquid Glass）与柔和磨砂材质；通过本机命名管道桥接现有 **.NET 10 / C# + C++ / Rust 原生音频后端**，在享受 60/120fps 丝滑原生桌面的同时，完整保留 WASAPI 独占 / ASIO / DSD DoP / SACD ISO / bit-perfect / DSP / OPRA 耳机校正 / SQLite 极速曲库与 Mp3tag 式标签工作台。

- 📬 联系作者：[t.me/celesteabsolomb](https://t.me/celesteabsolomb)
- ☕ 支持项目：[爱发电（afdian.com/a/celeste_114514）](https://afdian.com/a/celeste_114514)
- 📜 历史更新历程：[WebView2 时期更新日志（v26.11.1 – v26.11.23.3）](docs/CHANGELOG-WEBVIEW2.md) · [WinUI 3 时期更新日志（v1.0.0 – v26.10.20）](docs/CHANGELOG-WINUI.md)

> 代码主要由 AI 协作生成；所有功能参考与派生组件均在文末与 [LICENSE](LICENSE) 中如实披露。

---

## ✨ 核心特性

### 🎨 Symfonium 五层外观引擎 × BiliPai 液态玻璃
- **五层解耦定制体系**：色彩与主题（支持封面动态取色 / AMOLED 纯黑 / 高对比度）→ 表面材质（纯色 Material 3 / 柔和磨砂 / **BiliPai 液态玻璃**）→ 壳层骨架（悬浮透视底栏、导航栏左右切换、卡片圆角与密度）→ 首页板块排序 → 细节插槽（动态音质字符串公式、4 种进度条样式）。
- **6 套专属软件风格「正在播放」横屏界面**：
  - **Apple Music 风格**（默认经典双栏沉浸）
  - **TIDAL 风格**（封面取色纯底 + 大方正封面 + 底部通栏播控，支持歌词放左侧 / 右侧 / 隐藏）
  - **Samsung Music 风格**（封面光晕双栏横屏 + 实时滚动歌词区，支持左右互换）
  - **Stellar Material 风格**（横屏双栏 + `✦ LOSSLESS ✦` 徽章 + 柱状波形进度条 + Material 3 非对称大播控）
  - **Spotie 风格**（封面深邃渐变 + 亮绿/强调色歌名 + 圆角方形播放键）
  - **Qobuz 风格**（深沉磨砂录音室底 + `Hi-Res AUDIO` 编辑部徽章 + 精致白环播控）
- **全域材质统一与悬浮透视**：液态玻璃与磨砂全面覆盖悬浮播放条（滚动封面实时从背后折射虚化）、右侧悬浮队列抽屉、右键级联菜单、搜索框胶囊、导航栏选中胶囊与对话框。
- **方案导入导出（整包 + 零散窗口独立包）**：支持导入 Symfonium 主题 JSON 与 Celeste 完整方案 JSON，也支持**独立导出/导入零散窗口样式包**（不覆盖主界面设置）。

### 🪟 原生 C# 零散窗口生态（全盘接入外观系统）
- 标题栏一键呼出：**桌面歌词**、**迷你悬浮播放器**、**零散播放窗口**（纯内存临时队列，拖入即播不污染曲库），另有**系统托盘右键菜单**与**任务栏播放器**。
- 11 项精细零散窗口皮肤参数（材质、不透明度、字号、独立圆角、独立进度条、封面圆角、玻璃高光、氛围渐层、托盘封面卡开关、任务栏紧凑/胶囊/极简风格），并内置 CJK 感知 GDI+ 字体渲染，清晰锐利不退回宋体。

### 🎵 HiFi 音频内核与专业 DSP
- **广泛无损与高解析格式**：FLAC / ALAC / WAV / APE / WavPack / TTA / MP3 / AAC / OGG / Opus / **DSD（DSF / DFF / DST 压缩）** / **SACD ISO 镜像直出** / **CUE 分轨**。
- **三大输出模式 & 多后端**：WASAPI 共享 / WASAPI 独占 / ASIO 喂料器直出；支持 ECHO 核心 / Native2 自研 C++ 内核 / 托管渲染切换；bit-perfect 实时链路指示灯。
- **DSP 全盘采用 FluidEQ & OPRA 耳机校正**：当前新界面的 DSP 信号链统一由 **FluidEQ** 驱动（专业参数 EQ / 曲线、OPRA 在线耳机校正数据库，支持 AutoEq 检索与一键还原）。原 12 模块旧 DSP（压缩器、声道矩阵、立体声场、耳机 Crossfeed、SRC 升频、卷积房间校正 FIR、安全限幅与 ReplayGain 响度归一化等）代码仅保留在仓库内供参考，**不在新界面启用**。

### 📚 极速曲库、详尽排序与 Mp3tag 式标签工作台
- **全域详尽排序（直选下拉菜单 + 自动记忆）**：专辑（7 维）、艺术家（5 维）、全部曲目（9 维）、专辑详情（5 维）、艺术家详情（专辑/曲目双区独立排序）、流派（4 维）、搜索结果（7 维）全部支持点击直选排序维度与独立升降序翻转，自动持久化记忆。
- **艺术家头像自定义**：满幅高清裁切（无内嵌方框），支持 **圆形 / 圆角方形 / 超椭圆 / 方形** 四种头像形状自由切换，支持自定义图片与四宫格/唱片叠层生成。
- **Mp3tag 式双栏标签工作台**：批量编辑、文件名↔标签互填、正则替换、批量重命名、内嵌封面编辑与改动快照回滚。
- **多协议网络曲库**：多协议网络曲库：支持 WebDAV/百度网盘/Jellyfin/Emby/SMB/SSHFS/Subsonic多协议网络媒体来源

---

## 🛠️ 技术栈

| 层级 | 技术选型 |
| --- | --- |
| **桌面前端界面** | **Flutter (Windows Native x64)** — Skia/Impeller 硬件加速渲染、BiliPai 液态玻璃光学引擎 |
| **本地通信桥** | Windows 命名管道（Named Pipe JSON `celeste.command` / `celeste.reply` 实时双向事件流） |
| **核心后台运行时** | **.NET 10 / C# (win-x64)** — 零 WinUI 3 / Windows App SDK 依赖 |
| **原生音频与 DSP** | `celeste_audio_core.dll`（ECHO 内核）、`celeste_core.dll`（Native2）、`celeste_dsp_core.dll`、`fluideq_dsp.dll`、NAudio、FFmpeg |
| **数据与系统集成** | SQLite（P2 统一元数据缓存）、TagLibSharp、SkiaSharp、Win32 原生托盘/任务栏/DWM 圆角/SMTC/全局热键 |

---

## 🔨 构建与运行

需要：**.NET 10 SDK** + **Flutter SDK（Windows Desktop）**。

```powershell
# 1. 编译 C# 后台（Release win-x64）
dotnet build CelesteMusicPlayer/CelesteMusicPlayer.csproj -c Release -r win-x64 --no-self-contained

# 2. 编译 Flutter Windows 原生界面（Release）
cd ui-flutter
flutter build windows --release

# 3. 一键打包双 NSIS 安装包（框架依赖 + 自包含 + SHA256SUMS.txt）
powershell -ExecutionPolicy Bypass -File tools\package-installers.ps1
```

正式安装包提供两个变体（可直接覆盖安装，设置与曲库保留）：
- `CelesteMusicPlayer-Setup-<版本>.exe` —— 框架依赖版（体积小，需本机已装 .NET 10 桌面运行时）
- `CelesteMusicPlayer-Setup-SC-<版本>.exe` —— 自包含版（内置全部运行时，开箱即用）
- `SHA256SUMS.txt` —— 安装包 SHA-256 校验清单（供应用内更新校验）

---

## 📝 最新更新日志

### v26.12.15（2026-12-15）— 正确性收口、大曲库性能与 CI 绿灯版

- ✅ **核心数据正确性收口**
  - **专辑分组改用后端真值**：C# 桥接批量下发 `discNumber` 与真实 `isFavorite`，Flutter 优先复用后台 `WebAlbumEntry` 分组并按 `(碟号, 曲目号, 标题)` 排序，彻底解决不同艺术家同名专辑误合并与多碟套装交错问题；首页随机推荐改用会话级动态种子。
  - **搜索页真实筛选与无截断懒加载**：重构为 `CustomScrollView` + `SliverFixedExtentList` 懒加载，补齐艺术家/专辑右键菜单，接通真实 `allArtists` / 流派 / 仅喜爱筛选，横向区支持「展开全部」。
  - **队列抽屉完整可编辑**：C# `WebQueueService` 新增 `remove` 与 `clear`；前端支持超过 200 首自动/手动分页加载、单行移除与一键清空队列。
  - **播放顺序以后台快照为唯一真值源**：`LivePlaybackState` 同步后台 `playbackOrder` / `shuffle` / `repeat`，完整支持 `Sequential / ListLoop / TrackLoop / Random / TrackOnce` 五种模式（含单曲循环图标）。
- 🌞 **亮色主题、玻璃性能与交互打磨**
  - **亮色底栏可读性修复**：`SymfoniumPalette` 新增 `barFg` / `barFgMuted`，替换全部硬编码白字，浅色纯色/磨砂/液态玻璃底栏均高对比清晰可读；播放键图标随强调色亮度自动黑白切换。
  - **液态玻璃与进度条重绘隔离**：`ProfileMaterial` 与 `CelesteSeekBar` 均加 `RepaintBoundary` 降低 GPU 开销，悬停动效联动 `CelesteMotion.reduced` / 动效速度。
  - **真实睡眠定时与桌面快捷键**：接通睡眠定时弹窗（15–90 分钟 / 播完当前曲暂停 / 取消），隐藏 3 个未完工曲库分类，新增 `Ctrl+F`、`Ctrl+↑/↓`、`M` 静音快捷键并写入 `F1` 速查窗。
  - **去占位与去假数据**：移除专辑右键未实现项与废弃 DSD 缓存设置索引；无真实音频信息时不再编造 Hi-Res/无损与随机假波形；明确 DSP 全盘采用 **FluidEQ**。
- 🛠️ **CI 绿灯修复**：补齐 `CelesteMusicPlayer.Core.csproj` 对 `FluidEqService` / `FluidEqNative` / `OpraService` 的编译引用，GitHub Actions 构建与回归测试全绿通过。

### v26.12.14（2026-12-14）— Flutter 原生桌面新纪元 🎉

本次为跨代里程碑版本，正式切换至 **Flutter Windows 原生桌面界面 + .NET 10 命名管道原生后端** 架构：

- 🎨 **Symfonium 五层外观引擎与 6 大软件风格播放页**
  - 完整落地五层外观配置模型、动态音质字符串模板引擎、Symfonium/Celeste 双向 JSON 导入导出。
  - 精还原 **Apple Music / TIDAL / Samsung Music / Stellar Material（横屏）/ Spotie / Qobuz** 6 套专属「正在播放」横屏界面；TIDAL 与 Samsung Music 支持歌词左侧/右侧/隐藏一键切换；所有播放页统一 100% 不透明封面动态取色底座与顶部居中白条收起把手。
- 🫧 **BiliPai 级全域液态玻璃与悬浮透视播放条**
  - 重塑 `ProfileMaterial` 光学模型（高明度柔焦虚化 + 色彩提振 + 银白折光高光边 + 悬浮阴影），全面覆盖悬浮播放条、右侧悬浮队列抽屉、右键级联菜单、搜索框胶囊、导航栏选中态与对话框。
  - 主界面改 `Stack` 悬浮覆盖架构，滚动封面实时从半透明播放条背后折射穿过，全页面补齐底部安全留白不遮挡末行。
- 🔀 **全域详尽排序系统（直选菜单 + 自动持久化）**
  - 升级 `SymfoniumSortBar` 为点击弹出带勾选状态的直选菜单 + 独立升降序按钮，覆盖专辑（7 维）、艺术家（5 维）、全部曲目（9 维）、专辑详情、艺术家详情、流派与搜索结果 7 大页面，自动记忆各页排序偏好。
- 🪟 **零散窗口全面接入外观系统 + 独立样式包导入导出**
  - 迷你播放器、零散播放窗口、托盘右键菜单、任务栏播放器全部接通 11 项精细皮肤参数与 Win11 DWM 圆角；支持整包与独立零散窗口 JSON 导入导出；根治 C# GDI+ 中文字体退回宋体问题。
- 👤 **艺术家聚合与头像全面优化**
  - 「专辑艺术家」改按专辑规范 `albumArtist` 聚合，杜绝单曲合作歌手刷屏与单字无头像问题；修复头像「圆里套小方块」穿帮，新增 **圆形 / 圆角方形 / 超椭圆 / 方形** 四种头像形状自定义；专辑详情页恢复清爽单列通栏布局。
- 🎛️ **音效与标签工作台**
  - 新增 Mp3tag 式双栏标签工作台、OPRA 耳机校正搜索与一键还原、精调 EQ 与实时波形/波浪进度条。

---

### 📜 历史版本更新历程

想要了解 CelesteMusicPlayer 从初代至今的完整演进过程，请查阅对应时期的专属历程页：

- 🌐 **[WebView2 时期更新日志（v26.11.1 — v26.11.23.3）](docs/CHANGELOG-WEBVIEW2.md)** — 移除 WinUI 3 与 Windows App SDK、全面转向 WebView2 自绘外壳、3D 莱茵唱片室、原生 ASIO DSD64–512 与桌面歌词重做。
- 🪟 **[WinUI 3 时期更新日志（v1.0.0 — v26.10.20）](docs/CHANGELOG-WINUI.md)** — 从 v1.0.0 起步到 WASAPI 独占、ASIO 喂料器、ECHO / Native2 内核、SACD ISO、ReplayGain、DSP 信号链、WebDAV 与独立更新助手的完整演进。

---

## 📄 许可证

本项目采用 **[AGPL-3.0-or-later](LICENSE)** 许可（仓库内 `native/dsp-core/audio-engine/` 主体衍生自 ECHO 的 AGPL-3.0 版本，详见 [LICENSE](LICENSE)「ECHO 派生代码」章节）。

第三方组件（`native/echo-core/` 的 LGPL-3.0 内核、TagLibSharp 的 LGPL-2.1 等）各自保留原有许可，详见 [LICENSE](LICENSE)「第三方组件」小节。

---

## 软件截图<img width="2560" height="1392" alt="QQ20261215-024702" src="https://github.com/user-attachments/assets/9f24d8ac-bd8f-4e5a-a002-31ba1d3fd9b9" />
<img width="1983" height="1055" alt="QQ20261215-024213" src="https://github.com/user-attachments/assets/229fe1d5-32cf-4a10-acf6-523bd2c38aff" />
<img width="1983" height="1055" alt="QQ20261215-024027" src="https://github.com/user-attachments/assets/d6675079-7cdc-4bfd-a66e-53640f5747c6" />
<img width="1983" height="1055" alt="QQ20261215-024007" src="https://github.com/user-attachments/assets/ea194a9a-a634-4ba5-9de9-e14e8dae0e0f" />
<img width="2245" height="1109" alt="QQ20261215-023816" src="https://github.com/user-attachments/assets/e5a1c3d0-838e-4182-abb3-bf9d3afe2f78" />
<img width="2245" height="1109" alt="QQ20261215-023739" src="https://github.com/user-attachments/assets/9e20308e-0f05-4caf-983c-7ec627a8a6d5" />
<img width="2245" height="1109" alt="QQ20261215-023717" src="https://github.com/user-attachments/assets/e8ba7925-2100-4bac-871f-1f2f5461f62f" />
<img width="1280" height="720" alt="QQ20261215-022644" src="https://github.com/user-attachments/assets/0722ad68-75d8-4643-83b7-a43fca6579d3" />
<img width="1280" height="720" alt="QQ20261215-022618" src="https://github.com/user-attachments/assets/3671058e-27cb-472f-808a-2f86e8aae47b" />
<img width="1280" height="720" alt="QQ20261215-022509" src="https://github.com/user-attachments/assets/3397e0f8-c724-4470-8054-94acfc7c7323" />
<img width="1280" height="720" alt="QQ20261215-022501" src="https://github.com/user-attachments/assets/ab32f20e-60ec-425d-ac9e-ed77448b6234" />


## 🙏 参考项目与致谢

- [Symfonium](https://symfonium.app/) —— 平板端五层高度自定义外观体系与界面布局灵感
- [BiliPai](https://github.com/) —— 液态玻璃（Liquid Glass）通透光学层次与悬浮胶囊质感参考
- [MusicPlayer2](https://github.com/zhongyang219/MusicPlayer2) —— 播放列表、标签编辑、DSD 处理思路参考
- [ECHO-NEXT](https://github.com/moekotori/ECHO) —— 封面分档缓存、音频链路面板、任务栏播放条、DSP 与独占输出内核参考/派生
- [RHINE / RhineLabUI](https://github.com/LBEILC)（MIT）—— 3D 唱片机渲染器
- 开源组件：[Flutter](https://flutter.dev/)、[FFmpeg](https://ffmpeg.org/)、[NAudio](https://github.com/naudio/NAudio)、[TagLibSharp](https://github.com/mono/taglib-sharp)、[SkiaSharp](https://github.com/mono/SkiaSharp)、[Microsoft.Data.Sqlite](https://github.com/dotnet/efcore)、[ToolGood.Words.Pinyin](https://github.com/toolgood/ToolGood.Words)、[NSIS](https://nsis.sourceforge.io/)
