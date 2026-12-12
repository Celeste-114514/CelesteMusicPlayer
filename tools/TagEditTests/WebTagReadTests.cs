using System;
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
