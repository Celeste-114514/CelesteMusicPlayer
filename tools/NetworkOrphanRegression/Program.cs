using CelesteMusicPlayer;

static void Check(bool condition, string message) { if (!condition) throw new Exception(message); }

string root = Path.Combine(Path.GetTempPath(), "celeste-orphan-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(root);
AppSettingsStore.Root = root;
NetworkLibraryStore.DbPathOverride = Path.Combine(root, "network-library.db");

string localAudio = Path.Combine(root, "local-cue-source.flac");
File.WriteAllBytes(localAudio, new byte[64]);

try
{
    NetworkLibraryStore.SaveSource(new NetworkSource { Id = "s1", Name = "活来源" });

    NetworkLibraryStore.Put(new[]
    {
        new NetworkTrack { Id = "t-good", SourceId = "s1", Indexed = true, Entry = new NetworkEntry { Path = "/a.flac", Name = "a.flac" } },
        new NetworkTrack { Id = "t-ghost-source", SourceId = "deleted-source", Indexed = true, Entry = new NetworkEntry { Path = "/x.flac", Name = "x.flac" } },
        new NetworkTrack { Id = "t-nopath", SourceId = "s1", Pinned = true, Entry = new NetworkEntry { Name = "nopath.flac" } },
        new NetworkTrack { Id = "cue-local-ok", SourceId = "", Pinned = true, Cue = true, LocalPath = localAudio, Entry = new NetworkEntry { Name = "local-cue-source.flac" } },
        new NetworkTrack { Id = "cue-ghost", SourceId = "", Pinned = true, Cue = true, LocalPath = Path.Combine(root, "已删除.flac"), Entry = new NetworkEntry { Name = "已删除.flac" } },
        new NetworkTrack { Id = "cue-empty", SourceId = "", Cue = true, Entry = new NetworkEntry { Name = "empty.flac" } },
    });

    var all = NetworkLibraryStore.Tracks();
    Check(all.Length == 2, $"应只剩 2 条有效记录，实际 {all.Length}");
    Check(all.Any(t => t.Id == "t-good"), "有效网络曲目被误删");
    Check(all.Any(t => t.Id == "cue-local-ok"), "磁盘上仍存在的本地 CUE 引用被误删");
    Check(NetworkLibraryStore.Track("t-ghost-source") == null, "来源已删除的幽灵行未从库中清理");
    Check(NetworkLibraryStore.Track("t-nopath") == null, "无法定位路径的幽灵行未从库中清理");
    Check(NetworkLibraryStore.Track("cue-ghost") == null, "本地文件已消失的 CUE 幽灵行未从库中清理");
    Check(NetworkLibraryStore.Track("cue-empty") == null, "空 LocalPath 的 CUE 幽灵行未从库中清理");

    var bySource = NetworkLibraryStore.Tracks("s1");
    Check(bySource.Length == 1 && bySource[0].Id == "t-good", "按来源过滤结果不正确");

    // 再读一遍：清理必须是持久的，且不会误伤有效行。
    var again = NetworkLibraryStore.Tracks();
    Check(again.Length == 2, "二次加载结果不稳定");

    // 来源被删除后，其曲目在下一次加载时同样成为孤儿。
    File.Delete(localAudio);
    var afterDelete = NetworkLibraryStore.Tracks();
    Check(afterDelete.Length == 1 && afterDelete[0].Id == "t-good", "本地音频删除后 CUE 引用应被清理");

    Console.WriteLine("NetworkOrphanRegression: PASS");
}
finally
{
    NetworkLibraryStore.DbPathOverride = null;
    try { Directory.Delete(root, true); } catch { }
}

namespace CelesteMusicPlayer
{
    internal static class AppSettingsStore
    {
        internal static string Root = "";
        internal static string GetConfigDirectory() => Root;
        internal static AppSettingsState Load() => new();
    }
    internal sealed class AppSettingsState { }
    internal sealed class WebDavLocation
    {
        public bool IsConfigured => false;
        public string LibraryName = "", Url = "", User = "", Password = "", ProxyMode = "System", ProxyHost = "";
        public int ProxyPort = 7890;
        public static WebDavLocation FromSettings(AppSettingsState s) => new();
    }
    internal static class StartupLog
    {
        internal static void Write(string text) => Console.WriteLine(text);
        internal static void WriteException(string name, Exception ex) => Console.Error.WriteLine(name + ": " + ex.Message);
    }
}
