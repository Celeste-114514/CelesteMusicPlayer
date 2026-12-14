using System;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;

namespace CelesteMusicPlayer
{
    public sealed partial class MainWindow
    {
        public new void Activate() => RestoreMainWindow();

        private MainWindowCoordinator? _windowCoordinator;
        private MainWindowCoordinator WindowCoordinator => _windowCoordinator ??= new(new LegacyMainWindowSurface(this));

        internal static bool HeadlessBridgeMode { get; set; }

        internal bool IsPipeBridgeHeadless => HeadlessBridgeMode || _pipeBridge != null;

        internal void OpenWebShell()
        {
            if (IsPipeBridgeHeadless) return;
            WindowCoordinator.Show();
        }

        /// <summary>W13：启动路径专用。MainWindow 不再是窗口，显式开一次网页会话即可。</summary>
        private CelestePipeBridgeServer? _pipeBridge;

        internal void StartWebShellSession() { OpenWebShell(); base.Activate(); RunPostLoadStartup(headless: false); }

        internal void StartPipeBridgeSession(string? pipeName, Action? onShutdownRequested = null)
        {
            _pipeBridge?.Dispose();
            _pipeBridge = new CelestePipeBridgeServer(new LegacyWebPlayerServices(this), pipeName, onShutdownRequested)
            {
                DesktopCommand = HandleDesktopCommand
            };
            _pipeBridge.Start();
            RunPostLoadStartup(headless: true);
            try { ApplyTaskbarPlayerPreference(); }
            catch (Exception ex) { StartupLog.WriteException("Desktop.TaskbarStartup", ex); }
            OpenMiniPlayerIfStartupEnabled();
        }

        internal void RestoreMainWindow()
        {
            if (IsPipeBridgeHeadless)
            {
                // Flutter 桌面模式：没有原生主窗口，通知前端显示并置顶自己的窗口。
                _pipeBridge?.PushEvent("window.show");
                return;
            }
            if (!DispatcherQueue.HasThreadAccess) { DispatcherQueue.TryEnqueue(RestoreMainWindow); return; }
            try { WindowCoordinator.Show(); }
            catch (Exception ex) { StartupLog.WriteException("MainWindow.RestoreMainWindow", ex); }
        }

        internal void ShowWebPage(string page)
        {
            if (IsPipeBridgeHeadless)
            {
                // Flutter 桌面模式：把页面跳转翻译成前端导航事件，并置顶主窗口。
                _pipeBridge?.PushEvent("ui.navigate", page);
                _pipeBridge?.PushEvent("window.show");
                return;
            }
            DispatcherQueue.TryEnqueue(() =>
            {
                try { WindowCoordinator.Show(page); }
                catch (Exception ex) { StartupLog.WriteException("MainWindow.ShowWebPage", ex); }
            });
        }

        private void CloseWebShellWithOwner(dynamic sender, dynamic e)
        {
            Closed -= CloseWebShellWithOwner;
            WindowCoordinator.Close();
        }

        private sealed class LegacyMainWindowSurface(MainWindow owner) : IMainWindowSurface
        {
            public bool Exists => owner._webShellWindow != null;
            public bool IsMinimized => owner._webShellWindow?.AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized };
            public void Create()
            {
                if (!owner.DispatcherQueue.HasThreadAccess) throw new InvalidOperationException("窗口创建必须经 UI 队列执行。");
                var shell = new WebShellWindow(new LegacyWebPlayerServices(owner));
                owner._webShellWindow = shell;
                shell.Closed += (_, _) =>
                {
                    if (ReferenceEquals(owner._webShellWindow, shell)) owner._webShellWindow = null;
                    if (!owner.WindowCoordinator.IsClosing) owner.ExitApplication();
                };
                owner.Closed -= owner.CloseWebShellWithOwner;
                owner.Closed += owner.CloseWebShellWithOwner;
            }
            public void Restore() { if (!NativeMainWebWindow.BackgroundVerification) (owner._webShellWindow?.AppWindow.Presenter as OverlappedPresenter)?.Restore(); }
            public void Show() { if (!NativeMainWebWindow.BackgroundVerification) owner._webShellWindow?.AppWindow.Show(); }
            public void Activate() => owner._webShellWindow?.Activate();
            public void HideLegacyOwner() => owner.AppWindow.Hide();
            public void Navigate(string page) => owner._webShellWindow?.NavigateTo(page);
            public void Close() => owner._webShellWindow?.CloseForExit();
        }
    }
}
