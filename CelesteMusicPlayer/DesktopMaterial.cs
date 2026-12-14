using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Text.Json;

namespace CelesteMusicPlayer;

// Flutter sends the resolved ColorScheme + 5-layer appearance & BiliPai glass tokens.
internal sealed record DesktopMaterial(Color Background, Color Surface, Color High, Color Ink,
    Color Muted, Color Primary, Color OnPrimary, Color Tonal, Color OnTonal,
    float CornerRadius = 12f, string SurfaceMaterial = "solid", string SeekBarStyle = "waveform",
    float CoverRadiusPercent = 12f, string FontFamily = "Microsoft YaHei UI",
    float AuxOpacity = 0.96f, float AuxFontScale = 1.0f, bool AuxAmbientCoverTint = true,
    float GlassHighlight = 0.75f, bool AuxTrayShowCover = true,
    string AuxTaskbarStyle = "compact")
{
    internal static DesktopMaterial Current { get; set; } = Parse(new[]
    {
        0x111316, 0x1e2024, 0x282b33, 0xeef0f4, 0xbac3d5, 0xadc6ff, 0x002e69, 0x354b7a, 0xdce6ff
    });

    internal static DesktopMaterial Read(JsonElement colors)
    {
        if (colors.GetArrayLength() != 9) throw new ArgumentException("无效的桌面配色");
        return Parse(colors.EnumerateArray().Select(c => c.GetInt32()).ToArray());
    }

    internal static DesktopMaterial ReadFromMessage(JsonElement msg)
    {
        var m = Read(msg.GetProperty("colors"));
        float corner = m.CornerRadius;
        if (msg.TryGetProperty("cornerRadius", out var cr) && cr.TryGetSingle(out var crVal) && float.IsFinite(crVal))
            corner = Math.Clamp(crVal, 4f, 24f);
        string material = msg.TryGetProperty("surfaceMaterial", out var sm) && sm.GetString() is "solid" or "frosted" or "liquidGlass"
            ? sm.GetString()! : m.SurfaceMaterial;
        string seek = msg.TryGetProperty("seekBarStyle", out var sb) && sb.GetString() is "basic" or "thickCapsule" or "wave" or "waveform"
            ? sb.GetString()! : m.SeekBarStyle;
        float coverPct = m.CoverRadiusPercent;
        if (msg.TryGetProperty("coverRadiusPercent", out var cp) && cp.TryGetSingle(out var cpVal) && float.IsFinite(cpVal))
            coverPct = Math.Clamp(cpVal, 0f, 50f);
        string font = msg.TryGetProperty("fontFamily", out var ff) && !string.IsNullOrWhiteSpace(ff.GetString())
            ? ff.GetString()! : m.FontFamily;
        float auxOpacity = m.AuxOpacity;
        if (msg.TryGetProperty("auxOpacity", out var ao) && ao.TryGetSingle(out var aoVal) && float.IsFinite(aoVal))
            auxOpacity = Math.Clamp(aoVal / 100f, 0.65f, 1.0f);
        float auxFontScale = m.AuxFontScale;
        if (msg.TryGetProperty("auxFontScale", out var af) && af.TryGetSingle(out var afVal) && float.IsFinite(afVal))
            auxFontScale = Math.Clamp(afVal / 100f, 0.85f, 1.25f);
        bool ambient = m.AuxAmbientCoverTint;
        if (msg.TryGetProperty("auxAmbientCoverTint", out var ac) && ac.ValueKind is JsonValueKind.True or JsonValueKind.False)
            ambient = ac.GetBoolean();
        float highlight = m.GlassHighlight;
        if (msg.TryGetProperty("glassHighlight", out var gh) && gh.TryGetSingle(out var ghVal) && float.IsFinite(ghVal))
            highlight = Math.Clamp(ghVal / 100f, 0f, 1f);
        bool trayShowCover = m.AuxTrayShowCover;
        if (msg.TryGetProperty("auxTrayShowCover", out var tc) && tc.ValueKind is JsonValueKind.True or JsonValueKind.False)
            trayShowCover = tc.GetBoolean();
        string taskbarStyle = m.AuxTaskbarStyle;
        if (msg.TryGetProperty("auxTaskbarStyle", out var ts) && ts.ValueKind == JsonValueKind.String
            && ts.GetString() is "compact" or "capsule" or "minimal")
            taskbarStyle = ts.GetString()!;
        return m with
        {
            CornerRadius = corner,
            SurfaceMaterial = material,
            SeekBarStyle = seek,
            CoverRadiusPercent = coverPct,
            FontFamily = font,
            AuxOpacity = auxOpacity,
            AuxFontScale = auxFontScale,
            AuxAmbientCoverTint = ambient,
            GlassHighlight = highlight,
            AuxTrayShowCover = trayShowCover,
            AuxTaskbarStyle = taskbarStyle
        };
    }

    private static DesktopMaterial Parse(int[] values)
    {
        Color At(int i) => Color.FromArgb(values[i] | unchecked((int)0xff000000));
        return new(At(0), At(1), At(2), At(3), At(4), At(5), At(6), At(7), At(8));
    }

    internal void PaintLayeredBackground(Graphics g, RectangleF bounds)
    {
        // 用柔和的表面色（而非死黑纯底）打底，按设置叠加封面/主题色氛围渐层
        g.Clear(Surface);
        if (!AuxAmbientCoverTint || bounds.Width <= 4 || bounds.Height <= 4) return;
        using var ambient = new LinearGradientBrush(
            new PointF(bounds.Left, bounds.Top),
            new PointF(bounds.Right, bounds.Bottom),
            Color.FromArgb(SurfaceMaterial == "liquidGlass" ? 48 : 34, Primary),
            Color.FromArgb(14, Tonal));
        g.FillRectangle(ambient, bounds);
    }

    internal void PaintSurfaceChrome(Graphics g, RectangleF bounds, float radius)
    {
        if (bounds.Width <= 2 || bounds.Height <= 2) return;
        float hl = Math.Clamp(GlassHighlight, 0.1f, 1f);
        using var path = Shape(bounds, radius);
        if (SurfaceMaterial == "liquidGlass")
        {
            // BiliPai 液态玻璃质感：顶部镜面柔光弧 + 斜向透射光泽 + 双层棱镜高光描边
            var sheenRect = new RectangleF(bounds.Left, bounds.Top, bounds.Width, Math.Min(26f, bounds.Height * 0.34f));
            using (var sheen = new LinearGradientBrush(sheenRect, Color.FromArgb((int)(34 * hl), Color.White), Color.FromArgb(0, Color.White), LinearGradientMode.Vertical))
            {
                var saved = g.Save();
                g.SetClip(path, CombineMode.Intersect);
                g.FillRectangle(sheen, sheenRect);
                g.Restore(saved);
            }
            using var rimBrush = new LinearGradientBrush(
                new PointF(bounds.Left, bounds.Top),
                new PointF(bounds.Right, bounds.Bottom),
                Color.FromArgb((int)(135 * hl), Color.White),
                Color.FromArgb((int)(62 * hl), Primary));
            using var rim = new Pen(rimBrush, 1.35f);
            g.DrawPath(rim, path);

            var inner = RectangleF.Inflate(bounds, -1.2f, -1.2f);
            using var innerPath = Shape(inner, Math.Max(1f, radius - 1.2f));
            using var chromaBrush = new LinearGradientBrush(
                new PointF(bounds.Right, bounds.Top),
                new PointF(bounds.Left, bounds.Bottom),
                Color.FromArgb((int)(52 * hl), 125, 211, 252),
                Color.FromArgb((int)(42 * hl), 249, 168, 212));
            using var chroma = new Pen(chromaBrush, 0.85f);
            g.DrawPath(chroma, innerPath);
        }
        else if (SurfaceMaterial == "frosted")
        {
            var sheenRect = new RectangleF(bounds.Left, bounds.Top, bounds.Width, Math.Min(22f, bounds.Height * 0.3f));
            using (var frostGrad = new LinearGradientBrush(sheenRect, Color.FromArgb((int)(22 * hl), Color.White), Color.FromArgb(0, Color.White), LinearGradientMode.Vertical))
            {
                var saved = g.Save();
                g.SetClip(path, CombineMode.Intersect);
                g.FillRectangle(frostGrad, sheenRect);
                g.Restore(saved);
            }
            using var rim = new Pen(Color.FromArgb((int)(64 * hl), Color.White), 1.1f);
            g.DrawPath(rim, path);
        }
        else
        {
            using var rim = new Pen(Color.FromArgb(36, Ink), 1f);
            g.DrawPath(rim, path);
        }
    }

    internal static GraphicsPath Shape(RectangleF r, float radius)
    {
        float d = Math.Min(2 * radius, Math.Min(r.Width, r.Height));
        var path = new GraphicsPath();
        if (d <= 0) return path;
        path.AddArc(r.X, r.Y, d, d, 180, 90);
        path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    internal static void Pill(Graphics g, Color color, RectangleF r, float radius = 99)
    {
        if (r.Width <= 0 || r.Height <= 0) return;
        using var path = Shape(r, radius);
        using var brush = new SolidBrush(color);
        g.FillPath(brush, path);
    }

    internal void Cover(Graphics g, Bitmap? cover, RectangleF box)
    {
        float pct = Math.Clamp(CoverRadiusPercent / 100f, 0.02f, 0.5f);
        float radius = Math.Min(box.Width, box.Height) * Math.Min(pct, box.Width > box.Height ? 0.14f : 0.5f);
        if (cover == null)
        {
            Pill(g, Tonal, box, radius);
            float size = Math.Min(box.Width, box.Height) * .6f;
            DesktopPopupDrawing.Icon(g, "note", new(box.X+(box.Width-size)/2,box.Y+(box.Height-size)/2,size,size), OnTonal);
            return;
        }
        using var path = Shape(box, radius);
        var saved = g.Save();
        g.SetClip(path, CombineMode.Intersect);
        float fit = Math.Min(cover.Width / box.Width, cover.Height / box.Height);
        float w = box.Width * fit, h = box.Height * fit;
        g.DrawImage(cover, box, new RectangleF((cover.Width - w) / 2, (cover.Height - h) / 2, w, h), GraphicsUnit.Pixel);
        g.Restore(saved);
    }

    internal void Transport(Graphics g, string action, RectangleF box, bool playing, bool hover, bool busy = false)
    {
        bool main = action == "togglePlay";
        if (main || hover) Pill(g, main ? Primary : Tonal, box);
        Color color = main ? OnPrimary : hover ? OnTonal : Ink;
        float size = Math.Min(box.Height, box.Width) * .78f;
        var icon = new RectangleF(box.X + (box.Width - size) / 2, box.Y + (box.Height - size) / 2, size, size);
        DesktopPopupDrawing.Icon(g, action, icon, busy ? Color.FromArgb(130, color) : color, playing);
        if (hover && main) Pill(g, Color.FromArgb(40, OnPrimary), box);
    }

    internal void Progress(Graphics g, RectangleF bar, double seconds, double duration)
    {
        var fraction = duration > 0 ? Math.Clamp(seconds / duration, 0, 1) : 0;
        if (!double.IsFinite(fraction)) fraction = 0;

        if (SeekBarStyle == "wave" && bar.Height >= 8)
        {
            float midY = bar.Top + bar.Height / 2f;
            float progX = bar.Left + bar.Width * (float)fraction;
            using var inactivePen = new Pen(Color.FromArgb(62, Muted), 2.2f) { StartCap = LineCap.Round, EndCap = LineCap.Round };
            if (progX < bar.Right) g.DrawLine(inactivePen, progX, midY, bar.Right, midY);

            if (progX > bar.Left + 1f)
            {
                float amp = Math.Min(2.4f, bar.Height * 0.22f);
                var pts = new System.Collections.Generic.List<PointF>();
                for (float x = bar.Left; x <= progX; x += 2f)
                    pts.Add(new PointF(x, midY + amp * (float)Math.Sin((x - bar.Left) * 0.24f)));
                pts.Add(new PointF(progX, midY));
                if (pts.Count >= 2)
                {
                    using var activePen = new Pen(Primary, 2.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round };
                    g.DrawLines(activePen, pts.ToArray());
                }
            }
            float thumbH = Math.Min(bar.Height * 0.85f, 11f);
            Pill(g, Primary, new RectangleF(progX - 1.8f, midY - thumbH / 2f, 3.6f, thumbH), 2f);
            return;
        }

        if (SeekBarStyle == "thickCapsule")
        {
            float capH = Math.Clamp(bar.Height * 0.62f, 5f, 8f);
            var track = new RectangleF(bar.Left, bar.Top + (bar.Height - capH) / 2f, bar.Width, capH);
            Pill(g, Color.FromArgb(56, Muted), track, capH / 2f);
            if (fraction > 0) Pill(g, Primary, track with { Width = Math.Max(capH, track.Width * (float)fraction) }, capH / 2f);
            return;
        }

        if (bar.Height >= 9) bar = bar with { Y = bar.Y + bar.Height * .34f, Height = bar.Height * .32f };
        Pill(g, Color.FromArgb(52, Muted), bar);
        if (fraction <= 0) return;
        Pill(g, Primary, bar with { Width = bar.Width * (float)fraction });
    }
}
