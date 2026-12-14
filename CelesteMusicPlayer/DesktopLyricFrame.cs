using System;
using System.Collections.Generic;

namespace CelesteMusicPlayer;

internal readonly record struct DesktopLyricFrame(string Text, string Sub, string Third, double Fraction)
{
    internal static string ToLrc(IReadOnlyList<LyricLine> lines)
    {
        static string Stamp(TimeSpan t) => $"{(int)t.TotalMinutes:00}:{t.Seconds:00}.{t.Milliseconds:000}";
        var result = new System.Text.StringBuilder();
        foreach (var line in lines)
        {
            result.Append('[').Append(Stamp(line.Time)).Append(']');
            if (line.CharTimes is { } times && times.Count == line.Text.Length)
            {
                // LyricsLoader represents inline LRC stamps relative to their parent line.
                TimeSpan last = TimeSpan.Zero;
                for (int i = 0; i < line.Text.Length; i++)
                {
                    var relative = times[i] - line.Time;
                    if (relative != last && relative >= TimeSpan.Zero)
                        result.Append('<').Append(Stamp(relative)).Append('>');
                    result.Append(line.Text[i]);
                    last = relative;
                }
            }
            else result.Append(line.Text);
            result.AppendLine();
        }
        return result.ToString();
    }

    internal static DesktopLyricFrame Resolve(IReadOnlyList<LyricLine> lines, double seconds,
        double duration, string mode, string secondary, bool translate, bool roman, string fallback)
    {
        int lo = 0, hi = lines.Count;
        while (lo < hi)
        {
            int mid = (lo + hi) / 2;
            if (lines[mid].Time.TotalSeconds <= seconds) lo = mid + 1;
            else hi = mid;
        }
        int i = lo - 1;
        while (i >= 0 && lines[i].IsTranslation) i--;
        if (i < 0) return new(fallback, lines.Count == 0 || secondary == "none" ? "" : lines[0].Text, "", 0);
        var line = lines[i];
        int next = i + 1, prev = i - 1;
        while (next < lines.Count && lines[next].IsTranslation) next++;
        while (prev >= 0 && lines[prev].IsTranslation) prev--;
        string translation = translate && i + 1 < next ? lines[i + 1].Text : "";
        string reading = roman ? line.Romanization ?? "" : "";
        string following = next < lines.Count ? lines[next].Text : "";
        string sub = secondary switch
        {
            "translation" => translation.Length > 0 ? translation : reading.Length > 0 ? reading : following,
            "roman" => reading,
            "next" => following,
            "previous" => prev >= 0 ? lines[prev].Text : "",
            _ => ""
        };
        string third = secondary == "none" ? "" : reading.Length > 0 && sub != reading ? reading :
            translation.Length > 0 && sub != translation ? translation : "";
        double start = line.Time.TotalSeconds;
        double end = next < lines.Count ? lines[next].Time.TotalSeconds : Math.Min(start + 6, duration > start ? duration : start + 6);
        double progress = (seconds - start) / Math.Max(.01, end - start);
        if (line.CharTimes is { Count: > 0 } chars && chars.Count == line.Text.Length)
        {
            int index = 0;
            while (index < chars.Count && chars[index].TotalSeconds <= seconds) index++;
            int first = index - 1;
            while (first > 0 && chars[first - 1] == chars[first]) first--;
            if (first < 0) progress = 0;
            else
            {
                double at = chars[first].TotalSeconds;
                double until = index == chars.Count ? Math.Max(at + .12, end) : chars[index].TotalSeconds;
                progress = (first + (index - first) * Math.Clamp((seconds - at) / Math.Max(.01, until - at), 0, 1)) / chars.Count;
            }
        }
        return new(line.Text, sub, third, mode == "line" ? 1 : mode == "static" ? 0 : Math.Clamp(progress, 0, 1));
    }
}
