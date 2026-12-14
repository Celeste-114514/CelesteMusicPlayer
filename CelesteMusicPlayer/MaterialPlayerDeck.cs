using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace CelesteMusicPlayer;

internal sealed class MaterialPlayerDeck : System.Windows.Forms.Form
{
    private const int QuickLogicalWidth = 370;
    private const int QuickLogicalHeight = 530;
    private const int MiniLogicalWidth = 430;
    private const int MiniLogicalHeight = 74;

    private static readonly string[] OrderCycle = ["list", "single", "sequential", "shuffle"];

    private readonly MainWindow _owner;
    private readonly bool _quick;
    private readonly System.Windows.Forms.Timer _pollTimer;
    private readonly ContextMenuStrip _moreMenu;

    private QuickPlaybackSession? _session;
    private PlaybackSnapshot? _miniSnapshot;

    private readonly Dictionary<string, Bitmap?> _thumbs = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> _pendingThumbs = new(StringComparer.OrdinalIgnoreCase);
    private Bitmap? _coverBitmap;
    private string? _coverAudioPath;
    private int _coverLoadVersion;

    private string? _loadError;
    private string? _hoverHit;
    private int _hoverQueueIndex = -1;
    private bool _draggingWindow;
    private Point _dragStartScreen;
    private Point _dragStartForm;
    private bool _draggingProgress;
    private double _dragPreviewSeconds;
    private bool _volumePopupVisible;
    private bool _draggingVolume;

    private int _queueScrollOffset;
    private int _queueMaxScroll;
    private double _volumeBeforeMute = 80;

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    private bool _dwmRounded;

    internal void ApplyTheme()
    {
        if (IsDisposed) return;
        if (InvokeRequired) { BeginInvoke((Action)ApplyTheme); return; }
        Opacity = Math.Clamp(DesktopMaterial.Current.AuxOpacity, 0.65, 1.0);
        if (!_moreMenu.IsDisposed)
        {
            _moreMenu.Font = DesktopPopupDrawing.CreateFont(13f);
            foreach (ToolStripItem command in _moreMenu.Items)
                command.Font = _moreMenu.Font;
        }
        UpdateWindowRegion();
        Invalidate();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Opacity = Math.Clamp(DesktopMaterial.Current.AuxOpacity, 0.65, 1.0);
        UpdateWindowRegion();
    }

    private readonly Dictionary<string, RectangleF> _hitRects = new(StringComparer.Ordinal);
    private RectangleF _progressBarRect;
    private RectangleF _queueListRect;
    private RectangleF _volumePopupRect;
    private RectangleF _volumeTrackRect;
    private float _queueRowHeight = 42f;

    internal MaterialPlayerDeck(MainWindow owner, bool quick)
    {
        _owner = owner ?? throw new ArgumentNullException(nameof(owner));
        _quick = quick;

        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ShowInTaskbar = quick;
        AutoScaleMode = AutoScaleMode.None;
        DoubleBuffered = true;
        KeyPreview = true;
        AllowDrop = quick;

        SetStyle(
            ControlStyles.AllPaintingInWmPaint |
            ControlStyles.OptimizedDoubleBuffer |
            ControlStyles.UserPaint |
            ControlStyles.ResizeRedraw,
            true);

        if (_quick)
        {
            Text = "零散播放";
            HiFiOutputBackend.UiDispatcherQueue = _owner.DispatcherQueue;
            _session = new QuickPlaybackSession(action => _owner.DispatcherQueue.TryEnqueue(() => action()));
            _session.BeforePlay = _owner.PrepareForQuickPlayback;
            QuickPlayerCoordinator.DesktopSession = _session;
        }
        else
        {
            Text = "Celeste Mini Player";
            try
            {
                TopMost = AppSettingsStore.Load().MiniPlayerAlwaysOnTop;
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("MaterialPlayerDeck.LoadTopMost", ex);
            }
        }

        _moreMenu = BuildMoreMenu();

        ApplyLogicalSize();

        _pollTimer = new System.Windows.Forms.Timer
        {
            Interval = 120
        };
        _pollTimer.Tick += OnPollTimerTick;
        _pollTimer.Start();

        SyncStateAndCover();
    }

    internal async Task AddFilesAsync(string[] paths, bool play)
    {
        if (!_quick || _session is null || paths is null || paths.Length == 0)
        {
            return;
        }

        try
        {
            string[] valid = paths
                .Where(p => !string.IsNullOrWhiteSpace(p) && File.Exists(p))
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .ToArray();

            if (valid.Length == 0)
            {
                return;
            }

            _loadError = null;
            await _session.AddAsync(valid, replace: false, play: play);
            if (!IsDisposed)
            {
                SyncStateAndCover();
                Invalidate();
            }
        }
        catch (Exception ex)
        {
            _loadError = ex.Message;
            StartupLog.WriteException("MaterialPlayerDeck.AddFilesAsync", ex);
        }
    }

    private float ScaleFactor => DeviceDpi <= 0 ? 1f : DeviceDpi / 96f;

    private float S(float logical) => logical * ScaleFactor;

    private void ApplyLogicalSize()
    {
        int w = (int)Math.Round(S(_quick ? QuickLogicalWidth : MiniLogicalWidth));
        int h = (int)Math.Round(S(_quick ? QuickLogicalHeight : MiniLogicalHeight));
        ClientSize = new Size(w, h);
        UpdateWindowRegion();
    }

    private void UpdateWindowRegion()
    {
        if (ClientSize.Width <= 0 || ClientSize.Height <= 0)
        {
            return;
        }

        // 优先启用 Windows 11 DWM 原生抗锯齿圆角与柔和投影，彻底消除 GDI Region 锯齿边。
        if (IsHandleCreated)
        {
            int cornerPref = 2; // DWMWCP_ROUND
            if (DwmSetWindowAttribute(Handle, 33, ref cornerPref, sizeof(int)) == 0)
            {
                _dwmRounded = true;
                var m = DesktopMaterial.Current;
                int borderColor = m.SurfaceMaterial == "liquidGlass"
                    ? (m.Primary.B << 16) | (m.Primary.G << 8) | m.Primary.R
                    : (m.High.B << 16) | (m.High.G << 8) | m.High.R;
                DwmSetWindowAttribute(Handle, 34, ref borderColor, sizeof(int));
                if (Region != null)
                {
                    Region oldRegion = Region;
                    Region = null;
                    oldRegion.Dispose();
                }
                return;
            }
        }

        _dwmRounded = false;
        float baseCorner = Math.Clamp(DesktopMaterial.Current.CornerRadius, 4f, 24f);
        float radius = S(_quick ? Math.Min(24f, baseCorner + 4f) : Math.Min(20f, baseCorner + 2f));
        using GraphicsPath path = DesktopMaterial.Shape(
            new RectangleF(0, 0, ClientSize.Width, ClientSize.Height),
            radius);
        Region? old = Region;
        Region = new Region(path);
        old?.Dispose();
    }

    protected override void OnDpiChanged(DpiChangedEventArgs e)
    {
        base.OnDpiChanged(e);
        ApplyLogicalSize();
        Invalidate();
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        UpdateWindowRegion();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        try
        {
            _pollTimer.Stop();
            _pollTimer.Tick -= OnPollTimerTick;
            _pollTimer.Dispose();
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.DisposeTimer", ex);
        }

        try
        {
            _moreMenu.Dispose();
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.DisposeMenu", ex);
        }

        try
        {
            foreach (var thumb in _thumbs.Values) thumb?.Dispose();
            _thumbs.Clear();
            _coverBitmap?.Dispose();
            _coverBitmap = null;
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.DisposeCover", ex);
        }

        if (_session is not null)
        {
            try
            {
                if (ReferenceEquals(QuickPlayerCoordinator.DesktopSession, _session))
                {
                    QuickPlayerCoordinator.DesktopSession = null;
                }

                _session.Dispose();
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("MaterialPlayerDeck.DisposeSession", ex);
            }
            finally
            {
                _session = null;
            }
        }

        base.OnFormClosed(e);
    }

    private void OnPollTimerTick(object? sender, EventArgs e)
    {
        if (IsDisposed)
        {
            return;
        }

        SyncStateAndCover();
        Invalidate();
    }

    private void SyncStateAndCover()
    {
        try
        {
            string? targetPath = null;
            if (_quick)
            {
                targetPath = _session?.Current?.FilePath;
            }
            else
            {
                _miniSnapshot = _owner.PlaybackStateSource.Capture();
                targetPath = _owner.GetCurrentPlayingItem()?.FilePath;
            }

            if (!string.Equals(_coverAudioPath, targetPath, StringComparison.OrdinalIgnoreCase))
            {
                _coverAudioPath = targetPath;
                _coverLoadVersion++;
                int version = _coverLoadVersion;
                _ = LoadCoverAsync(targetPath, version);
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.SyncStateAndCover", ex);
        }
    }

    private async Task LoadCoverAsync(string? audioPath, int version)
    {
        if (string.IsNullOrWhiteSpace(audioPath))
        {
            ApplyCoverBitmap(null, version);
            return;
        }

        try
        {
            string? coverFile = await CoverArtService.GetDesktopCoverFileAsync(audioPath);
            if (IsDisposed || version != _coverLoadVersion)
            {
                return;
            }

            Bitmap? loaded = null;
            if (!string.IsNullOrWhiteSpace(coverFile) && File.Exists(coverFile))
            {
                loaded = await Task.Run(() =>
                {
                    byte[] bytes = File.ReadAllBytes(coverFile);
                    using MemoryStream ms = new(bytes);
                    using Image img = Image.FromStream(ms);
                    return new Bitmap(img);
                });
            }

            if (IsDisposed || version != _coverLoadVersion)
            {
                loaded?.Dispose();
                return;
            }

            ApplyCoverBitmap(loaded, version);
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.LoadCoverAsync", ex);
            ApplyCoverBitmap(null, version);
        }
    }

    private void ApplyCoverBitmap(Bitmap? bitmap, int version)
    {
        void Apply()
        {
            if (IsDisposed || version != _coverLoadVersion)
            {
                bitmap?.Dispose();
                return;
            }

            Bitmap? old = _coverBitmap;
            _coverBitmap = bitmap;
            old?.Dispose();
            Invalidate();
        }

        if (InvokeRequired)
        {
            try
            {
                BeginInvoke((Action)Apply);
            }
            catch
            {
                bitmap?.Dispose();
            }
        }
        else
        {
            Apply();
        }
    }

    private ContextMenuStrip BuildMoreMenu()
    {
        ContextMenuStrip menu = new()
        {
            ShowImageMargin = false,
            Renderer = new CelesteMenuRenderer(),
            Padding = new Padding(4, 5, 4, 5)
        };

        ToolStripMenuItem itemProperties = new("属性...");
        itemProperties.Click += (_, _) => ShowPropertiesDialog();

        ToolStripMenuItem itemReveal = new("打开所在位置");
        itemReveal.Click += (_, _) => OpenCurrentFileLocation();

        ToolStripMenuItem itemStop = new("停止");
        itemStop.Click += (_, _) =>
        {
            try
            {
                _session?.Stop();
                Invalidate();
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("MaterialPlayerDeck.Stop", ex);
            }
        };

        ToolStripMenuItem itemAdd = new("添加文件...");
        itemAdd.Click += async (_, _) => await OpenFileDialogAndAddAsync(play: false);

        ToolStripMenuItem itemAddFolder = new("添加文件夹...");
        itemAddFolder.Click += async (_, _) => await OpenFolderDialogAndAddAsync();

        ToolStripMenuItem itemClear = new("清空队列");
        itemClear.Click += (_, _) =>
        {
            _session?.ClearQueue();
            SyncStateAndCover();
            Invalidate();
        };

        ToolStripMenuItem itemPin = new("窗口置顶") { CheckOnClick = false };
        itemPin.Click += (_, _) =>
        {
            TopMost = !TopMost;
            Invalidate();
        };

        ToolStripMenuItem itemShowMain = new("打开主窗口");
        itemShowMain.Click += (_, _) =>
        {
            try
            {
                _owner.RestoreMainWindow();
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("MaterialPlayerDeck.RestoreMain", ex);
            }
        };

        menu.Opening += (_, _) =>
        {
            var theme = DesktopMaterial.Current;
            menu.BackColor = theme.Surface;
            menu.Font = DesktopPopupDrawing.CreateFont(13f);
            foreach (ToolStripItem command in menu.Items)
            {
                command.ForeColor = theme.Ink;
                command.BackColor = theme.Surface;
                command.Font = menu.Font;
                command.Padding = new Padding(10, 6, 10, 6);
            }
            PlaylistItem? current = _session?.Current;
            bool hasCurrent = current is not null && !string.IsNullOrWhiteSpace(current.FilePath);
            itemProperties.Enabled = hasCurrent;
            itemReveal.Enabled = hasCurrent && File.Exists(current!.FilePath);
            itemStop.Enabled = _session is not null && (_session.Engine.IsPlaying || current is not null);
            itemClear.Enabled = _session is not null && _session.Queue.Count > 0;
            itemPin.Checked = TopMost;
        };

        menu.Items.Add(itemProperties);
        menu.Items.Add(itemReveal);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(itemStop);
        menu.Items.Add(itemAdd);
        menu.Items.Add(itemAddFolder);
        menu.Items.Add(itemClear);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(itemPin);
        menu.Items.Add(itemShowMain);

        return menu;
    }

    private async Task OpenFolderDialogAndAddAsync()
    {
        if (!_quick) return;
        try
        {
            using FolderBrowserDialog dialog = new()
            {
                Description = "选择包含音频文件的文件夹",
                UseDescriptionForTitle = true
            };
            if (dialog.ShowDialog(this) == DialogResult.OK && Directory.Exists(dialog.SelectedPath))
            {
                var exts = new HashSet<string>(QuickStartupIntent.Extensions, StringComparer.OrdinalIgnoreCase);
                string[] files = Directory.EnumerateFiles(dialog.SelectedPath, "*.*", SearchOption.AllDirectories)
                    .Where(p => exts.Contains(Path.GetExtension(p)))
                    .OrderBy(p => p, StringComparer.OrdinalIgnoreCase)
                    .ToArray();
                if (files.Length > 0)
                    await AddFilesAsync(files, play: _session?.Current == null);
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.OpenFolderDialog", ex);
        }
    }

    private void ShowQueueContextMenu(int index, Point pt)
    {
        if (_session is null || index < 0 || index >= _session.Queue.Count) return;
        var item = _session.Queue[index];
        var theme = DesktopMaterial.Current;
        ContextMenuStrip menu = new()
        {
            ShowImageMargin = false,
            BackColor = theme.Surface,
            Renderer = new CelesteMenuRenderer(),
            Padding = new Padding(4, 5, 4, 5),
            Font = DesktopPopupDrawing.CreateFont(13f)
        };

        ToolStripMenuItem playItem = new("立即播放");
        playItem.Click += (_, _) => _ = PlayQueueIndexAsync(index);

        ToolStripMenuItem revealItem = new("打开所在位置") { Enabled = !string.IsNullOrWhiteSpace(item.FilePath) && File.Exists(item.FilePath) };
        revealItem.Click += (_, _) =>
        {
            try
            {
                if (File.Exists(item.FilePath))
                    Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{item.FilePath}\"") { UseShellExecute = true });
            }
            catch (Exception ex) { StartupLog.WriteException("MaterialPlayerDeck.QueueReveal", ex); }
        };

        ToolStripMenuItem propItem = new("属性...");
        propItem.Click += (_, _) =>
        {
            try
            {
                using TrackPropertiesDialog dlg = new(item, item.Duration);
                dlg.ShowDialog(this);
            }
            catch (Exception ex) { StartupLog.WriteException("MaterialPlayerDeck.QueueProps", ex); }
        };

        ToolStripMenuItem removeItem = new("从队列移除");
        removeItem.Click += (_, _) =>
        {
            _session.RemoveAt(index);
            SyncStateAndCover();
            Invalidate();
        };

        ToolStripMenuItem clearItem = new("清空队列");
        clearItem.Click += (_, _) =>
        {
            _session.ClearQueue();
            SyncStateAndCover();
            Invalidate();
        };

        menu.Items.AddRange(new ToolStripItem[]
        {
            playItem, revealItem, propItem, new ToolStripSeparator(), removeItem, clearItem
        });
        foreach (ToolStripItem cmd in menu.Items)
        {
            cmd.ForeColor = theme.Ink;
            cmd.BackColor = theme.Surface;
            cmd.Padding = new Padding(8, 6, 8, 6);
        }
        menu.Closed += (_, _) => menu.Dispose();
        menu.Show(this, pt);
    }

    private void ShowMiniContextMenu(Point pt)
    {
        var theme = DesktopMaterial.Current;
        ContextMenuStrip menu = new()
        {
            ShowImageMargin = false,
            BackColor = theme.Surface,
            Renderer = new CelesteMenuRenderer(),
            Padding = new Padding(4, 5, 4, 5),
            Font = DesktopPopupDrawing.CreateFont(13f)
        };
        bool fav = _miniSnapshot?.favorite == true;
        ToolStripMenuItem favItem = new(fav ? "取消收藏" : "收藏当前歌曲");
        favItem.Click += (_, _) => _owner.ExecutePlaybackCommand("favorite");

        ToolStripMenuItem lyricsItem = new("切换桌面歌词");
        lyricsItem.Click += (_, _) => _owner.ToggleDesktopLyricsPublic();

        ToolStripMenuItem quickItem = new("打开零散播放器");
        quickItem.Click += (_, _) => _owner.ShowScatteredWindow();

        ToolStripMenuItem pinItem = new("窗口置顶") { Checked = TopMost };
        pinItem.Click += (_, _) =>
        {
            bool next = !TopMost;
            TopMost = next;
            AppSettingsStore.Update(s => s.MiniPlayerAlwaysOnTop = next);
            Invalidate();
        };

        ToolStripMenuItem showMain = new("打开主窗口");
        showMain.Click += (_, _) => _owner.RestoreMainWindow();

        ToolStripMenuItem closeItem = new("关闭迷你播放器");
        closeItem.Click += (_, _) => Close();

        menu.Items.AddRange(new ToolStripItem[]
        {
            favItem, lyricsItem, quickItem, new ToolStripSeparator(), pinItem, showMain, closeItem
        });
        foreach (ToolStripItem cmd in menu.Items)
        {
            cmd.ForeColor = theme.Ink;
            cmd.BackColor = theme.Surface;
            cmd.Padding = new Padding(8, 6, 8, 6);
        }
        menu.Closed += (_, _) => menu.Dispose();
        menu.Show(this, pt);
    }

    private async Task OpenFileDialogAndAddAsync(bool play)
    {
        if (!_quick)
        {
            return;
        }

        try
        {
            using OpenFileDialog dialog = new()
            {
                Title = "选择音频文件",
                Multiselect = true,
                Filter = "音频和播放列表|" + string.Join(";", QuickStartupIntent.Extensions.Select(x => "*" + x)) + "|所有文件|*.*"
            };

            if (dialog.ShowDialog(this) == DialogResult.OK && dialog.FileNames.Length > 0)
            {
                await AddFilesAsync(dialog.FileNames, play);
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.OpenFileDialog", ex);
        }
    }

    private void OpenCurrentFileLocation()
    {
        try
        {
            string? path = _session?.Current?.FilePath;
            if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
            {
                return;
            }

            Process.Start(new ProcessStartInfo
            {
                FileName = "explorer.exe",
                Arguments = $"/select,\"{path}\"",
                UseShellExecute = true
            });
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.OpenLocation", ex);
        }
    }

    private void ShowPropertiesDialog()
    {
        try
        {
            PlaylistItem? item = _session?.Current;
            if (item is null)
            {
                return;
            }

            var duration = _session?.Engine.Duration ?? TimeSpan.Zero;
            using TrackPropertiesDialog dialog = new(item, duration > TimeSpan.Zero ? duration : item.Duration);
            dialog.ShowDialog(this);
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.ShowProperties", ex);
        }
    }

    protected override void OnDragEnter(DragEventArgs drgevent)
    {
        base.OnDragEnter(drgevent);
        if (_quick && drgevent.Data?.GetDataPresent(DataFormats.FileDrop) == true)
        {
            drgevent.Effect = DragDropEffects.Copy;
        }
        else
        {
            drgevent.Effect = DragDropEffects.None;
        }
    }

    protected override async void OnDragDrop(DragEventArgs drgevent)
    {
        base.OnDragDrop(drgevent);
        if (!_quick)
        {
            return;
        }

        try
        {
            if (drgevent.Data?.GetData(DataFormats.FileDrop) is string[] files && files.Length > 0)
            {
                await AddFilesAsync(files, play: true);
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.OnDragDrop", ex);
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

        _hitRects.Clear();
        DesktopMaterial m = DesktopMaterial.Current;
        m.PaintLayeredBackground(g, new RectangleF(0, 0, ClientSize.Width, ClientSize.Height));

        if (_quick)
        {
            PaintQuickDeck(g, m);
        }
        else
        {
            PaintMiniDeck(g, m);
        }

        float baseCorner = Math.Clamp(m.CornerRadius, 4f, 24f);
        float chromeRadius = _dwmRounded
            ? S(8f)
            : S(_quick ? Math.Min(24f, baseCorner + 4f) : Math.Min(20f, baseCorner + 2f));
        m.PaintSurfaceChrome(
            g,
            new RectangleF(0.5f, 0.5f, ClientSize.Width - 1f, ClientSize.Height - 1f),
            chromeRadius);
    }

    private void PaintQuickDeck(Graphics g, DesktopMaterial m)
    {
        float pad = S(16f);
        float w = ClientSize.Width;
        float h = ClientSize.Height;

        // 1. Title bar
        float titleH = S(36f);
        float btnSize = S(28f);
        float btnGap = S(6f);
        float topY = S(10f);

        RectangleF closeRect = new(w - pad - btnSize, topY, btnSize, btnSize);
        RectangleF moreRect = new(closeRect.Left - btnGap - btnSize, topY, btnSize, btnSize);
        RectangleF openRect = new(moreRect.Left - btnGap - btnSize, topY, btnSize, btnSize);

        _hitRects["close"] = closeRect;
        _hitRects["more"] = moreRect;
        _hitRects["open"] = openRect;

        RectangleF titleRect = new(pad, topY, openRect.Left - pad - S(8f), btnSize);
        DesktopPopupDrawing.Text(g, "零散播放", S(13.5f), m.Ink, titleRect, bold: true, StringAlignment.Near);

        DrawHeaderIconButton(g, m, openRect, "open", _hoverHit == "open");
        DrawHeaderIconButton(g, m, moreRect, "more", _hoverHit == "more");
        DrawHeaderIconButton(g, m, closeRect, "close", _hoverHit == "close");

        // 2. Large cover banner with overlaid title & artist
        float bannerTop = topY + titleH + S(4f);
        float bannerH = S(171f);
        RectangleF bannerRect = new(pad, bannerTop, w - pad * 2f, bannerH);

        using (GraphicsPath bannerPath = DesktopMaterial.Shape(bannerRect, S(16f)))
        {
            using Region oldClip = g.Clip;
            g.SetClip(bannerPath);

            m.Cover(g, _coverBitmap, bannerRect);

            RectangleF scrimRect = new(bannerRect.Left, bannerRect.Bottom - S(72f), bannerRect.Width, S(72f));
            using LinearGradientBrush scrim = new(
                scrimRect,
                Color.FromArgb(0, 0, 0, 0),
                Color.FromArgb(200, 0, 0, 0),
                LinearGradientMode.Vertical);
            g.FillRectangle(scrim, scrimRect);

            PlaylistItem? current = _session?.Current;
            string songTitle = string.IsNullOrWhiteSpace(current?.Title)
                ? (current is not null ? Path.GetFileNameWithoutExtension(current.FilePath) : "拖入音频文件开始播放")
                : current.Title;
            string songArtist = string.IsNullOrWhiteSpace(current?.Artist)
                ? (current is not null ? "未知艺术家" : "支持多选与拖放")
                : current.Artist;

            if (current != null)
            {
                string codec = Path.GetExtension(current.FilePath).TrimStart('.').ToUpperInvariant();
                if (codec.Length > 0)
                {
                    var label = new RectangleF(bannerRect.X + S(12), bannerRect.Y + S(10), S(58), S(21));
                    DesktopMaterial.Pill(g, Color.FromArgb(150, 19, 27, 46), label, S(7));
                    DesktopPopupDrawing.Text(g, codec, S(11), Color.White, label, true, StringAlignment.Center);
                }
            }
            RectangleF songTitleRect = new(bannerRect.Left + S(12f), bannerRect.Bottom - S(48f), bannerRect.Width - S(24f), S(24f));
            RectangleF songArtistRect = new(bannerRect.Left + S(12f), bannerRect.Bottom - S(24f), bannerRect.Width - S(24f), S(18f));
            DesktopPopupDrawing.Text(g, songTitle, S(19f), Color.White, songTitleRect, bold: true, StringAlignment.Near);
            DesktopPopupDrawing.Text(g, songArtist, S(12f), Color.FromArgb(215, 255, 255, 255), songArtistRect, bold: false, StringAlignment.Near);

            g.Clip = oldClip;
        }

        // 3. Progress bar & time labels
        float progTop = bannerRect.Bottom + S(12f);
        double duration = _session?.Engine.Duration.TotalSeconds ?? 0;
        double position = _draggingProgress
            ? _dragPreviewSeconds
            : (_session?.Engine.Position.TotalSeconds ?? 0);

        float timeW = S(42f);
        RectangleF leftTimeRect = new(pad, progTop, timeW, S(18f));
        RectangleF rightTimeRect = new(w - pad - timeW, progTop, timeW, S(18f));
        _progressBarRect = new RectangleF(leftTimeRect.Right + S(6f), progTop + S(2f), rightTimeRect.Left - leftTimeRect.Right - S(12f), S(14f));
        _hitRects["progress"] = _progressBarRect;

        DesktopPopupDrawing.Text(g, FormatTime(position), S(11f), m.Muted, leftTimeRect, bold: false, StringAlignment.Near);
        DesktopPopupDrawing.Text(g, FormatTime(duration), S(11f), m.Muted, rightTimeRect, bold: false, StringAlignment.Far);
        m.Progress(g, _progressBarRect, position, duration);

        // 4. Transport row: Order / Prev / Wide Pill Play / Next / Volume
        float transTop = progTop + S(26f);
        float transH = S(42f);
        float playW = S(78f);
        float sideBtn = S(34f);
        float center = w / 2f;

        RectangleF playRect = new(center - playW / 2f, transTop, playW, transH);
        RectangleF prevRect = new(playRect.Left - S(12f) - sideBtn, transTop + (transH - sideBtn) / 2f, sideBtn, sideBtn);
        RectangleF nextRect = new(playRect.Right + S(12f), transTop + (transH - sideBtn) / 2f, sideBtn, sideBtn);
        RectangleF orderRect = new(pad, transTop + (transH - sideBtn) / 2f, sideBtn, sideBtn);
        RectangleF volumeRect = new(w - pad - sideBtn, transTop + (transH - sideBtn) / 2f, sideBtn, sideBtn);

        _hitRects["order"] = orderRect;
        _hitRects["previous"] = prevRect;
        _hitRects["togglePlay"] = playRect;
        _hitRects["next"] = nextRect;
        _hitRects["volume"] = volumeRect;

        bool isPlaying = _session?.Engine.IsPlaying == true;
        bool isBusy = _session?.Busy == true;

        DrawOrderButton(g, m, orderRect, _session?.Order ?? "list", _hoverHit == "order");
        m.Transport(g, "previous", prevRect, isPlaying, _hoverHit == "previous", isBusy);
        m.Transport(g, "togglePlay", playRect, isPlaying, _hoverHit == "togglePlay", isBusy);
        m.Transport(g, "next", nextRect, isPlaying, _hoverHit == "next", isBusy);
        DrawVolumeButton(g, m, volumeRect, _session?.Volume ?? 100, _hoverHit == "volume" || _volumePopupVisible);

        // 5. Queue header + Error banner + Queue surface list
        float queueHeaderTop = transTop + transH + S(14f);
        int count = _session?.Queue.Count ?? 0;
        RectangleF queueTitleRect = new(pad, queueHeaderTop, S(180f), S(24f));
        DesktopPopupDrawing.Text(g, $"临时队列 · {count}", S(13f), m.Ink, queueTitleRect, bold: true, StringAlignment.Near);

        RectangleF addBtnRect = new(w - pad - S(26f), queueHeaderTop - S(1f), S(26f), S(26f));
        _hitRects["add"] = addBtnRect;
        DrawHeaderIconButton(g, m, addBtnRect, "add", _hoverHit == "add");

        float listTop = queueHeaderTop + S(28f);
        string? error = _loadError ?? _session?.Error;
        if (!string.IsNullOrWhiteSpace(error))
        {
            RectangleF errRect = new(pad, listTop, w - pad * 2f, S(24f));
            DesktopMaterial.Pill(g, Color.FromArgb(40, 220, 60, 60), errRect, S(8f));
            DesktopPopupDrawing.Text(g, error, S(9.5f), Color.FromArgb(235, 220, 70, 70),
                new RectangleF(errRect.Left + S(8f), errRect.Top, errRect.Width - S(16f), errRect.Height),
                bold: false, StringAlignment.Near);
            listTop = errRect.Bottom + S(6f);
        }

        _queueListRect = new RectangleF(pad, listTop, w - pad * 2f, Math.Max(S(60f), h - listTop - pad));
        DesktopMaterial.Pill(g, m.Surface, _queueListRect, S(14f));

        PaintQueueList(g, m);

        if (_volumePopupVisible)
        {
            PaintVolumePopup(g, m, volumeRect);
        }
    }

    private async Task LoadThumbAsync(string path)
    {
        if (_pendingThumbs.Count >= 4 || !_pendingThumbs.Add(path)) return;
        Bitmap? thumb = null;
        try
        {
            var cached = await CoverArtService.GetDesktopCoverFileAsync(path);
            if (cached != null && !IsDisposed)
            {
                using var source = Image.FromFile(cached);
                thumb = new Bitmap(source, 80, 80);
            }
        }
        catch (Exception ex) { StartupLog.WriteException("Quick.Thumb", ex); }
        finally { _pendingThumbs.Remove(path); }
        if (IsDisposed) { thumb?.Dispose(); return; }
        if (_thumbs.Count >= 48)
        {
            string oldest = _thumbs.Keys.First();
            _thumbs[oldest]?.Dispose();
            _thumbs.Remove(oldest);
        }
        _thumbs[path] = thumb;
    }

    private void PaintQueueList(Graphics g, DesktopMaterial m)
    {
        List<PlaylistItem>? queue = _session?.Queue;
        if (queue is null || queue.Count == 0)
        {
            DesktopPopupDrawing.Text(g, "队列为空，点击 + 或拖入音频", S(10f), m.Muted, _queueListRect, bold: false, StringAlignment.Center);
            _queueMaxScroll = 0;
            _queueScrollOffset = 0;
            return;
        }

        _queueRowHeight = S(42f);
        float innerPad = S(6f);
        float contentH = queue.Count * _queueRowHeight + innerPad * 2f;
        _queueMaxScroll = Math.Max(0, (int)Math.Ceiling(contentH - _queueListRect.Height));
        _queueScrollOffset = Math.Clamp(_queueScrollOffset, 0, _queueMaxScroll);

        using GraphicsPath clipPath = DesktopMaterial.Shape(_queueListRect, S(14f));
        using Region oldClip = g.Clip;
        g.SetClip(clipPath);

        int currentIdx = _session?.Index ?? -1;
        for (int i = 0; i < queue.Count; i++)
        {
            float y = _queueListRect.Top + innerPad + i * _queueRowHeight - _queueScrollOffset;
            if (y + _queueRowHeight < _queueListRect.Top || y > _queueListRect.Bottom)
            {
                continue;
            }

            RectangleF rowRect = new(_queueListRect.Left + innerPad, y, _queueListRect.Width - innerPad * 2f, _queueRowHeight - S(3f));
            bool isCurrent = i == currentIdx;
            bool isHover = i == _hoverQueueIndex;

            if (isCurrent)
            {
                DesktopMaterial.Pill(g, m.Tonal, rowRect, S(10f));
            }
            else if (isHover)
            {
                DesktopMaterial.Pill(g, m.High, rowRect, S(10f));
            }

            PlaylistItem item = queue[i];
            string title = string.IsNullOrWhiteSpace(item.Title) ? Path.GetFileNameWithoutExtension(item.FilePath) : item.Title;
            string artist = string.IsNullOrWhiteSpace(item.Artist) ? "未知艺术家" : item.Artist;
            string dur = item.Duration > TimeSpan.Zero ? FormatTime(item.Duration.TotalSeconds) : "--:--";

            Color titleColor = isCurrent ? m.OnTonal : m.Ink;
            Color subColor = isCurrent ? Color.FromArgb(200, m.OnTonal) : m.Muted;

            if (!_thumbs.TryGetValue(item.FilePath, out var art) && !isCurrent)
                _ = LoadThumbAsync(item.FilePath);
            m.Cover(g, isCurrent ? _coverBitmap : art, new(rowRect.Left+S(5), rowRect.Top+S(4), S(31), S(31)));
            RectangleF durRect = new(rowRect.Right - S(46f), rowRect.Top, S(40f), rowRect.Height);
            if (isHover)
            {
                RectangleF rmRect = new(rowRect.Right - S(26f), rowRect.Top + (rowRect.Height - S(22f)) / 2f, S(22f), S(22f));
                _hitRects[$"remove:{i}"] = rmRect;
                bool rmHover = _hoverHit == $"remove:{i}";
                if (rmHover) DesktopMaterial.Pill(g, Color.FromArgb(46, m.Ink), rmRect, S(6f));
                DesktopPopupDrawing.Icon(g, "close", new RectangleF(rmRect.X + S(5f), rmRect.Y + S(5f), rmRect.Width - S(10f), rmRect.Height - S(10f)), rmHover ? m.Ink : subColor);
                durRect = new RectangleF(rmRect.Left - S(42f), rowRect.Top, S(38f), rowRect.Height);
            }
            RectangleF titleRect = new(rowRect.Left + S(42f), rowRect.Top + S(4f), Math.Max(S(40f), durRect.Left - rowRect.Left - S(46f)), S(18f));
            RectangleF subRect = new(rowRect.Left + S(42f), rowRect.Top + S(21f), Math.Max(S(40f), durRect.Left - rowRect.Left - S(46f)), S(15f));

            DesktopPopupDrawing.Text(g, title, S(12.5f), titleColor, titleRect, bold: isCurrent, StringAlignment.Near);
            DesktopPopupDrawing.Text(g, artist, S(11f), subColor, subRect, bold: false, StringAlignment.Near);
            DesktopPopupDrawing.Text(g, dur, S(11f), subColor, durRect, bold: false, StringAlignment.Far);
        }

        g.Clip = oldClip;
    }

    private void PaintVolumePopup(Graphics g, DesktopMaterial m, RectangleF anchor)
    {
        float popW = S(36f);
        float popH = S(116f);
        float x = Math.Clamp(anchor.Left + (anchor.Width - popW) / 2f, S(8f), ClientSize.Width - popW - S(8f));
        float y = anchor.Top - popH - S(6f);

        _volumePopupRect = new RectangleF(x, y, popW, popH);
        DesktopMaterial.Pill(g, m.High, _volumePopupRect, S(12f));

        using GraphicsPath border = DesktopMaterial.Shape(_volumePopupRect, S(12f));
        using Pen pen = new(Color.FromArgb(45, m.Ink), 1f);
        g.DrawPath(pen, border);

        float trackPad = S(14f);
        _volumeTrackRect = new RectangleF(
            _volumePopupRect.Left + (_volumePopupRect.Width - S(6f)) / 2f,
            _volumePopupRect.Top + trackPad,
            S(6f),
            _volumePopupRect.Height - trackPad * 2f);

        DesktopMaterial.Pill(g, m.Surface, _volumeTrackRect, S(3f));

        double vol = Math.Clamp(_session?.Volume ?? 100, 0, 100);
        float fillH = (float)(_volumeTrackRect.Height * (vol / 100.0));
        if (fillH > 0.5f)
        {
            RectangleF fillRect = new(_volumeTrackRect.Left, _volumeTrackRect.Bottom - fillH, _volumeTrackRect.Width, fillH);
            DesktopMaterial.Pill(g, m.Primary, fillRect, S(3f));
        }

        float knobSize = S(12f);
        float knobY = _volumeTrackRect.Bottom - fillH - knobSize / 2f;
        RectangleF knobRect = new(
            _volumeTrackRect.Left + (_volumeTrackRect.Width - knobSize) / 2f,
            Math.Clamp(knobY, _volumeTrackRect.Top - knobSize / 2f, _volumeTrackRect.Bottom - knobSize / 2f),
            knobSize,
            knobSize);
        DesktopMaterial.Pill(g, m.Primary, knobRect, knobSize / 2f);
    }

    private void PaintMiniDeck(Graphics g, DesktopMaterial m)
    {
        float pad = S(10f);
        float w = ClientSize.Width;
        float h = ClientSize.Height;

        // Cover on left
        float coverSize = h - pad * 2f;
        RectangleF coverRect = new(pad, pad, coverSize, coverSize);
        _hitRects["restore"] = coverRect;
        m.Cover(g, _coverBitmap, coverRect);

        // Right controls: pin, close
        float smallBtn = S(24f);
        RectangleF closeRect = new(w - pad - smallBtn, pad, smallBtn, smallBtn);
        RectangleF pinRect = new(closeRect.Left, h - pad - smallBtn, smallBtn, smallBtn);
        _hitRects["close"] = closeRect;
        _hitRects["pin"] = pinRect;

        DrawHeaderIconButton(g, m, pinRect, "pin", _hoverHit == "pin", active: TopMost);
        DrawHeaderIconButton(g, m, closeRect, "close", _hoverHit == "close");

        // Transport buttons: prev, togglePlay, next
        float transSize = S(28f);
        float playSize = S(39f);
        float transY = (h - playSize) / 2;
        RectangleF nextRect = new(closeRect.Left - S(6f) - transSize, transY + (playSize - transSize) / 2f, transSize, transSize);
        RectangleF playRect = new(nextRect.Left - S(4f) - playSize, transY, playSize, playSize);
        RectangleF prevRect = new(playRect.Left - S(4f) - transSize, transY + (playSize - transSize) / 2f, transSize, transSize);

        _hitRects["previous"] = prevRect;
        _hitRects["togglePlay"] = playRect;
        _hitRects["next"] = nextRect;

        PlaybackSnapshot? snap = _miniSnapshot;
        bool playing = snap?.playing == true;
        bool busy = snap?.busy == true;

        m.Transport(g, "previous", prevRect, playing, _hoverHit == "previous", busy);
        m.Transport(g, "togglePlay", playRect, playing, _hoverHit == "togglePlay", busy);
        m.Transport(g, "next", nextRect, playing, _hoverHit == "next", busy);

        // Title, Artist, Progress in center column
        float textLeft = coverRect.Right + S(10f);
        float textRight = prevRect.Left - S(10f);
        float textW = Math.Max(S(60f), textRight - textLeft);

        string title = string.IsNullOrWhiteSpace(snap?.title) ? "未在播放" : snap!.title;
        string artist = string.IsNullOrWhiteSpace(snap?.artist) ? "Celeste Music Player" : snap!.artist;

        RectangleF titleRect = new(textLeft, pad - S(1f), textW, S(20f));
        RectangleF artistRect = new(textLeft, pad + S(19f), textW, S(16f));
        _progressBarRect = new RectangleF(textLeft, h - pad - S(10f), textW, S(10f));
        _hitRects["progress"] = _progressBarRect;

        DesktopPopupDrawing.Text(g, title, S(14f), m.Ink, titleRect, bold: true, StringAlignment.Near);
        DesktopPopupDrawing.Text(g, artist, S(12f), m.Muted, artistRect, bold: false, StringAlignment.Near);

        double duration = snap?.duration ?? 0;
        double position = _draggingProgress ? _dragPreviewSeconds : (snap?.position ?? 0);
        m.Progress(g, _progressBarRect, position, duration);
    }

    private void DrawHeaderIconButton(Graphics g, DesktopMaterial m, RectangleF rect, string action, bool hover, bool active = false)
    {
        if (active)
        {
            DesktopMaterial.Pill(g, m.Tonal, rect, S(8f));
        }
        else if (hover)
        {
            DesktopMaterial.Pill(g, m.High, rect, S(8f));
        }

        Color iconColor = active ? m.OnTonal : (hover ? m.Ink : m.Muted);
        float inset = S(6f);
        RectangleF iconRect = new(rect.Left + inset, rect.Top + inset, rect.Width - inset * 2f, rect.Height - inset * 2f);

        if (action == "more")
        {
            DrawMoreDotsIcon(g, iconRect, iconColor);
        }
        else if (action == "open")
        {
            DrawFolderIcon(g, iconRect, iconColor);
        }
        else
        {
            DesktopPopupDrawing.Icon(g, action, iconRect, iconColor, playing: false);
        }
    }

    private void DrawMoreDotsIcon(Graphics g, RectangleF rect, Color color)
    {
        float dot = Math.Max(2.2f, rect.Width * 0.18f);
        float cy = rect.Top + rect.Height / 2f - dot / 2f;
        float gap = rect.Width * 0.28f;
        float cx = rect.Left + rect.Width / 2f - dot / 2f;

        using SolidBrush brush = new(color);
        g.FillEllipse(brush, cx - gap, cy, dot, dot);
        g.FillEllipse(brush, cx, cy, dot, dot);
        g.FillEllipse(brush, cx + gap, cy, dot, dot);
    }

    private void DrawFolderIcon(Graphics g, RectangleF rect, Color color)
    {
        using Pen pen = new(color, Math.Max(1.3f, S(1.4f)))
        {
            LineJoin = LineJoin.Round,
            StartCap = LineCap.Round,
            EndCap = LineCap.Round
        };

        float x = rect.Left;
        float y = rect.Top + rect.Height * 0.12f;
        float w = rect.Width;
        float h = rect.Height * 0.76f;

        using GraphicsPath path = new();
        path.AddLine(x, y + h * 0.2f, x, y);
        path.AddLine(x, y, x + w * 0.42f, y);
        path.AddLine(x + w * 0.42f, y, x + w * 0.54f, y + h * 0.2f);
        path.AddLine(x + w * 0.54f, y + h * 0.2f, x + w, y + h * 0.2f);
        path.AddLine(x + w, y + h * 0.2f, x + w, y + h);
        path.AddLine(x + w, y + h, x, y + h);
        path.CloseFigure();
        g.DrawPath(pen, path);
    }

    private void DrawOrderButton(Graphics g, DesktopMaterial m, RectangleF rect, string order, bool hover)
    {
        if (hover)
        {
            DesktopMaterial.Pill(g, m.High, rect, S(10f));
        }

        Color color = order == "list" ? m.Muted : m.Primary;
        float inset = S(8f);
        RectangleF r = new(rect.Left + inset, rect.Top + inset, rect.Width - inset * 2f, rect.Height - inset * 2f);

        using Pen pen = new(color, Math.Max(1.4f, S(1.5f)))
        {
            StartCap = LineCap.Round,
            EndCap = LineCap.Round,
            LineJoin = LineJoin.Round
        };

        if (order == "shuffle")
        {
            g.DrawLine(pen, r.Left, r.Bottom - r.Height * 0.2f, r.Right, r.Top + r.Height * 0.2f);
            g.DrawLine(pen, r.Left, r.Top + r.Height * 0.2f, r.Right, r.Bottom - r.Height * 0.2f);
        }
        else if (order == "sequential")
        {
            float cy = r.Top + r.Height / 2f;
            g.DrawLine(pen, r.Left, cy, r.Right, cy);
            g.DrawLine(pen, r.Right - r.Width * 0.28f, cy - r.Height * 0.25f, r.Right, cy);
            g.DrawLine(pen, r.Right - r.Width * 0.28f, cy + r.Height * 0.25f, r.Right, cy);
        }
        else
        {
            // Repeat (list or single)
            float topY = r.Top + r.Height * 0.22f;
            float botY = r.Bottom - r.Height * 0.22f;
            float d = S(3);
            g.DrawLines(pen, new PointF[] { new(r.Left,botY-d),new(r.Left,topY),new(r.Right-d,topY),new(r.Right-2*d,topY-d) });
            g.DrawLine(pen,r.Right-d,topY,r.Right-2*d,topY+d);
            g.DrawLines(pen, new PointF[] { new(r.Right,topY+d),new(r.Right,botY),new(r.Left+d,botY),new(r.Left+2*d,botY+d) });
            g.DrawLine(pen,r.Left+d,botY,r.Left+2*d,botY-d);

            if (order == "single")
            {
                DesktopPopupDrawing.Text(g, "1", S(7.5f), color, r, bold: true, StringAlignment.Center);
            }
        }
    }

    private void DrawVolumeButton(Graphics g, DesktopMaterial m, RectangleF rect, double volume, bool hover)
    {
        if (hover)
        {
            DesktopMaterial.Pill(g, m.High, rect, S(10f));
        }

        Color color = hover ? m.Ink : m.Muted;
        float inset = S(8f);
        RectangleF r = new(rect.Left + inset, rect.Top + inset, rect.Width - inset * 2f, rect.Height - inset * 2f);

        using SolidBrush brush = new(color);
        PointF[] speaker =
        [
            new(r.Left, r.Top + r.Height * 0.34f),
            new(r.Left + r.Width * 0.28f, r.Top + r.Height * 0.34f),
            new(r.Left + r.Width * 0.56f, r.Top + r.Height * 0.12f),
            new(r.Left + r.Width * 0.56f, r.Bottom - r.Height * 0.12f),
            new(r.Left + r.Width * 0.28f, r.Bottom - r.Height * 0.34f),
            new(r.Left, r.Bottom - r.Height * 0.34f)
        ];
        g.FillPolygon(brush, speaker);

        using Pen pen = new(color, Math.Max(1.3f, S(1.4f)))
        {
            StartCap = LineCap.Round,
            EndCap = LineCap.Round
        };

        if (volume <= 0.5)
        {
            float x1 = r.Left + r.Width * 0.68f;
            float x2 = r.Right;
            float y1 = r.Top + r.Height * 0.3f;
            float y2 = r.Bottom - r.Height * 0.3f;
            g.DrawLine(pen, x1, y1, x2, y2);
            g.DrawLine(pen, x2, y1, x1, y2);
        }
        else
        {
            g.DrawArc(pen, r.Left + r.Width * 0.52f, r.Top + r.Height * 0.25f, r.Width * 0.28f, r.Height * 0.5f, -55, 110);
            if (volume > 50)
            {
                g.DrawArc(pen, r.Left + r.Width * 0.56f, r.Top + r.Height * 0.1f, r.Width * 0.42f, r.Height * 0.8f, -55, 110);
            }
        }
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);

        if (_draggingWindow)
        {
            Point screen = PointToScreen(e.Location);
            Location = new Point(
                _dragStartForm.X + (screen.X - _dragStartScreen.X),
                _dragStartForm.Y + (screen.Y - _dragStartScreen.Y));
            return;
        }

        if (_draggingProgress)
        {
            UpdateProgressDrag(e.Location);
            return;
        }

        if (_draggingVolume)
        {
            UpdateVolumeDrag(e.Location);
            return;
        }

        string? hit = HitTest(e.Location);
        int qIdx = HitTestQueueIndex(e.Location);

        if (hit != _hoverHit || qIdx != _hoverQueueIndex)
        {
            _hoverHit = hit;
            _hoverQueueIndex = qIdx;
            Cursor = (hit is not null || qIdx >= 0) ? Cursors.Hand : Cursors.Default;
            Invalidate();
        }
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        base.OnMouseLeave(e);
        if (_hoverHit is not null || _hoverQueueIndex >= 0)
        {
            _hoverHit = null;
            _hoverQueueIndex = -1;
            Cursor = Cursors.Default;
            Invalidate();
        }
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (_quick && e.Control && e.KeyCode == Keys.O) _ = OpenFileDialogAndAddAsync(true);
        else if (_quick && e.Alt && e.KeyCode == Keys.Enter) ShowPropertiesDialog();
        else if (e.KeyCode == Keys.Space) _ = HandleButtonClickAsync("togglePlay");
        else if (e.Control && e.KeyCode == Keys.Left) _ = HandleButtonClickAsync("previous");
        else if (e.Control && e.KeyCode == Keys.Right) _ = HandleButtonClickAsync("next");
        else if (e.KeyCode == Keys.Left || e.KeyCode == Keys.Right)
        {
            double pos = _quick ? (_session?.Engine.Position.TotalSeconds ?? 0) : (_miniSnapshot?.position ?? 0);
            double dur = _quick ? (_session?.Engine.Duration.TotalSeconds ?? 0) : (_miniSnapshot?.duration ?? 0);
            if (dur > 0) CommitSeek(Math.Clamp(pos + (e.KeyCode == Keys.Right ? 5 : -5), 0, dur));
        }
        else if (e.KeyCode == Keys.Up || e.KeyCode == Keys.Down)
        {
            double delta = e.KeyCode == Keys.Up ? 5 : -5;
            if (_quick && _session != null) { _session.SetVolume(_session.Volume + delta); Invalidate(); }
            else if (!_quick) _owner.SetVolumePublic(_owner.GetVolumePublic() + delta);
        }
        else if (e.KeyCode == Keys.M)
        {
            if (_quick && _session != null)
            {
                if (_session.Volume > 0.5) { _volumeBeforeMute = _session.Volume; _session.SetVolume(0); }
                else _session.SetVolume(_volumeBeforeMute > 0 ? _volumeBeforeMute : 80);
                Invalidate();
            }
            else if (!_quick)
            {
                double cur = _owner.GetVolumePublic();
                if (cur > 0.5) { _volumeBeforeMute = cur; _owner.SetVolumePublic(0); }
                else _owner.SetVolumePublic(_volumeBeforeMute > 0 ? _volumeBeforeMute : 80);
            }
        }
        else if (_quick && e.KeyCode == Keys.Delete && _session != null && _session.Index >= 0)
        {
            _session.RemoveAt(_session.Index);
            SyncStateAndCover();
            Invalidate();
        }
        else if (e.KeyCode == Keys.Escape && _volumePopupVisible) _volumePopupVisible = false;
        else return;
        e.SuppressKeyPress = true;
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Right)
        {
            if (_quick)
            {
                int rq = HitTestQueueIndex(e.Location);
                if (rq >= 0) ShowQueueContextMenu(rq, e.Location);
                else _moreMenu.Show(this, e.Location);
            }
            else
            {
                ShowMiniContextMenu(e.Location);
            }
            return;
        }
        if (e.Button != MouseButtons.Left)
        {
            return;
        }

        if (_volumePopupVisible)
        {
            if (_volumePopupRect.Contains(e.Location))
            {
                _draggingVolume = true;
                UpdateVolumeDrag(e.Location);
                return;
            }
            else if (!_hitRects.TryGetValue("volume", out RectangleF vr) || !vr.Contains(e.Location))
            {
                _volumePopupVisible = false;
                Invalidate();
            }
        }

        if (_progressBarRect.Contains(e.Location))
        {
            _draggingProgress = true;
            UpdateProgressDrag(e.Location);
            return;
        }

        string? hit = HitTest(e.Location);
        if (hit is not null)
        {
            _ = HandleButtonClickAsync(hit);
            return;
        }

        int qIdx = HitTestQueueIndex(e.Location);
        if (qIdx >= 0)
        {
            _ = PlayQueueIndexAsync(qIdx);
            return;
        }

        _draggingWindow = true;
        _dragStartScreen = PointToScreen(e.Location);
        _dragStartForm = Location;
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);

        if (_draggingWindow)
        {
            _draggingWindow = false;
        }

        if (_draggingVolume)
        {
            _draggingVolume = false;
        }

        if (_draggingProgress)
        {
            _draggingProgress = false;
            CommitSeek(_dragPreviewSeconds);
            Invalidate();
        }
    }

    protected override void OnMouseWheel(MouseEventArgs e)
    {
        base.OnMouseWheel(e);
        if (!_quick)
        {
            double nextMain = Math.Clamp(_owner.GetVolumePublic() + (e.Delta > 0 ? 5 : -5), 0, 100);
            _owner.SetVolumePublic(nextMain);
            return;
        }

        if (_volumePopupVisible || (_hitRects.TryGetValue("volume", out RectangleF vr) && vr.Contains(e.Location)))
        {
            if (_session is not null)
            {
                double nextVol = Math.Clamp(_session.Volume + (e.Delta > 0 ? 5 : -5), 0, 100);
                _session.SetVolume(nextVol);
                Invalidate();
            }
            return;
        }

        if (_queueListRect.Contains(e.Location) && _queueMaxScroll > 0)
        {
            int step = (int)Math.Round(S(36f));
            _queueScrollOffset = Math.Clamp(_queueScrollOffset - Math.Sign(e.Delta) * step, 0, _queueMaxScroll);
            Invalidate();
        }
    }

    private string? HitTest(Point pt)
    {
        foreach (KeyValuePair<string, RectangleF> kv in _hitRects)
        {
            if (kv.Value.Contains(pt))
            {
                return kv.Key;
            }
        }
        return null;
    }

    private int HitTestQueueIndex(Point pt)
    {
        if (!_quick || _session is null || _session.Queue.Count == 0 || !_queueListRect.Contains(pt))
        {
            return -1;
        }

        float innerPad = S(6f);
        float relY = pt.Y - _queueListRect.Top - innerPad + _queueScrollOffset;
        if (relY < 0)
        {
            return -1;
        }

        int idx = (int)(relY / _queueRowHeight);
        return (idx >= 0 && idx < _session.Queue.Count) ? idx : -1;
    }

    private void UpdateProgressDrag(Point pt)
    {
        double duration = _quick
            ? (_session?.Engine.Duration.TotalSeconds ?? 0)
            : (_miniSnapshot?.duration ?? 0);

        if (duration <= 0 || _progressBarRect.Width <= 0)
        {
            return;
        }

        double ratio = Math.Clamp((pt.X - _progressBarRect.Left) / _progressBarRect.Width, 0.0, 1.0);
        _dragPreviewSeconds = ratio * duration;
        Invalidate();
    }

    private void CommitSeek(double seconds)
    {
        try
        {
            if (_quick)
            {
                _session?.Engine.Seek(TimeSpan.FromSeconds(Math.Max(0, seconds)));
            }
            else
            {
                _owner.SeekSourceSeconds(Math.Max(0, seconds));
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.CommitSeek", ex);
        }
    }

    private void UpdateVolumeDrag(Point pt)
    {
        if (_session is null || _volumeTrackRect.Height <= 0)
        {
            return;
        }

        double ratio = Math.Clamp((_volumeTrackRect.Bottom - pt.Y) / _volumeTrackRect.Height, 0.0, 1.0);
        _session.SetVolume(Math.Round(ratio * 100.0));
        Invalidate();
    }

    private async Task HandleButtonClickAsync(string action)
    {
        try
        {
            if (_quick && action.StartsWith("remove:", StringComparison.Ordinal) &&
                int.TryParse(action.AsSpan(7), out int removeIdx) && _session is not null)
            {
                _session.RemoveAt(removeIdx);
                SyncStateAndCover();
                Invalidate();
                return;
            }
            switch (action)
            {
                case "close":
                    Close();
                    break;

                case "pin":
                    if (!_quick)
                    {
                        bool next = !TopMost;
                        TopMost = next;
                        AppSettingsStore.Update(s => s.MiniPlayerAlwaysOnTop = next);
                        Invalidate();
                    }
                    break;

                case "restore":
                    _owner.RestoreMainWindow();
                    break;

                case "open":
                case "add":
                    await OpenFileDialogAndAddAsync(play: action == "open");
                    break;

                case "more":
                    if (_hitRects.TryGetValue("more", out RectangleF moreRect))
                    {
                        _moreMenu.Show(this, new Point((int)moreRect.Left, (int)moreRect.Bottom + 4));
                    }
                    break;

                case "order":
                    if (_session is not null)
                    {
                        int idx = Array.IndexOf(OrderCycle, _session.Order);
                        _session.Order = OrderCycle[(idx + 1) % OrderCycle.Length];
                        Invalidate();
                    }
                    break;

                case "volume":
                    _volumePopupVisible = !_volumePopupVisible;
                    Invalidate();
                    break;

                case "previous":
                    if (_quick)
                    {
                        if (_session is not null)
                        {
                            await _session.StepAsync(-1);
                        }
                    }
                    else
                    {
                        _owner.ExecutePlaybackCommand("previous");
                    }
                    break;

                case "togglePlay":
                    if (_quick)
                    {
                        if (_session is not null)
                        {
                            await _session.ToggleAsync();
                        }
                    }
                    else
                    {
                        _owner.ExecutePlaybackCommand("togglePlay");
                    }
                    break;

                case "next":
                    if (_quick)
                    {
                        if (_session is not null)
                        {
                            await _session.StepAsync(1);
                        }
                    }
                    else
                    {
                        _owner.ExecutePlaybackCommand("next");
                    }
                    break;
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException($"MaterialPlayerDeck.Action.{action}", ex);
        }
    }

    private async Task PlayQueueIndexAsync(int index)
    {
        if (!_quick || _session is null)
        {
            return;
        }

        try
        {
            await _session.PlayAsync(index);
            if (!IsDisposed)
            {
                SyncStateAndCover();
                Invalidate();
            }
        }
        catch (Exception ex)
        {
            StartupLog.WriteException("MaterialPlayerDeck.PlayQueueIndexAsync", ex);
        }
    }

    private static string FormatTime(double seconds)
    {
        if (double.IsNaN(seconds) || double.IsInfinity(seconds) || seconds < 0)
        {
            return "00:00";
        }

        TimeSpan ts = TimeSpan.FromSeconds(seconds);
        return ts.TotalHours >= 1
            ? $"{(int)ts.TotalHours}:{ts.Minutes:D2}:{ts.Seconds:D2}"
            : $"{ts.Minutes:D2}:{ts.Seconds:D2}";
    }

    private sealed class CelesteMenuRenderer : ToolStripProfessionalRenderer
    {
        protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e)
        {
            var m = DesktopMaterial.Current;
            using var b = new SolidBrush(m.Surface);
            e.Graphics.FillRectangle(b, e.AffectedBounds);
        }

        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e)
        {
            var m = DesktopMaterial.Current;
            var r = new Rectangle(0, 0, e.AffectedBounds.Width - 1, e.AffectedBounds.Height - 1);
            using var pen = new Pen(Color.FromArgb(m.SurfaceMaterial == "liquidGlass" ? 90 : 48, m.Ink), 1f);
            e.Graphics.DrawRectangle(pen, r);
        }

        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
        {
            var m = DesktopMaterial.Current;
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            var r = new RectangleF(4, 1, e.Item.Bounds.Width - 8, e.Item.Bounds.Height - 2);
            if (e.Item.Selected && e.Item.Enabled)
            {
                DesktopMaterial.Pill(e.Graphics, m.Tonal, r, 7f);
            }
            else if (e.Item is ToolStripMenuItem mi && mi.Checked)
            {
                DesktopMaterial.Pill(e.Graphics, Color.FromArgb(46, m.Primary), r, 7f);
            }
        }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            var m = DesktopMaterial.Current;
            e.TextColor = !e.Item.Enabled ? m.Muted : (e.Item.Selected ? m.OnTonal : m.Ink);
            base.OnRenderItemText(e);
        }

        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            var m = DesktopMaterial.Current;
            int y = e.Item.Height / 2;
            using var pen = new Pen(Color.FromArgb(30, m.Ink), 1f);
            e.Graphics.DrawLine(pen, 10, y, e.Item.Width - 10, y);
        }
    }

    private sealed class TrackPropertiesDialog : System.Windows.Forms.Form
    {
        public TrackPropertiesDialog(PlaylistItem item, TimeSpan duration)
        {
            DesktopMaterial m = DesktopMaterial.Current;

            Text = "属性";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            StartPosition = FormStartPosition.CenterParent;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            BackColor = m.Background;
            ForeColor = m.Ink;
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96, 96);
            ClientSize = new Size(470, 346);

            string filePath = item.FilePath ?? string.Empty;
            string format = string.IsNullOrWhiteSpace(filePath)
                ? "未知"
                : Path.GetExtension(filePath).TrimStart('.').ToUpperInvariant();
            string fileSize = "未知";
            try
            {
                if (!string.IsNullOrWhiteSpace(filePath) && File.Exists(filePath))
                {
                    long len = new FileInfo(filePath).Length;
                    fileSize = len >= 1024 * 1024
                        ? $"{len / (1024.0 * 1024.0):F2} MB ({len:N0} 字节)"
                        : $"{len / 1024.0:F1} KB ({len:N0} 字节)";
                }
            }
            catch
            {
                fileSize = "未知";
            }

            string title = string.IsNullOrWhiteSpace(item.Title) ? Path.GetFileNameWithoutExtension(filePath) : item.Title;
            string artist = string.IsNullOrWhiteSpace(item.Artist) ? "未知艺术家" : item.Artist;
            string album = string.IsNullOrWhiteSpace(item.Album) ? "未知专辑" : item.Album;
            string durText = duration > TimeSpan.Zero ? FormatTime(duration.TotalSeconds) : "--:--";

            TableLayoutPanel table = new()
            {
                Dock = DockStyle.Top,
                AutoSize = true,
                ColumnCount = 2,
                Padding = new Padding(16, 14, 16, 8),
                BackColor = m.Background
            };
            table.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 68));
            table.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));

            AddRow(table, "标题", title, m);
            AddRow(table, "歌手", artist, m);
            AddRow(table, "专辑", album, m);
            AddRow(table, "时长", durText, m);
            AddRow(table, "格式", format, m);
            AddRow(table, "大小", fileSize, m);
            AddRow(table, "路径", filePath, m, multiline: true);

            FlowLayoutPanel buttons = new()
            {
                Dock = DockStyle.Bottom,
                FlowDirection = FlowDirection.RightToLeft,
                Height = 54,
                Padding = new Padding(14, 8, 14, 8),
                BackColor = m.Surface
            };

            Button btnClose = new()
            {
                Text = "关闭",
                Width = 80,
                Height = 30,
                FlatStyle = FlatStyle.Flat,
                BackColor = m.High,
                ForeColor = m.Ink,
                DialogResult = DialogResult.OK
            };
            btnClose.FlatAppearance.BorderSize = 0;

            Button btnCopyAll = new()
            {
                Text = "复制全部",
                Width = 88,
                Height = 30,
                FlatStyle = FlatStyle.Flat,
                BackColor = m.Primary,
                ForeColor = m.OnPrimary
            };
            btnCopyAll.FlatAppearance.BorderSize = 0;
            btnCopyAll.Click += (_, _) =>
            {
                try
                {
                    string summary = $"标题: {title}\r\n歌手: {artist}\r\n专辑: {album}\r\n时长: {durText}\r\n格式: {format}\r\n大小: {fileSize}\r\n路径: {filePath}";
                    Clipboard.SetText(summary);
                }
                catch (Exception ex)
                {
                    StartupLog.WriteException("MaterialPlayerDeck.CopyProperties", ex);
                }
            };

            Button btnCopyPath = new()
            {
                Text = "复制路径",
                Width = 88,
                Height = 30,
                FlatStyle = FlatStyle.Flat,
                BackColor = m.Tonal,
                ForeColor = m.OnTonal
            };
            btnCopyPath.FlatAppearance.BorderSize = 0;
            btnCopyPath.Click += (_, _) =>
            {
                try
                {
                    if (!string.IsNullOrEmpty(filePath))
                    {
                        Clipboard.SetText(filePath);
                    }
                }
                catch (Exception ex)
                {
                    StartupLog.WriteException("MaterialPlayerDeck.CopyPath", ex);
                }
            };

            buttons.Controls.Add(btnClose);
            buttons.Controls.Add(btnCopyAll);
            buttons.Controls.Add(btnCopyPath);

            Controls.Add(table);
            Controls.Add(buttons);
            AcceptButton = btnClose;
            CancelButton = btnClose;
        }

        private static void AddRow(TableLayoutPanel table, string label, string value, DesktopMaterial m, bool multiline = false)
        {
            int row = table.RowCount++;
            table.RowStyles.Add(new RowStyle(SizeType.AutoSize));

            Label lbl = new()
            {
                Text = label,
                AutoSize = true,
                ForeColor = m.Muted,
                Margin = new Padding(0, 6, 8, 6)
            };

            TextBox box = new()
            {
                Text = value,
                ReadOnly = true,
                BorderStyle = BorderStyle.None,
                BackColor = m.Surface,
                ForeColor = m.Ink,
                Dock = DockStyle.Fill,
                Multiline = multiline,
                Height = multiline ? 44 : 22,
                Margin = new Padding(0, 4, 0, 4)
            };

            table.Controls.Add(lbl, 0, row);
            table.Controls.Add(box, 1, row);
        }
    }
}
