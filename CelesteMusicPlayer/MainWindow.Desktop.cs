using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text.Json;

namespace CelesteMusicPlayer;

public sealed partial class MainWindow
{
    private MaterialPlayerDeck? _quickDeck, _miniDeck;
    private MaterialLyricsOverlay? _materialLyrics;
    private DesktopLyricPreferences? _captionSettings;
    private DesktopLyricPreferences CaptionPrefs => _captionSettings ??= new();

    internal bool LyricsLocked => _materialLyrics?.IsLocked ?? _desktopLyricsWindow?.IsLocked == true;

    internal void UnlockDesktopLyrics()
    {
        if (_materialLyrics != null)
        {
            if (AppSettingsStore.Load().DesktopLyricClickThrough)
            {
                AppSettingsStore.Update(s => s.DesktopLyricClickThrough = false);
                _materialLyrics.ApplySettings(AppSettingsStore.Load());
            }
            _materialLyrics.SetLocked(false);
        }
        _desktopLyricsWindow?.SetLocked(false);
    }

    internal void ToggleTrayMini()
    {
        if (IsPipeBridgeHeadless && _miniDeck != null) _miniDeck.Close();
        else ShowMiniPlayerWindow();
    }

    private void OpenDesktopPlayer(bool quick)
    {
        var deck = quick ? _quickDeck : _miniDeck;
        if (deck == null || deck.IsDisposed)
        {
            deck = new MaterialPlayerDeck(this, quick);
            if (quick) _quickDeck = deck;
            else _miniDeck = deck;
            deck.FormClosed += (_, _) =>
            {
                if (quick) _quickDeck = null;
                else _miniDeck = null;
            };
            deck.Show();
        }
        if (deck.WindowState == System.Windows.Forms.FormWindowState.Minimized)
            deck.WindowState = System.Windows.Forms.FormWindowState.Normal;
        deck.Activate();
    }

    private void SetMaterialLyrics(bool enabled)
    {
        if (enabled)
        {
            _materialLyrics ??= new MaterialLyricsOverlay(this, CaptionPrefs);
            _materialLyrics.Show();
        }
        else
        {
            _materialLyrics?.Dispose();
            _materialLyrics = null;
        }
    }

    private void ApplyDesktopSettings(AppSettingsState state, string[] ids)
    {
        if (_miniDeck != null && ids.Contains("MiniPlayerAlwaysOnTop"))
            _miniDeck.TopMost = state.MiniPlayerAlwaysOnTop;
        if (ids.Any(id => id.StartsWith("DesktopLyric", StringComparison.Ordinal) || id == "LyricOffsetMs"))
            _materialLyrics?.ApplySettings(state);
    }

    internal void ToggleDesktopTheme() => _pipeBridge?.PushEvent("ui.toggleTheme");

    internal void ShowLyricsOptions() => ShowWebPage("desktopLyrics");

    private string? _localLyricsId;
    private List<LyricLine>? _localLyrics;
    internal IReadOnlyList<LyricLine> DesktopLines(string id) =>
        id == _localLyricsId && _localLyrics != null ? _localLyrics :
        _lyricsLoadedPath == _nowPlayingPath ? _lyricLines : Array.Empty<LyricLine>();

    private object HandleDesktopCommand(JsonElement msg)
    {
        string? action = msg.GetProperty("action").GetString();
        switch (action)
        {
            case "theme":
                DesktopMaterial.Current = DesktopMaterial.ReadFromMessage(msg);
                _quickDeck?.ApplyTheme();
                _miniDeck?.ApplyTheme();
                _materialLyrics?.RefreshLayout();
                break;
            case "showMini": ShowMiniPlayerWindow(); break;
            case "showScattered": ShowScatteredWindow(); break;
            case "toggleLyrics": ToggleDesktopLyricsPublic(); break;
            case "unlockLyrics": UnlockDesktopLyrics(); break;
            case "lyricState": break;
            case "position": _materialLyrics?.PositionAt(msg.GetProperty("slot").GetInt32()); break;
            case "lyricOptions":
                CaptionPrefs.Change(msg, CapturePlaybackState().trackId);
                _materialLyrics?.RefreshLayout();
                break;
            case "editor":
            {
                var live = CapturePlaybackState();
                if (live.trackId.Length == 0 || msg.GetProperty("trackId").GetString() != live.trackId)
                    throw new InvalidOperationException("当前歌曲已变化，请重新打开编辑器。");
                double shift = (AppSettingsStore.Load().LyricOffsetMs + CaptionPrefs.Offset(live.trackId)) / 1000d;
                switch (msg.GetProperty("operation").GetString())
                {
                    case "read": return new { text = DesktopLyricFrame.ToLrc(DesktopLines(live.trackId)) };
                    case "time": return new { seconds = Math.Max(0, live.position - shift) };
                    case "play": ExecutePlaybackCommand("togglePlay"); break;
                    case "seek":
                        double seconds = msg.GetProperty("seconds").GetDouble();
                        if (!double.IsFinite(seconds)) throw new ArgumentException("无效时间");
                        SeekSourceSeconds(Math.Clamp(seconds + shift, 0, live.duration));
                        break;
                    default: throw new ArgumentException("无效的校准操作");
                }
                return new { accepted = true };
            }
            case "useLrc":
                string id = CapturePlaybackState().trackId;
                if (id.Length == 0 || msg.GetProperty("trackId").GetString() != id)
                    throw new InvalidOperationException("请先选择歌曲，切歌后请重新打开歌词设置。");
                string text = msg.GetProperty("text").GetString() ?? "";
                if (text.Length > 256000) throw new ArgumentException("歌词过长");
                var lines = text.Length == 0 ? null : LyricsLoader.ParseLrc(text);
                if (lines?.Count == 0) throw new ArgumentException("未找到有效时间戳，例如 [00:03.50]歌词");
                if (lines != null)
                {
                    var readings = DesktopLines(id).Where(l => !string.IsNullOrEmpty(l.Romanization))
                        .ToLookup(l => l.Text, l => l.Romanization);
                    foreach (var line in lines) line.Romanization = readings[line.Text].FirstOrDefault();
                }
                _localLyricsId = id;
                _localLyrics = lines;
                break;
            default: throw new ArgumentException("未知桌面操作");
        }
        if (action is "theme" or "showMini" or "showScattered") return new { accepted = true };
        var state = CapturePlaybackState();
        return new { state.trackId, state.title, state.desktopLyrics, state.desktopLyricsLocked,
            offset = CaptionPrefs.Offset(state.trackId), CaptionPrefs.Highlight, CaptionPrefs.Secondary,
            CaptionPrefs.Bold, CaptionPrefs.Topmost, CaptionPrefs.HideFullscreen, CaptionPrefs.Monitor,
            screens = System.Windows.Forms.Screen.AllScreens.Length,
            custom = state.trackId == _localLyricsId && _localLyrics != null };
    }
}

// Keep per-song offsets separate from the global lyric offset and detached from library writes.
internal sealed class DesktopLyricPreferences
{
    private static readonly string FileName = Path.Combine(Environment.GetFolderPath(
        Environment.SpecialFolder.LocalApplicationData), "CelesteMusicPlayer", "desktop-captions.json");
    public string Highlight { get; private set; } = "word";
    public string Secondary { get; private set; } = "translation";
    public bool Bold { get; private set; } = true;
    public bool Topmost { get; private set; } = true;
    public bool HideFullscreen { get; private set; } = true;
    public int Monitor { get; private set; } = -1;
    private Dictionary<string, int> _offsets = new();
    internal int Offset(string track) => _offsets.GetValueOrDefault(track);

    internal DesktopLyricPreferences()
    {
        try
        {
            if (!File.Exists(FileName)) return;
            using var doc = JsonDocument.Parse(File.ReadAllText(FileName));
            var e = doc.RootElement;
            Read(e);
            _offsets = e.GetProperty("offsets").Deserialize<Dictionary<string,int>>() ?? new();
        }
        catch (Exception ex) { StartupLog.WriteException("DesktopLyrics.Load", ex); }
    }

    private void Read(JsonElement msg)
    {
        if (msg.TryGetProperty("Highlight", out var h) && h.GetString() is "word" or "line" or "static") Highlight = h.GetString()!;
        if (msg.TryGetProperty("Secondary", out var s) && s.GetString() is "translation" or "roman" or "next" or "previous" or "none") Secondary = s.GetString()!;
        if (msg.TryGetProperty("Bold", out var b)) Bold = b.GetBoolean();
        if (msg.TryGetProperty("Topmost", out var t)) Topmost = t.GetBoolean();
        if (msg.TryGetProperty("HideFullscreen", out var f)) HideFullscreen = f.GetBoolean();
        if (msg.TryGetProperty("Monitor", out var m)) Monitor = Math.Clamp(m.GetInt32(), -1, 32);
    }

    internal void Change(JsonElement msg, string track)
    {
        Read(msg);
        if (msg.TryGetProperty("offset", out var o))
        {
            if (msg.GetProperty("trackId").GetString() != track || track.Length == 0)
                throw new ArgumentException("请确认当前歌曲后重试。");
            SetOffset(track, o.GetInt32());
        }
        else Save();
    }

    internal void SetOffset(string track, int value)
    {
        if (track.Length == 0) return;
        if (value == 0) _offsets.Remove(track);
        else _offsets[track] = Math.Clamp(value, -10000, 10000);
        Save();
    }

    private void Save()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FileName)!);
        File.WriteAllText(FileName + ".tmp", JsonSerializer.Serialize(new { Highlight, Secondary, Bold, Topmost, HideFullscreen, Monitor, offsets = _offsets }));
        File.Move(FileName + ".tmp", FileName, true);
    }
}
