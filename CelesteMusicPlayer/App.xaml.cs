using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 应用程序入口。
    /// </summary>
    public partial class App
    {
        // W13：不再是 WinUI Application/Window 宿主。这里只保存**业务宿主**引用，
        // 真正的窗口是原生 HWND（主网页 / 迷你 / 零散各自持有）。
        private MainWindow? _owner;
        private WebQuickPlayerWindow? _quickWindow;

        [DllImport("user32.dll")]
        private static extern bool SetForegroundWindow(nint hWnd);

        [DllImport("user32.dll")]
        private static extern bool ShowWindow(nint hWnd, int nCmdShow);

        private const int SwRestore = 9;

        public App()
        {
            StartupLog.Write("App ctor");

            // 桌面歌词要浮在桌面上：WebView2 默认底色是不透明白，而「合成宿主」形态根本没有
            // DefaultBackgroundColor 属性可设，官方给的唯一办法就是这个环境变量。
            // ⚠ 必须在任何 WebView2 环境创建之前设置，所以放这儿（App ctor 比所有窗口都早）。
            try { Environment.SetEnvironmentVariable("WEBVIEW2_DEFAULT_BACKGROUND_COLOR", "0x00000000"); }
            catch (Exception ex) { StartupLog.WriteException("App.WebView2Transparent", ex); }

            // 修复 WinUI3 已知 bug（microsoft-ui-xaml #10805/#11024）：
            // MenuFlyoutItem 等右键菜单控件在非中文首选语言下，中文会走错误字形
            // 渲染路径，显示成「瘦长/斜」的日文样式字形（如「添」「复」等）。
            // 显式把首选语言设为简体中文，让菜单控件回退到正确的中文字形路径。
            // 注意：必须在 InitializeComponent() 之前设置——XAML 模板/资源在
            // InitializeComponent 阶段就按当前语言解析字形，之后再设不会生效。
            // 标签必须是标准 BCP-47 的 "zh-CN"（简体中文·中国），而非无效的
            // "zh-Hans-CN"（脚本标签与区域标签不能拼接）。
            try
            {
                System.Globalization.CultureInfo.CurrentUICulture = System.Globalization.CultureInfo.GetCultureInfo("zh-CN");
            }
            catch (Exception ex) { StartupLog.WriteException("App.PrimaryLanguageOverride", ex); }

            // 低延迟 GC（2026-09-22 加，针对**独占模式**偶发卡顿）：
            // .NET 的 gen2 / 大对象堆回收是 STW（stop-the-world）——它会暂停**所有**托管线程，
            // 音频渲染线程也不例外，再高的线程优先级、MMCSS "Pro Audio" 也躲不掉。
            // 实测渲染线程被挂起 34~101ms，而设备缓冲只有 100ms → 挂起超过缓冲就是可闻断音。
            // 同一台机器上 ECHO 不卡，而它是 Rust 写的、**没有 GC**，现象高度吻合。
            // SustainedLowLatency：让运行时尽量把 gen2 回收放到后台、避免长时间阻塞式 STW，
            // 专为"整个进程生命周期都需要低延迟"的场景设计（设一次即可，不要反复切换）。
            //
            // ⚠ 2026-10-07 修正：原注释说"代价是内存占用略高"——实测是严重偏高。
            //   SustainedLowLatency 会让 GC 几乎不回收，垃圾全堆着不还：
            //   3609 首曲库加载完就到 449MB 私有内存；播到第 5 首时整进程 1.4GB，
            //   而其中托管堆只有 100~160MB —— 差额全是「没被回收的垃圾」。
            //   这个 GC 模式是为**独占模式**的 STW 卡顿设计的，可你现在用
            //   OutputMode=Shared（日志实测都是这个值）——系统混音器在下游兜着，
            //   根本没有独占那个 STW 卡顿问题，却白白付了内存的代价。
            // 现在改成：只在独占 / ASIO 模式下开低延迟 GC，共享模式用默认 GC（正常回收）。
            // 依据：SettingsWindow 的 OutputModeCombo 只有三个取值
            //   Shared / WasapiExclusive / Asio（见 SettingsWindow.xaml.cs:447-449），
            //   后两者都是独占或类独占（设备直出、不经系统混音器），保留低延迟 GC。
            //   ⚠ 共享模式那个 Tag 是 "Shared" 不是 "WasapiShared"（2026-10-08 订正）。
            // 若将来切到独占模式，NativeWasapiExclusiveOut / NativeCoreOutput 里还有渲染线程的
            //   实时探针（GC.GetTotalMemory + LatencyMode）可以继续观察卡顿。
            try
            {
                string mode = (AppSettingsStore.Load().OutputMode ?? string.Empty).Trim();
                bool exclusive =
                    string.Equals(mode, "WasapiExclusive", StringComparison.OrdinalIgnoreCase) ||
                    string.Equals(mode, "Asio", StringComparison.OrdinalIgnoreCase);

                if (exclusive)
                {
                    System.Runtime.GCSettings.LatencyMode = System.Runtime.GCLatencyMode.SustainedLowLatency;
                    StartupLog.Write($"[GC] 独占/ASIO 输出({mode}) → 低延迟回收模式 LatencyMode={System.Runtime.GCSettings.LatencyMode} IsServerGC={System.Runtime.GCSettings.IsServerGC}");
                }
                else
                {
                    // Interactive：面向桌面应用的默认模式，正常回收内存。
                    // 明确写出来而不是「什么都不做」，是为了让下次看日志的人知道这里是有意为之。
                    System.Runtime.GCSettings.LatencyMode = System.Runtime.GCLatencyMode.Interactive;
                    StartupLog.Write($"[GC] 共享输出({mode}) → 用默认回收模式 LatencyMode={System.Runtime.GCSettings.LatencyMode} IsServerGC={System.Runtime.GCSettings.IsServerGC}（低延迟模式只对独占有意义，不开）");
                }
            }
            catch (Exception ex) { StartupLog.WriteException("App.GCLatencyMode", ex); }

            // W13：旧的 App.xaml 资源字典随 XAML 一起下线，这里不再 InitializeComponent。

            // 非 UI 线程的未处理异常:记录详情以便定位(否则弹实时调试器)
            AppDomain.CurrentDomain.UnhandledException += (_, exArgs) =>
            {
                try
                {
                    StartupLog.WriteException("AppDomain.UnhandledException", exArgs.ExceptionObject as Exception);
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.xaml.cs", caught); }
            };

            // W13：WinUI 的 Application.UnhandledException 随 XAML 一并下线。
            // UI 线程上的未处理异常同样落到 AppDomain 钩子（下面那个），只记日志不弹原生对话框。
            // 消息队列里执行的委托由 NativeMessagePump 逐个 try/catch 兜住并写日志，
            // 不会因为一个回调抛异常就把整个消息循环带走。
        }

        /// <summary>W13：结束原生消息循环（原来直接调 WinUI 的 Application.Exit）。</summary>
        internal void Exit()
        {
            try { AppSettingsStore.MarkAppCleanExit(); }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.Exit", caught); }
            StartupLog.Write("App.Exit: quitting native message pump");
            Microsoft.UI.Dispatching.NativeMessagePump.Quit(0);
        }

        /// <summary>原生入口（Program.Main 调用）：取代原来的 Application.Start + OnLaunched。</summary>
        internal void Run(string[] args)
        {
            // 醒目 startup banner:让用户/排错者一眼看出当前跑的是哪个版本、日志在哪
            string procVer = "unknown";
            try { procVer = typeof(App).Assembly.GetName().Version?.ToString() ?? "unknown"; } catch { }
            StartupLog.Write("=======================================================");
            StartupLog.Write("=== CelesteMusicPlayer v" + procVer + " 启动 ===");
            StartupLog.Write("=== 日志目录: " + AppLog.LogsDirectory + " ===");
            StartupLog.Write("=== 今天: " + AppLog.PathFor(LogCategory.App) + " ===");
            StartupLog.Write("=== 过滤规则: " + AppLog.FilterDescription + " ===");
            StartupLog.Write("=== PID=" + Environment.ProcessId + "  启动时间=" + DateTimeOffset.Now.ToString("yyyy-MM-dd HH:mm:ss") + " ===");
            StartupLog.Write("=======================================================");
            StartupLog.Write("OnLaunched");
            // 2026-10-07 内存排查：启动基线。后续起播/切歌/视频背景都会再打一行，可直接看出增量归属。
            MemProbe.Log("OnLaunched");
            // 每 5 秒一行周期采样，抓「不切歌也在慢慢涨」这类泄漏。
            // 只观察不回收，不干扰播放。排查完记得让用户关掉（见下方环境变量开关）。
            try
            {
                if (Environment.GetEnvironmentVariable("CELESTE_MEMPROBE") == "1")
                {
                    MemProbe.StartSampling(5);
                    StartupLog.Write("[MEM] 周期采样已开启（CELESTE_MEMPROBE=1，每 5 秒一行）");
                }
            }
            catch (Exception caught) { StartupLog.WriteException("App.OnLaunched.memprobe", caught); }
            // W13：Application.Resources（给 XAML Binding 用的列宽资源）随 XAML 下线；
            // 列宽实例本身仍由原生标签/播放列表逻辑直接使用。

            // 诊断模式：不建窗口、不进曲库，把现场打包成一份文本后直接退出。
            // 界面起不来的时候用户仍然拿得到报告（这也是这条路径存在的理由）。
            if (HasCommandLineFlag("--export-diagnostics"))
            {
                try
                {
                    string reportPath = CrashReportService.Export(
                        "命令行 --export-diagnostics",
                        new[] { "以命令行诊断模式运行（本次没有创建主窗口，也没有加载曲库）。" });
                    StartupLog.Write("[diagnostics] 命令行导出完成：" + reportPath);
                }
                catch (Exception caught)
                {
                    StartupLog.WriteException("App.OnLaunched.exportDiagnostics", caught);
                }

                Environment.Exit(0);
                return;
            }

            // P3 无窗口命名管道桥接模式（供 Flutter Windows 原生前端直连现有 C# 后台，不建 WebView2；
            // 托盘图标常驻，右键菜单经管道事件联动 Flutter 主窗口）
            if (HasCommandLineFlag("--pipe-bridge"))
            {
                string? customPipe = GetCommandLineOption("--pipe-name=");
                string? parentPidRaw = GetCommandLineOption("--parent-pid=");
                MainWindow.HeadlessBridgeMode = true;
                try { LibraryDb.EnsureMigrated(); }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.OnLaunched.PipeBridge.LibraryDb", caught); }
                MainWindow bridgeHost = new();
                _owner = bridgeHost;
                Action requestShutdown = () =>
                {
                    bridgeHost.DispatcherQueue.TryEnqueue(() =>
                    {
                        try { bridgeHost.DisposeAudioForShutdown(); } catch { }
                        try { AppSettingsStore.MarkAppCleanExit(); } catch { }
                        try { Exit(); } catch { }
                        Environment.Exit(0);
                    });
                };
                bridgeHost.StartPipeBridgeSession(customPipe, requestShutdown);

                // 若指定了前端父进程 PID，则监控其生命周期：前端一旦退出，后台立刻自动退出，不残留进程。
                if (int.TryParse(parentPidRaw, out int parentPid) && parentPid > 0)
                {
                    // 更新交接时告知助手：除了本后台，还要等这个 Flutter 前端进程退出并解锁 celeste_ui.exe。
                    UpdateService.FrontendProcessId = parentPid;
                    System.Threading.Tasks.Task.Run(() =>
                    {
                        try
                        {
                            using var parent = Process.GetProcessById(parentPid);
                            parent.WaitForExit();
                        }
                        catch { }
                        StartupLog.Write($"[PipeBridge] 前端父进程(PID={parentPid})已退出，后台自动退出");
                        requestShutdown();
                    });
                }

                StartupLog.Write("[PipeBridge] 无窗口后台桥接模式已启动 pipe=" + (customPipe ?? CelestePipeBridgeServer.DefaultPipeName));
                return;
            }

            // 双击音频文件打开：命令行参数里带的那个音频文件路径（没有就是 null）
            string? externalFile = QuickPlayLauncher.TryGetFileFromCommandLine();
            StartupLog.Write("OnLaunched externalFile=" + (externalFile ?? "(none)"));

            // 单实例：已经有一个实例在跑，就把命令转交给它，本进程立刻退出，
            // 不弹第二个窗口、也不让两处同时出声。
            bool primary = QuickPlayLauncher.TryBecomePrimary();
            if (!primary)
            {
                StartupLog.Write("已有实例在运行，转交命令后退出本进程");
                QuickPlayLauncher.SendToRunningInstance(externalFile != null ? "QUICK:" + System.Text.Json.JsonSerializer.Serialize(QuickPlayLauncher.FilesFromCommandLine()) : HasCommandLineFlag("--quick") ? "QUICK:[]" : "ACTIVATE:");
                Environment.Exit(0);
                return;
            }

            // 主实例：清掉上次异常退出残留的命令文件，然后开始监听后续双击
            QuickPlayLauncher.ClearStaleRelayFiles();
            QuickPlayLauncher.StartListening(Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread(), HandleRelayCommand);

            // 运行标记要在建窗口之前写：一旦进到 XAML 解析阶段就崩，下次启动也能说出来。
            // 放在单实例判定之后 —— 第二个实例不该把正在跑的那个的标记清掉。
            try { AppSettingsStore.MarkAppStart(); }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.OnLaunched.MarkAppStart", caught); }

            // 主题色：必须在窗口创建前覆盖系统强调色资源键（渲染后修改会触发 WinUI 原生崩溃）
            try
            {
                ThemeColorService.ApplyThemeResources(AppSettingsStore.Load());
            }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.xaml.cs", caught); }

            // 开机自启动注册表按设置校正（幂等）：
            // 安装包（NSIS）安装时会直接写 Run 项，设置里关闭后原先不会被清理。
            // 每次启动都同步一次，设置是关的就清掉残留 → 修复「设置里关着却仍开机自启」。
            AutoRunHelper.SyncWithSettings();

            if (externalFile != null || HasCommandLineFlag("--quick"))
            {
                var quick = QuickPlayerCoordinator.Show(); _quickWindow = quick;
                quick.Closed += (_, _) => { AppSettingsStore.MarkAppCleanExit(); QuickPlayLauncher.Release(); _quickWindow = null; Exit(); };
                _ = quick.EnqueueAsync(QuickPlayLauncher.FilesFromCommandLine(), replace: true);
                StartupLog.Write("[quick.audit] startup diverted before LibraryDb.EnsureMigrated and MainWindow construction");
                return;
            }

            // File activation now uses the same web session. The standalone implementation remains archived in source.

            // ============================================================
            // 启动加载动画刻意**不**另开窗口，而是盖在主窗口自己身上（见
            // MainWindow.StartupLoading.cs）。原因：另开一个窗口看着就像另一个程序，
            // 而且那 8000 多行 XAML 解析期间它一帧都画不出来，反而更尴尬。
            // 主窗口 Activate 之后用户看到的是「主窗口 + 转圈遮罩」，曲库恢复完自动揭开。
            // ============================================================
            try
            {
                // Phase E：曲库 SQLite 迁移/初始化（首次建库时自动备份旧 JSON，窗口和任何 store 前先就绪）
                try
                {
                    LibraryDb.EnsureMigrated();
                }
                catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.OnLaunched.LibraryDb", caught); }

                // 双击音频文件：一律打开主界面播放（不再另开独立小窗口）。
                // 文件路径交给主窗口，等它把曲库恢复流程走完再播，避免和「启动续播」抢同一条播放链路。
                // W13：MainWindow 现在是**纯业务宿主**（不是窗口），不再 Activate / 隐藏。
                MainWindow main = new();
                main.PendingStartupFile = externalFile;
                _owner = main;
                StartupLog.Write(externalFile != null
                    ? "MainWindow business host created（待播外部文件）"
                    : "MainWindow business host created");

                main.StartWebShellSession();
                StartupLog.Write("Web shell session started (native host)");
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("OnLaunched", ex);
                throw;
            }

            // 首次运行：引导用户勾选要关联哪些音频格式（Bandizip 那种做法），只弹一次。
            // 双击文件启动（externalFile != null）时不弹 —— 那种情况下用户要的是马上出声。
            if (externalFile == null)
            {
                ScheduleFirstRunAssociationPrompt();
            }
        }

        /// <summary>
        /// 零散直达启动：只开零散播放窗口（引擎 / 队列 / 歌词 / 可视化全部自持，
        /// 不建主窗口、不读曲库）。返回 false = 开窗失败，调用方回落正常主窗口路径。
        /// </summary>
        /// <summary>
        /// 首次运行弹出「文件关联」窗口。
        ///
        /// 两个刻意的处理：
        /// 1) 先写标记再弹窗 —— 万一弹窗本身失败（比如窗口创建异常），也不会每次启动都弹，
        ///    用户还有设置界面里的「关联文件…」可以手动打开。
        /// 2) 压到 Idle 优先级入队 —— 让主界面先渲染出来，避免刚启动就两个窗口抢焦点、
        ///    看起来像卡住。
        /// </summary>
        private void ScheduleFirstRunAssociationPrompt()
        {
            try
            {
                AppSettingsState settings = AppSettingsStore.Load();
                if (settings.FileAssociationPromptShown) return;

                settings.FileAssociationPromptShown = true;
                AppSettingsStore.Save(settings);

                Microsoft.UI.Dispatching.DispatcherQueue? queue =
                    Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread();
                if (queue == null)
                {
                    if (_owner is MainWindow associationOwner) associationOwner.ShowWebPage("settings");
                    return;
                }

                if (!queue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () =>
                {
                    try { if (_owner is MainWindow associationOwner) associationOwner.ShowWebPage("settings"); }
                    catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("App.FirstRunAssociation", caught); }
                }))
                {
                    StartupLog.WriteException("App.FirstRunAssociation", new InvalidOperationException("TryEnqueue 返回 false，首次引导未显示"));
                }
            }
            catch (Exception caught)
            {
                global::CelesteMusicPlayer.StartupLog.WriteException("App.ScheduleFirstRunAssociationPrompt", caught);
            }
        }

        /// <summary>命令行里有没有某个开关（诊断模式这类一次性动作只认这个）。</summary>
        private static bool HasCommandLineFlag(string flag)
        {
            try
            {
                foreach (string arg in Environment.GetCommandLineArgs())
                {
                    if (string.Equals(arg, flag, StringComparison.OrdinalIgnoreCase)) return true;
                }
            }
            catch
            {
                // 取不到命令行就当没有：宁可正常启动，也别误进诊断模式
            }

            return false;
        }

        /// <summary>处理其它进程（后一次双击）转交过来的命令。</summary>
        private void HandleRelayCommand(string command)
        {
            try
            {
                StartupLog.Write("relay command: " + command);

                if (command.StartsWith("QUICK:", StringComparison.OrdinalIgnoreCase))
                {
                    var files = System.Text.Json.JsonSerializer.Deserialize<string[]>(command.Substring(6)) ?? Array.Empty<string>();
                    if (_owner is MainWindow mainOwner) QuickPlayerCoordinator.PauseMain = mainOwner.PrepareForQuickPlayback;
                    _ = QuickPlayerCoordinator.Show().EnqueueAsync(files);
                    return;
                }
                if (command.StartsWith("PLAY:", StringComparison.OrdinalIgnoreCase))
                {
                    string path = command.Substring("PLAY:".Length).Trim();
                    if (string.IsNullOrWhiteSpace(path) || !System.IO.File.Exists(path)) return;

                    if (_owner is MainWindow mainOwner) QuickPlayerCoordinator.PauseMain = mainOwner.PrepareForQuickPlayback;
                    _ = QuickPlayerCoordinator.Show().EnqueueAsync(new[] { path });
                }
                else if (command.StartsWith("ACTIVATE:", StringComparison.OrdinalIgnoreCase))
                {
                    BringCurrentWindowToFront();
                }
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("HandleRelayCommand", ex);
            }
        }

        /// <summary>把当前窗口提到最前（最小化时先还原）。</summary>
        private void BringCurrentWindowToFront()
        {
            try
            {
                if (_owner != null) { _owner.RestoreMainWindow(); return; }
                _quickWindow?.Activate();
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("BringCurrentWindowToFront", ex);
            }
        }

        private static string? GetCommandLineOption(string prefix)
        {
            foreach (string arg in Environment.GetCommandLineArgs())
            {
                if (arg.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                {
                    string val = arg[prefix.Length..].Trim();
                    if (!string.IsNullOrEmpty(val)) return val;
                }
            }
            return null;
        }
    }
}
