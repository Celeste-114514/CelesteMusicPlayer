using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using CelesteMusicPlayer;
using Xunit;

namespace TagEditTests;

// SettingsPathOverride is shared by all tests in this process.
[CollectionDefinition("Library restore", DisableParallelization = true)]
public class LibraryRestoreCollection { }

[Collection("Library restore")]
public class LibraryRestoreTests : IDisposable
{
    private readonly string _root = Directory.CreateTempSubdirectory("celeste-restore-").FullName;
    private readonly string? _previousPath = AppSettingsStore.SettingsPathOverride;

    public LibraryRestoreTests()
    {
        AppSettingsStore.SettingsPathOverride = Path.Combine(_root, "settings.json");
        AppSettingsStore.Save(new AppSettingsState
        {
            DsdCachePath = Path.Combine(_root, "dsd"),
            WebDavCacheDir = Path.Combine(_root, "network"),
            AutoApplyCueOnScan = true
        });
    }

    [Fact]
    public void CacheExclusionsKeepQueueAndLibraryRulesSeparate()
    {
        string dsd = Path.Combine(_root, "DSD", "file.wav");
        string remote = Path.Combine(_root, "network", "album", "file.flac");
        Assert.True(LibraryPathGuard.IsInternalCacheFile(dsd));
        Assert.True(LibraryPathGuard.IsLibraryExcludedFile(dsd));
        Assert.True(LibraryPathGuard.IsWebDavCacheFile(remote));
        Assert.True(LibraryPathGuard.IsLibraryExcludedFile(remote));
        Assert.False(LibraryPathGuard.IsInternalCacheFile(remote));
        Assert.True(LibraryPathGuard.IsInternalCacheFile(Path.Combine(_root, "song.DOP24.WAV")));
        Assert.False(LibraryPathGuard.IsLibraryExcludedFile(Path.Combine(_root, "network-live", "file.flac")));
        Assert.False(LibraryPathGuard.IsLibraryExcludedFile(Path.Combine(_root, "dsd", "..", "file.wav")));
        Assert.True(LibraryPathGuard.IsInternalCacheDir(Path.Combine(_root, "network") + "\\"));
    }

    [Fact]
    public void ChangingCacheFoldersRefreshesBothExclusions()
    {
        string oldPath = Path.Combine(_root, "network", "song.wav");
        string newPath = Path.Combine(_root, "new", "song.wav");
        Assert.True(LibraryPathGuard.IsLibraryExcludedFile(oldPath));
        AppSettingsStore.Update(s =>
        {
            s.WebDavCacheDir = Path.Combine(_root, "new");
            s.DsdCachePath = Path.Combine(_root, "new-dsd");
        });
        Assert.False(LibraryPathGuard.IsLibraryExcludedFile(oldPath));
        Assert.True(LibraryPathGuard.IsWebDavCacheFile(newPath));
        Assert.True(LibraryPathGuard.IsInternalCacheFile(Path.Combine(_root, "new-dsd", "music.wav")));
        Assert.False(LibraryPathGuard.IsInternalCacheDir(Path.Combine(_root, "dsd")));
    }

    [Fact]
    public async Task BackgroundCueExpansionPreservesTrackOrderAndDuration()
    {
        string audio = Path.Combine(_root, "album.wav");
        File.WriteAllBytes(audio, []);
        File.WriteAllText(Path.ChangeExtension(audio, ".cue"), """
            FILE "album.wav" WAVE
              TRACK 01 AUDIO
                TITLE "First"
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                TITLE "Second"
                INDEX 01 01:00:00
            """);
        var items = new List<PlaylistItem> { new() { FilePath = audio, Duration = TimeSpan.FromSeconds(90) } };
        var expanded = await Task.Run(() => CueTrackExpansion.Expand(items));
        Assert.Equal(2, expanded.Count);
        Assert.Equal("First", expanded[0].Title);
        Assert.Equal(TimeSpan.FromSeconds(60), expanded[0].Duration);
        Assert.Equal("Second", expanded[1].Title);
        Assert.Equal(60, expanded[1].StartTimeSeconds);
        Assert.Equal(TimeSpan.FromSeconds(30), expanded[1].Duration);
        AppSettingsStore.Update(s => s.AutoApplyCueOnScan = false);
        Assert.Same(items, await Task.Run(() => CueTrackExpansion.Expand(items)));
    }

    public void Dispose()
    {
        // Invalidate the cached roots before switching back to the original settings file.
        AppSettingsStore.Save(new AppSettingsState());
        AppSettingsStore.SettingsPathOverride = _previousPath;
        Directory.Delete(_root, recursive: true);
    }
}
