using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Linq;

namespace CelesteMusicPlayer
{
    internal static class DesktopPopupDrawing
    {
        private static readonly string[] CjkFontPriority =
        {
            "Microsoft YaHei UI", "Microsoft YaHei", "DengXian", "HarmonyOS Sans SC",
            "MiSans", "Noto Sans SC", "PingFang SC", "Sarasa UI SC"
        };

        private static HashSet<string>? _installedFamilies;
        private static HashSet<string> InstalledFamilies => _installedFamilies ??=
            new HashSet<string>(FontFamily.Families.Select(f => f.Name), StringComparer.OrdinalIgnoreCase);

        private static string PreferredCjkFamily
        {
            get
            {
                foreach (string name in CjkFontPriority)
                    if (InstalledFamilies.Contains(name)) return name;
                return "Microsoft YaHei UI";
            }
        }

        internal static string ResolveFontFamily(string? requested, string? sampleText = null)
        {
            bool usable = !string.IsNullOrWhiteSpace(requested)
                && !string.Equals(requested, "Segoe UI Variable", StringComparison.OrdinalIgnoreCase)
                && InstalledFamilies.Contains(requested!);
            bool cjkSafe = usable && CjkFontPriority.Contains(requested!, StringComparer.OrdinalIgnoreCase);
            if (sampleText == null)
                return cjkSafe ? requested! : PreferredCjkFamily;
            bool hasCjk = sampleText.Any(c => c > 0x024F);
            if (hasCjk)
                return cjkSafe ? requested! : PreferredCjkFamily;
            return usable ? requested! : PreferredCjkFamily;
        }

        internal static Font CreateFont(float size, bool bold = false, string? sampleText = null)
        {
            var m = DesktopMaterial.Current;
            float scaled = Math.Clamp(size * m.AuxFontScale, 8f, 42f);
            string family = ResolveFontFamily(m.FontFamily, sampleText);
            try
            {
                return new Font(family, scaled, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
            }
            catch
            {
                return new Font(PreferredCjkFamily, scaled, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
            }
        }

        internal static void Text(Graphics g, string text, float size, Color color, RectangleF rect, bool bold = false, StringAlignment align = StringAlignment.Near)
        {
            var prevHint = g.TextRenderingHint;
            var prevInterpolation = g.InterpolationMode;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            using var font = CreateFont(size, bold, text);
            using var brush = new SolidBrush(color);
            using var format = new StringFormat
            {
                Alignment = align,
                Trimming = StringTrimming.EllipsisCharacter,
                FormatFlags = StringFormatFlags.NoWrap,
                LineAlignment = StringAlignment.Center
            };
            g.DrawString(text, font, brush, rect, format);
            g.TextRenderingHint = prevHint;
            g.InterpolationMode = prevInterpolation;
        }

        internal static void Fill(Graphics g, Color color, RectangleF rect)
        {
            using var brush = new SolidBrush(color);
            g.FillRectangle(brush, rect);
        }

        internal static void Icon(Graphics g, string action, RectangleF rect, Color color, bool playing = false)
        {
            var saved = g.Save();
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.TranslateTransform(rect.X, rect.Y);
            g.ScaleTransform(rect.Width / 20f, rect.Height / 20f);
            using var p = new Pen(color, 1.65f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round };
            using var fill = new SolidBrush(color);
            switch (action)
            {
                case "toggleTheme":
                    g.DrawEllipse(p, 3, 3, 14, 14);
                    g.FillPie(fill, 3, 3, 14, 14, 90, 180);
                    break;
                case "note":
                    g.DrawLine(p, 12.5f, 13, 12.5f, 3.5f);
                    g.DrawLine(p, 12.5f, 3.5f, 17, 5.2f);
                    g.FillEllipse(fill, 4.5f, 10.5f, 8.8f, 6.6f);
                    break;
                case "close":
                    g.DrawLine(p, 5.5f, 5.5f, 14.5f, 14.5f);
                    g.DrawLine(p, 5.5f, 14.5f, 14.5f, 5.5f);
                    break;
                case "add":
                    g.DrawLine(p, 4, 10, 16, 10);
                    g.DrawLine(p, 10, 4, 10, 16);
                    break;
                case "showMini":
                    using (var r1 = DesktopMaterial.Shape(new RectangleF(2.5f, 4, 15, 12), 2.5f)) g.DrawPath(p, r1);
                    using (var r2 = DesktopMaterial.Shape(new RectangleF(9.5f, 9.2f, 6, 4.8f), 1.2f)) g.FillPath(fill, r2);
                    break;
                case "showScattered":
                    g.DrawLine(p, 2.5f, 4.5f, 12, 4.5f);
                    g.DrawLine(p, 2.5f, 9.5f, 8.5f, 9.5f);
                    g.DrawLine(p, 2.5f, 14.5f, 7, 14.5f);
                    g.FillPolygon(fill, new[] { new PointF(11.5f, 8.2f), new PointF(18f, 12f), new PointF(11.5f, 15.8f) });
                    break;
                case "toggleTaskbarPlayer":
                    using (var tb = DesktopMaterial.Shape(new RectangleF(2.5f, 3.5f, 15, 13), 2.2f)) g.DrawPath(p, tb);
                    g.DrawLine(p, 3, 13, 17, 13);
                    break;
                case "unlockLyrics":
                case "lock":
                    using (var body = DesktopMaterial.Shape(new RectangleF(4.5f, 9, 11, 7.8f), 2f)) g.DrawPath(p, body);
                    g.DrawArc(p, 6.2f, 2.5f, 7.6f, 9.5f, 160, action == "lock" ? 220 : 145);
                    g.FillEllipse(fill, 8.8f, 11.7f, 2.4f, 2.4f);
                    break;
                case "pin":
                    g.FillPolygon(fill, new[] { new PointF(6.5f, 3.2f), new PointF(13.5f, 3.2f), new PointF(12.6f, 8.8f), new PointF(15.5f, 11.6f), new PointF(4.5f, 11.6f), new PointF(7.4f, 8.8f) });
                    g.DrawLine(p, 10, 11.6f, 10, 17.6f);
                    break;
                case "previous":
                    using (var barL = DesktopMaterial.Shape(new RectangleF(4.2f, 4.8f, 2.3f, 10.4f), 1.1f)) g.FillPath(fill, barL);
                    var prevTri = new[] { new PointF(15.6f, 4.8f), new PointF(7.4f, 10f), new PointF(15.6f, 15.2f) };
                    g.FillPolygon(fill, prevTri);
                    g.DrawPolygon(p, prevTri);
                    break;
                case "next":
                    using (var barR = DesktopMaterial.Shape(new RectangleF(13.5f, 4.8f, 2.3f, 10.4f), 1.1f)) g.FillPath(fill, barR);
                    var nextTri = new[] { new PointF(4.4f, 4.8f), new PointF(12.6f, 10f), new PointF(4.4f, 15.2f) };
                    g.FillPolygon(fill, nextTri);
                    g.DrawPolygon(p, nextTri);
                    break;
                case "togglePlay":
                    if (playing)
                    {
                        using var b1 = DesktopMaterial.Shape(new RectangleF(5.5f, 4.4f, 3.3f, 11.2f), 1.4f);
                        using var b2 = DesktopMaterial.Shape(new RectangleF(11.2f, 4.4f, 3.3f, 11.2f), 1.4f);
                        g.FillPath(fill, b1);
                        g.FillPath(fill, b2);
                    }
                    else
                    {
                        var playTri = new[] { new PointF(6.6f, 4.0f), new PointF(16.2f, 10.0f), new PointF(6.6f, 16.0f) };
                        g.FillPolygon(fill, playTri);
                        g.DrawPolygon(p, playTri);
                    }
                    break;
                case "exit":
                    g.DrawLines(p, new[] { new PointF(9, 3.5f), new PointF(4.2f, 3.5f), new PointF(4.2f, 16.5f), new PointF(9, 16.5f) });
                    g.DrawLine(p, 9.2f, 10, 16.8f, 10);
                    g.DrawLines(p, new[] { new PointF(13.8f, 7), new PointF(16.8f, 10), new PointF(13.8f, 13) });
                    break;
                case "favorite":
                    using (var path = new GraphicsPath())
                    {
                        path.AddBezier(10, 16.4f, 0.8f, 11.2f, 2.2f, 1.8f, 10, 6.4f);
                        path.AddBezier(10, 6.4f, 17.8f, 1.8f, 19.2f, 11.2f, 10, 16.4f);
                        g.DrawPath(p, path);
                    }
                    break;
                case "openLogs":
                    g.DrawRectangle(p, 3, 6, 14, 10);
                    g.DrawLines(p, new[] { new Point(3, 6), new Point(3, 4), new Point(8, 4), new Point(10, 6) });
                    break;
                case "toggleLyrics":
                    g.DrawLine(p, 3.8f, 5.2f, 16.2f, 5.2f);
                    g.DrawLine(p, 3.8f, 10f, 12.2f, 10f);
                    g.DrawLine(p, 3.8f, 14.8f, 14.2f, 14.8f);
                    break;
                case "openSettings":
                    g.DrawLine(p, 3.5f, 5.2f, 16.5f, 5.2f);
                    g.DrawLine(p, 3.5f, 10f, 16.5f, 10f);
                    g.DrawLine(p, 3.5f, 14.8f, 16.5f, 14.8f);
                    g.FillEllipse(fill, 5.6f, 3.4f, 3.6f, 3.6f);
                    g.FillEllipse(fill, 11.4f, 8.2f, 3.6f, 3.6f);
                    g.FillEllipse(fill, 6.8f, 13.0f, 3.6f, 3.6f);
                    break;
                case "openDsp":
                    g.DrawLine(p, 5, 3.5f, 5, 16.5f);
                    g.DrawLine(p, 10, 3.5f, 10, 16.5f);
                    g.DrawLine(p, 15, 3.5f, 15, 16.5f);
                    g.FillEllipse(fill, 3.1f, 5.5f, 3.8f, 3.8f);
                    g.FillEllipse(fill, 8.1f, 10.5f, 3.8f, 3.8f);
                    g.FillEllipse(fill, 13.1f, 4.5f, 3.8f, 3.8f);
                    break;
                default:
                    using (var defBox = DesktopMaterial.Shape(new RectangleF(3, 4, 14, 12), 2.2f)) g.DrawPath(p, defBox);
                    g.DrawLine(p, 3, 8, 17, 8);
                    break;
            }
            g.Restore(saved);
        }
    }
}
