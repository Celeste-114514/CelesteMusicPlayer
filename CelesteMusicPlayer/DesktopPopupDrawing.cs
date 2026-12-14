using System;
using System.Drawing;
using System.Drawing.Drawing2D;
namespace CelesteMusicPlayer
{
    internal static class DesktopPopupDrawing
    {
        internal static void Text(Graphics g, string text, float size, Color color, RectangleF rect, bool bold = false, StringAlignment align = StringAlignment.Near)
        { using var font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel); using var brush = new SolidBrush(color); using var format = new StringFormat { Alignment = align, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap, LineAlignment = StringAlignment.Center }; g.DrawString(text, font, brush, rect, format); }
        internal static void Fill(Graphics g, Color color, RectangleF rect) { using var brush = new SolidBrush(color); g.FillRectangle(brush, rect); }
        internal static void Icon(Graphics g, string action, RectangleF rect, Color color, bool playing = false)
        {
            var saved = g.Save(); g.TranslateTransform(rect.X, rect.Y); g.ScaleTransform(rect.Width / 20, rect.Height / 20); using var p = new Pen(color, 1.45f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round };
            switch (action)
            {
                case "toggleTheme":
                    g.DrawEllipse(p, 3, 3, 14, 14);
                    using (var fill = new SolidBrush(color)) g.FillPie(fill, 3, 3, 14, 14, 90, 180);
                    break;
                case "note":
                    g.DrawLine(p, 12, 13, 12, 3); g.DrawLine(p, 12, 3, 17, 5);
                    using (var b = new SolidBrush(color)) g.FillEllipse(b, 4, 10, 9, 7);
                    break;
                case "close": g.DrawLine(p, 5, 5, 15, 15); g.DrawLine(p, 5, 15, 15, 5); break;
                case "add": g.DrawLine(p, 3, 10, 17, 10); g.DrawLine(p, 10, 3, 10, 17); break;
                case "showMini": g.DrawRectangle(p, 2, 4, 16, 12); g.DrawRectangle(p, 9, 9, 7, 5); break;
                case "showScattered": g.DrawLine(p, 2, 4, 12, 4); g.DrawLine(p, 2, 9, 8, 9); g.DrawLine(p, 2, 14, 6, 14);
                    g.DrawPolygon(p, new Point[] { new(11, 8), new(18, 12), new(11, 16) }); break;
                case "toggleTaskbarPlayer": g.DrawRectangle(p, 2, 3, 16, 14); g.DrawLine(p, 2, 13, 18, 13); break;
                case "unlockLyrics": case "lock":
                    g.DrawRectangle(p, 4, 9, 12, 8); g.DrawArc(p, 6, 2, 8, 10, 160, action == "lock" ? 220 : 145);
                    g.DrawLine(p, 10, 12, 10, 14); break;
                case "pin": g.DrawPolygon(p, new Point[] {new(6,3),new(14,3),new(13,9),new(16,12),new(4,12),new(7,9)});
                    g.DrawLine(p, 10, 12, 10, 18); break;
                case "previous": g.DrawLine(p, 5, 5, 5, 15); g.DrawPolygon(p, new[] { new Point(15, 5), new Point(7, 10), new Point(15, 15) }); break;
                case "next": g.DrawLine(p, 15, 5, 15, 15); g.DrawPolygon(p, new[] { new Point(5, 5), new Point(13, 10), new Point(5, 15) }); break;
                case "togglePlay": if (playing) { g.DrawLine(p, 7, 5, 7, 15); g.DrawLine(p, 13, 5, 13, 15); } else g.DrawPolygon(p, new[] { new Point(7, 4), new Point(16, 10), new Point(7, 16) }); break;
                case "exit": g.DrawLines(p, new[] { new Point(9, 3), new Point(4, 3), new Point(4, 17), new Point(9, 17) }); g.DrawLine(p, 9, 10, 17, 10); g.DrawLines(p, new[] { new Point(14, 7), new Point(17, 10), new Point(14, 13) }); break;
                case "favorite": using (var path = new GraphicsPath()) { path.AddBezier(10, 16, 0, 11, 2, 1, 10, 6); path.AddBezier(10, 6, 18, 1, 20, 11, 10, 16); g.DrawPath(p, path); } break;
                case "openLogs": g.DrawRectangle(p, 3, 6, 14, 10); g.DrawLines(p, new[] { new Point(3, 6), new Point(3, 4), new Point(8, 4), new Point(10, 6) }); break;
                case "toggleLyrics": g.DrawLine(p, 4, 5, 16, 5); g.DrawLine(p, 4, 10, 12, 10); g.DrawLine(p, 4, 15, 14, 15); break;
                case "openSettings": g.DrawLine(p, 4, 5, 16, 5); g.DrawLine(p, 4, 10, 16, 10); g.DrawLine(p, 4, 15, 16, 15); g.DrawLine(p, 7, 3, 7, 7); g.DrawLine(p, 13, 8, 13, 12); g.DrawLine(p, 8, 13, 8, 17); break;
                case "openDsp": g.DrawLine(p, 5, 3, 5, 17); g.DrawLine(p, 10, 3, 10, 17); g.DrawLine(p, 15, 3, 15, 17); g.DrawEllipse(p, 3.2f, 5.5f, 3.6f, 3.6f); g.DrawEllipse(p, 8.2f, 10.5f, 3.6f, 3.6f); g.DrawEllipse(p, 13.2f, 4.5f, 3.6f, 3.6f); break;
                default: g.DrawRectangle(p, 3, 4, 14, 12); g.DrawLine(p, 3, 8, 17, 8); break;
            }
            g.Restore(saved);
        }
    }
}
