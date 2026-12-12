using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;
using CelesteMusicPlayer;
using Xunit;

namespace TagEditTests;

public class WebTagReadTests
{
    [Fact]
    public async Task ListIndexPersistsAndRejectsAnEditedFilesOldEntry()
    {
        string path = await Fixtures.CopyForTestAsync(await Fixtures.FileNameForAsync(".flac", 1));
        string db = Path.ChangeExtension(path, ".db");
        LibraryDb.TestDbOverride = db;
        LibraryDb.ResetMigratedForTest();
        try
        {
            var first = WebTagFileService.ReadIndexedList(new[] { path, path });
            Assert.Single(first);
            Assert.True(first[path].Fields.Rate > 0);
            Assert.True(WebTagFileService.TryReadStamp(path, out var stamp));
            var stamps = new Dictionary<string, LibraryDb.TagFileStamp>(StringComparer.OrdinalIgnoreCase)
                { [path] = stamp };
            Assert.Equal(first[path].Fields, LibraryDb.LoadTagListIndex(stamps)[path]);

            TagEditModel model = TagEditorService.ReadTagRaw(path);
            model.Comment = "更新后的注释";
            model.Dirty.Add(TagField.Comment);
            Assert.True(TagEditorService.SaveTag(path, model));
            File.SetLastWriteTimeUtc(path, new DateTime(stamp.MtimeUtc, DateTimeKind.Utc).AddSeconds(5));
            Assert.True(WebTagFileService.TryReadStamp(path, out var editedStamp));
            stamps[path] = editedStamp;
            Assert.Empty(LibraryDb.LoadTagListIndex(stamps));
            Assert.Equal("更新后的注释", WebTagFileService.ReadIndexedList(new[] { path })[path].Fields.Comment);
        }
        finally
        {
            LibraryDb.TestDbOverride = null;
            LibraryDb.ResetMigratedForTest();
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            foreach (string file in new[] { path, db, db + "-shm", db + "-wal" }) File.Delete(file);
        }
    }

    [Fact]
    public async Task EditorReadPreservesTagsAudioPropertiesAndOptionalCover()
    {
        var manifest = await Fixtures.GetManifestAsync();
        string directory = await Fixtures.GetSourceDirAsync();
        foreach (var fixture in manifest.Files.Where(f => f.Profile is 1 or 4))
        {
            string path = Path.Combine(directory, fixture.File);
            var baseline = TagEditorService.ReadTag(path);
            byte[]? cover = TagEditorService.ReadCoverBytes(path);

            var row = JsonSerializer.SerializeToElement(WebTagFileService.ReadOne("sample", path, true));
            Assert.True(row.GetProperty("ok").GetBoolean(), fixture.File);
            Assert.Equal(baseline.Title, row.GetProperty("title").GetString());
            Assert.Equal(baseline.Artist, row.GetProperty("artist").GetString());
            Assert.Equal(baseline.Album, row.GetProperty("album").GetString());
            Assert.Equal(baseline.SyncedLyrics, row.GetProperty("syncedLyrics").GetString());
            string encoded = row.GetProperty("cover").GetString()!;
            if (cover is { Length: > 0 })
                Assert.Equal(cover, Convert.FromBase64String(encoded.Split(',', 2)[1]));
            else
                Assert.Empty(encoded);

            if (fixture.Format != ".tta")
            {
                using var audio = TagLib.File.Create(path);
                int bits = audio.Properties.BitsPerSample;
                Assert.Equal(bits > 0 ? $"{bits} bit" : "", row.GetProperty("bitDepth").GetString());
            }
            var withoutCover = JsonSerializer.SerializeToElement(WebTagFileService.ReadOne("sample", path, false));
            Assert.Empty(withoutCover.GetProperty("cover").GetString()!);
        }
    }
}
