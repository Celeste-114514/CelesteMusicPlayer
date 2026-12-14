using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace CelesteMusicPlayer;

// The overlay has a per-pixel alpha surface. No transparent color key or browser window.
internal sealed class MaterialLyricsOverlay : Form
{
    private readonly MainWindow _owner;
    private readonly DesktopLyricPreferences _prefs;
    private readonly Timer _timer = new() { Interval = 50 };
    private AppSettingsState _settings = AppSettingsStore.Load();
    private readonly string[] _tools = { "previous", "togglePlay", "next", "minus", "offset", "add", "toggleLyrics", "openSettings", "lock", "close" };
    private readonly RectangleF[] _hits = new RectangleF[10];
    private Point? _grab;
    private int _hover = -1;
    private int _screen = -2;
    private bool _layoutDirty = true;
    private object? _lastFrame;
    private PrivateFontCollection? _fonts;
    private FontFamily? _font;
    private bool _vertical;
    private float ScalePx => DeviceDpi / 96f;
    internal bool IsLocked { get; private set; }
    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams
    {
        get
        {
            var cp = base.CreateParams;
            cp.ExStyle |= 0x80000 | 0x80 | 0x08000000; // layered, tool, no activate
            if (IsLocked) cp.ExStyle |= 0x20;
            return cp;
        }
    }

    internal MaterialLyricsOverlay(MainWindow owner, DesktopLyricPreferences prefs)
    {
        _owner = owner;
        _prefs = prefs;
        Text = "Celeste 桌面歌词";
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        IsLocked = _settings.DesktopLyricLockOnStart || _settings.DesktopLyricClickThrough;
        Location = _settings.DesktopLyricPosX == int.MinValue || _settings.DesktopLyricPosY == int.MinValue
            ? new Point(0, 0) : new Point(_settings.DesktopLyricPosX, _settings.DesktopLyricPosY);
        _timer.Tick += (_, _) => Tick();
        DpiChanged += (_, _) => _layoutDirty = true;
        Shown += (_, _) => { ApplySettings(_settings); Tick(); _timer.Start(); };
        FormClosing += (_, e) =>
        {
            if (e.CloseReason != CloseReason.UserClosing) return;
            e.Cancel = true;
            _owner.DispatcherQueue.TryEnqueue(_owner.ToggleDesktopLyricsPublic);
        };
    }

    internal void SetLocked(bool value)
    {
        IsLocked = value;
        _grab = null;
        Capture = false;
        int style = GetWindowLongW(Handle, -20);
        SetWindowLongW(Handle, -20, value ? style | 0x20 : style & ~0x20);
        _lastFrame = null;
    }

    internal void ApplySettings(AppSettingsState state)
    {
        if (_settings.DesktopLyricClickThrough != state.DesktopLyricClickThrough)
            SetLocked(state.DesktopLyricClickThrough);
        _settings = state;
        _font?.Dispose();
        _fonts?.Dispose();
        _fonts = null;
        try
        {
            if (System.IO.File.Exists(state.DesktopLyricFontFile))
            {
                _fonts = new PrivateFontCollection();
                _fonts.AddFontFile(state.DesktopLyricFontFile);
                _font = _fonts.Families[0];
            }
            else _font = new FontFamily(state.DesktopLyricFontFamily);
        }
        catch { _font = new FontFamily("Microsoft YaHei UI"); }
        RefreshLayout();
    }

    internal void RefreshLayout()
    {
        TopMost = _prefs.Topmost;
        _layoutDirty = true;
        _lastFrame = null;
    }

    private Rectangle Work
    {
        get
        {
            var screens = Screen.AllScreens;
            return _prefs.Monitor >= 0 && _prefs.Monitor < screens.Length
                ? screens[_prefs.Monitor].WorkingArea : Screen.FromControl(this).WorkingArea;
        }
    }

    private float Zoom => Math.Clamp(_settings.DesktopLyricScale, 50, 150) / 100f;
    private void LayoutOverlay()
    {
        _layoutDirty = false;
        var area = Work;
        _vertical = _settings.DesktopLyricDirection == "Vertical";
        float text = (float)(_settings.DesktopLyricFontSize * 1.55 +
            (_settings.DesktopLyricVisibleLines - 1) * (_settings.DesktopLyricSecondaryFontSize * 1.5 + _settings.DesktopLyricLineSpacing)) * Zoom;
        int width = (int)Math.Ceiling((_vertical ? Math.Max(420, text + 32) : 970) * ScalePx);
        int height = (int)Math.Ceiling((_vertical ? 760 : text + 70) * ScalePx);
        Size = new Size(Math.Min(width, area.Width), Math.Min(height, area.Height));
        bool fresh = _screen == -2 && _settings.DesktopLyricPosX == int.MinValue;
        bool moved = _screen != -2 && _screen != _prefs.Monitor;
        _screen = _prefs.Monitor;
        if (fresh || moved || !area.IntersectsWith(Bounds)) PositionAt(7, false);
        else ClampTo(area);
    }

    private void ClampTo(Rectangle area)
    {
        Location = new Point(Math.Clamp(Left, area.Left, Math.Max(area.Left, area.Right - Width)),
            Math.Clamp(Top, area.Top, Math.Max(area.Top, area.Bottom - Height)));
    }

    internal void PositionAt(int slot, bool save = true)
    {
        var area = Work;
        slot = Math.Clamp(slot, 0, 8);
        Location = new Point(area.Left + (area.Width - Width) * (slot % 3) / 2,
            area.Top + (area.Height - Height) * (slot / 3) / 2);
        if (save) SavePosition();
    }

    private void SavePosition()
    {
        var pos = Location;
        AppSettingsStore.Update(s => { s.DesktopLyricPosX = pos.X; s.DesktopLyricPosY = pos.Y; });
    }

    private bool Fullscreen()
    {
        nint hwnd = GetForegroundWindow();
        if (!_prefs.HideFullscreen || hwnd == 0 || hwnd == Handle || hwnd == GetShellWindow()) return false;
        if (!GetWindowRect(hwnd, out var r)) return false;
        var screen = Screen.FromControl(this).Bounds;
        if (r.Left > screen.Left || r.Top > screen.Top || r.Right < screen.Right || r.Bottom < screen.Bottom) return false;
        var name = new System.Text.StringBuilder(128);
        GetClassNameW(hwnd, name, name.Capacity);
        return name.ToString() is not ("Progman" or "WorkerW" or "Shell_TrayWnd");
    }

    private void Tick()
    {
        if (IsDisposed || !IsHandleCreated) return;
        try
        {
            if (_layoutDirty) LayoutOverlay();
            var s = _settings;
            var state = _owner.CapturePlaybackState();
            var lines = _owner.DesktopLines(state.trackId);
            bool hidden = s.DesktopLyricHideWhenPaused && !state.playing ||
                s.DesktopLyricHideWithoutLyric && lines.Count == 0 || Fullscreen();
            int offset = _prefs.Offset(state.trackId);
            var frame = DesktopLyricFrame.Resolve(lines, state.position - (offset + s.LyricOffsetMs) / 1000d,
                state.duration, _prefs.Highlight, _prefs.Secondary, !s.DesktopLyricHideTranslation,
                s.DesktopLyricShowRomanization, state.title);
            bool inside = Bounds.Contains(Cursor.Position);
            bool controls = !IsLocked && (_grab != null || inside);
            _timer.Interval = hidden || !state.playing ? 120 : 40;
            object key = hidden ? false : (frame, controls, inside, _hover, state.playing, offset, DesktopMaterial.Current, Size, IsLocked);
            if (Equals(_lastFrame, key)) return;
            _lastFrame = key;
            using var image = new Bitmap(Width, Height, PixelFormat.Format32bppPArgb);
            if (!hidden)
            {
                using var g = Graphics.FromImage(image);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                g.ScaleTransform(ScalePx, ScalePx);
                float w = Width / ScalePx, h = Height / ScalePx;
                if (controls)
                {
                    // A nonzero alpha gives the gaps between letters a draggable hit target.
                    DesktopPopupDrawing.Fill(g, Color.FromArgb(1,0,0,0),new(0,0,w,h));
                    PaintTools(g, w, state.playing, offset);
                }
                else if (IsLocked && s.DesktopLyricShowUnlockWhenLocked && inside)
                    DesktopPopupDrawing.Text(g,"右键托盘图标解锁歌词",13,Color.White,new(0,0,w,36),true,StringAlignment.Center);
                DrawLyrics(g, frame, w, h);
            }
            Present(image, (byte)(s.DesktopLyricOpacity * 255 / 100));
        }
        catch (Exception ex)
        {
            _timer.Interval = 1000;
            StartupLog.WriteException("DesktopLyrics.Draw", ex);
        }
    }

    private void PaintTools(Graphics g, float w, bool playing, int offset)
    {
        float x = (w - 384) / 2;
        DesktopMaterial.Pill(g, Color.FromArgb(238, 20, 29, 49), new(x-6, 2, 396, 42));
        for (int i = 0; i < _tools.Length; ++i)
        {
            float width = i == 4 ? 78 : 34;
            var b = _hits[i] = new(x, 6, width, 34);
            if (_hover == i) DesktopMaterial.Pill(g,Color.FromArgb(74,160,196,255),b);
            if (i == 4) DesktopPopupDrawing.Text(g, (offset / 1000d).ToString("+0.00;-0.00;0.00") + " s",12,Color.White,b,false,StringAlignment.Center);
            else if (i == 3) { using var pen = new Pen(Color.White,1.5f); g.DrawLine(pen,x+10,23,x+24,23); }
            else DesktopPopupDrawing.Icon(g,_tools[i],new(x+7,13,20,20),Color.White,playing);
            x += width;
        }
    }

    private static Color ParseColor(string value, Color fallback)
    {
        try { return ColorTranslator.FromHtml(value); } catch { return fallback; }
    }

    private void DrawLyrics(Graphics g, DesktopLyricFrame frame, float w, float h)
    {
        var s = _settings;
        float size = (float)s.DesktopLyricFontSize * Zoom, small = (float)s.DesktopLyricSecondaryFontSize * Zoom;
        float gap = (float)s.DesktopLyricLineSpacing * Zoom;
        string[] rows = { frame.Text, frame.Sub, frame.Third };
        int count = Math.Min(3, s.DesktopLyricVisibleLines);
        float span = size * 1.5f;
        for (int i = 1; i < count; i++) if (rows[i].Length > 0) span += small * 1.45f + gap;
        var box = _vertical ? new RectangleF((w-span)/2-8,48,span+16,h-52) : new RectangleF(6,48,w-12,span+16);
        if (s.DesktopLyricShowBackgroundBar)
            DesktopMaterial.Pill(g, ParseColor(s.DesktopLyricBackgroundColor,Color.FromArgb(130,0,0,0)),box,16);
        float cursor = _vertical ? box.Right - 8 : box.Top + 8;
        for (int i = 0; i < count; i++)
        {
            if (string.IsNullOrWhiteSpace(rows[i])) continue;
            float fontSize = i == 0 ? size : small;
            float depth = fontSize * (i == 0 ? 1.5f : 1.45f);
            using var format = new StringFormat(StringFormat.GenericTypographic);
            if (_vertical) format.FormatFlags |= StringFormatFlags.DirectionVertical;
            using var path = new GraphicsPath();
            var style = _prefs.Bold && i == 0 && _font!.IsStyleAvailable(FontStyle.Bold) ? FontStyle.Bold : FontStyle.Regular;
            path.AddString(rows[i],_font!, (int)style,fontSize,PointF.Empty,format);
            var bounds = path.GetBounds();
            float extent = _vertical ? bounds.Height : bounds.Width;
            float length = (_vertical ? box.Height : box.Width) - 30;
            if (extent <= 0 || length <= 0) continue;
            float factor = Math.Min(1,length / extent);
            float padding = (length - extent * factor) * (s.DesktopLyricAlign == "Left" ? 0 : s.DesktopLyricAlign == "Right" ? 1 : .5f);
            float x = _vertical ? cursor - (depth + bounds.Width * factor) / 2 : box.X + 15 + padding;
            float y = _vertical ? box.Y + 15 + padding : cursor + (depth - bounds.Height * factor) / 2;
            using var matrix = new Matrix(factor,0,0,factor,x-bounds.X*factor,y-bounds.Y*factor);
            path.Transform(matrix);
            cursor += (_vertical ? -1 : 1) * (depth + gap);
            var rect = path.GetBounds();
            if (s.DesktopLyricShadowStrength > 0)
            {
                var state = g.Save();
                g.TranslateTransform(1,2);
                using var shadow = new Pen(Color.FromArgb(45*s.DesktopLyricShadowStrength,0,0,0),3) { LineJoin = LineJoin.Round };
                g.DrawPath(shadow,path);
                g.Restore(state);
            }
            if (s.DesktopLyricOutlineWidth > 0)
            {
                using var outline = new Pen(ParseColor(s.DesktopLyricOutlineColor,Color.Black),(float)s.DesktopLyricOutlineWidth*2) { LineJoin = LineJoin.Round };
                g.DrawPath(outline,path);
            }
            using var baseBrush = new SolidBrush(ParseColor(s.DesktopLyricUnplayedColor,Color.White));
            g.FillPath(baseBrush,path);
            if (i != 0 || frame.Fraction <= 0) continue;
            var saved = g.Save();
            if (frame.Fraction < 1)
                g.SetClip(_vertical ? rect with { Height = rect.Height * (float)frame.Fraction } : rect with { Width = rect.Width * (float)frame.Fraction });
            using Brush sung = s.DesktopLyricColorMode == "Gradient"
                ? new LinearGradientBrush(rect,ParseColor(s.DesktopLyricGradientStart,Color.SkyBlue),
                    ParseColor(s.DesktopLyricGradientEnd,Color.Pink),_vertical ? 90f : 0f)
                : new SolidBrush(s.DesktopLyricColorMode == "Theme" ? DesktopMaterial.Current.Primary : ParseColor(s.DesktopLyricPlayedColor,Color.SkyBlue));
            g.FillPath(sung,path);
            g.Restore(saved);
        }
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        if (_grab is { } delta) { Location = Cursor.Position - new Size(delta); return; }
        _hover = Array.FindIndex(_hits,b => b.Contains(e.X/ScalePx,e.Y/ScalePx));
        Cursor = _hover < 0 ? Cursors.SizeAll : Cursors.Hand;
    }
    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (IsLocked) return;
        if (e.Button == MouseButtons.Right) { _owner.ShowLyricsOptions(); return; }
        if (e.Button != MouseButtons.Left) return;
        int i = Array.FindIndex(_hits,b => b.Contains(e.X/ScalePx,e.Y/ScalePx));
        if (i < 0) { Capture = true; _grab = e.Location; return; }
        _owner.DispatcherQueue.TryEnqueue(() =>
        {
            if (IsDisposed) return;
            try
            {
                if (i < 3) _owner.ExecutePlaybackCommand(_tools[i]);
                else if (i <= 5)
                {
                    string track = _owner.CapturePlaybackState().trackId;
                    _prefs.SetOffset(track,i == 4 ? 0 : _prefs.Offset(track) + (i-4)*100);
                }
                else if (i == 6)
                {
                    AppSettingsStore.Update(s => s.DesktopLyricHideTranslation = !s.DesktopLyricHideTranslation);
                    ApplySettings(AppSettingsStore.Load());
                }
                else if (i == 7) _owner.ShowLyricsOptions();
                else if (i == 8) SetLocked(true);
                else _owner.ToggleDesktopLyricsPublic();
            }
            catch (Exception ex) { StartupLog.WriteException("DesktopLyrics.Action", ex); }
        });
    }
    protected override void OnMouseUp(MouseEventArgs e)
    {
        if (_grab == null) return;
        _grab = null; Capture = false;
        ClampTo(Work);
        SavePosition();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { _timer.Dispose(); _fonts?.Dispose(); _font?.Dispose(); }
        base.Dispose(disposing);
    }

    private void Present(Bitmap image, byte opacity)
    {
        nint dc = CreateCompatibleDC(0), bitmap = image.GetHbitmap(Color.FromArgb(0)), old = SelectObject(dc,bitmap);
        try
        {
            Point origin = default, dest = Location;
            Size size = image.Size;
            var blend = new Blend { Alpha = opacity, Format = 1 };
            if (!UpdateLayeredWindow(Handle,0,ref dest,ref size,dc,ref origin,0,ref blend,2))
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
        finally { SelectObject(dc,old); DeleteObject(bitmap); DeleteDC(dc); }
    }

    [StructLayout(LayoutKind.Sequential)] private struct Blend { public byte Op, Flags, Alpha, Format; }
    [StructLayout(LayoutKind.Sequential)] private struct Rect { public int Left,Top,Right,Bottom; }
    [DllImport("user32.dll",SetLastError=true)] private static extern bool UpdateLayeredWindow(nint h,nint target,ref Point dest,ref Size size,nint source,ref Point origin,uint key,ref Blend blend,uint flags);
    [DllImport("user32.dll")] private static extern int GetWindowLongW(nint h,int index);
    [DllImport("user32.dll")] private static extern int SetWindowLongW(nint h,int index,int value);
    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern nint GetShellWindow();
    [DllImport("user32.dll")] private static extern bool GetWindowRect(nint h,out Rect rect);
    [DllImport("user32.dll")] private static extern int GetClassNameW(nint h,[Out] System.Text.StringBuilder name,int length);
    [DllImport("gdi32.dll")] private static extern nint CreateCompatibleDC(nint dc);
    [DllImport("gdi32.dll")] private static extern nint SelectObject(nint dc,nint obj);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(nint obj);
    [DllImport("gdi32.dll")] private static extern bool DeleteDC(nint dc);
}
