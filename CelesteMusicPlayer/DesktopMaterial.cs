using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Text.Json;

namespace CelesteMusicPlayer;

// Flutter sends the resolved ColorScheme (including dynamic cover and contrast).
internal sealed record DesktopMaterial(Color Background, Color Surface, Color High, Color Ink,
    Color Muted, Color Primary, Color OnPrimary, Color Tonal, Color OnTonal)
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

    private static DesktopMaterial Parse(int[] values)
    {
        Color At(int i) => Color.FromArgb(values[i] | unchecked((int)0xff000000));
        return new(At(0), At(1), At(2), At(3), At(4), At(5), At(6), At(7), At(8));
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
        float radius = Math.Min(box.Width, box.Height) * (box.Width > box.Height ? .1f : .24f);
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
        if (bar.Height >= 9) bar = bar with { Y = bar.Y + bar.Height * .34f, Height = bar.Height * .32f };
        Pill(g, Color.FromArgb(52, Muted), bar);
        var fraction = duration > 0 ? Math.Clamp(seconds / duration, 0, 1) : 0;
        if (!double.IsFinite(fraction) || fraction <= 0) return;
        Pill(g, Primary, bar with { Width = bar.Width * (float)fraction });
    }
}
