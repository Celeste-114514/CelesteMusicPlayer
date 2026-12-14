using System;
using System.Collections.Generic;
using System.Threading.Tasks;

namespace CelesteMusicPlayer;

internal sealed record LyricLine(TimeSpan Time, string Text, bool IsTranslation=false, string? Romanization=null, TimeSpan[]? Times=null)
{
    public IReadOnlyList<TimeSpan>? CharTimes=>Times;
}
internal static class TestLines
{
    internal static LyricLine[] Lines = [
        new(TimeSpan.FromSeconds(86),"星光",false,"Xing guang",[TimeSpan.FromSeconds(86),TimeSpan.FromSeconds(90)]),
        new(TimeSpan.FromSeconds(86),"Starlight",true),
        new(TimeSpan.FromSeconds(94),"海里")
    ];
}
internal static class QuickStartupIntent { public static string[] Extensions=[".flac"]; }
internal static class HiFiOutputBackend { public static Microsoft.UI.Dispatching.DispatcherQueue? UiDispatcherQueue; }
internal static class QuickPlayerCoordinator { public static QuickPlaybackSession? DesktopSession; }
internal sealed class QuickPlaybackSession : IDisposable
{
    public QuickPlaybackSession(Action<Action> dispatch) {}
    public Action? BeforePlay;
    public QuickPlaybackSession Engine=>this;
    public TimeSpan Duration=>Queue[0].Duration;
    public TimeSpan Position=>TimeSpan.FromSeconds(86);
    public bool IsPlaying=>false;
    public bool Busy=>false;
    public string Error=>"";
    public string Order="list";
    public int Index=>0;
    public double Volume=>65;
    public PlaylistItem Current=>Queue[0];
    public List<PlaylistItem> Queue=[new(), new(){Title="夜色回声",Artist="林澈"},new(){Title="月光来信",Artist="鹿与海"}];
    public Task AddAsync(string[] paths,bool replace,bool play)=>Task.CompletedTask;
    public Task PlayAsync(int index)=>Task.CompletedTask;
    public Task ToggleAsync()=>Task.CompletedTask;
    public Task StepAsync(int step)=>Task.CompletedTask;
    public void SetVolume(double volume){}
    public void Seek(TimeSpan time){}
    public void Stop(){}
    public void RemoveAt(int index){ if (index >= 0 && index < Queue.Count) Queue.RemoveAt(index); }
    public void ClearQueue(){ Queue.Clear(); }
    public void Dispose(){}
}
internal sealed class DesktopLyricPreferences
{
    public int Monitor=-1;
    public bool Topmost=false,HideFullscreen=false,Bold=true;
    public string Highlight="word",Secondary="translation";
    public int Offset(string id)=>0;
    public void SetOffset(string id,int value){}
}
internal static class AppSettingsStore
{
    public static AppSettingsState Load()=>new();
    public static void Update(Action<AppSettingsState> work)=>work(new());
}
internal sealed class AppSettingsState
{
    public bool MiniPlayerAlwaysOnTop=true, DesktopLyricClickThrough=false, DesktopLyricLockOnStart=false, DesktopLyricHideWhenPaused=false,
        DesktopLyricHideWithoutLyric=false, DesktopLyricHideTranslation=false, DesktopLyricShowRomanization=true,
        DesktopLyricShowUnlockWhenLocked=true, DesktopLyricShowBackgroundBar=false;
    public int DesktopLyricScale=100, DesktopLyricOpacity=100, DesktopLyricPosX=int.MinValue,DesktopLyricPosY=int.MinValue,
        DesktopLyricVisibleLines=3, DesktopLyricShadowStrength=1, LyricOffsetMs=0;
    public double DesktopLyricFontSize=34, DesktopLyricSecondaryFontSize=18, DesktopLyricLineSpacing=7, DesktopLyricOutlineWidth=1;
    public string DesktopLyricDirection="Horizontal", DesktopLyricFontFile="",DesktopLyricFontFamily="Microsoft YaHei UI",
        DesktopLyricAlign="Center",DesktopLyricPlayedColor="#88ACFF", DesktopLyricUnplayedColor="#ffffff",DesktopLyricBackgroundColor="#66000000",
        DesktopLyricGradientStart="#98CFFF",DesktopLyricGradientEnd="#EBAAFF",DesktopLyricOutlineColor="#000000",DesktopLyricColorMode="Gradient";
}
