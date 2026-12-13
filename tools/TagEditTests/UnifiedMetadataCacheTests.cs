using System;
using System.IO;
using System.Threading.Tasks;
using CelesteMusicPlayer;
using Xunit;

namespace TagEditTests;

public class UnifiedMetadataCacheTests
{
    [Fact]
    public async Task SingleOpenCachesAudioSpecsAndReplayGainAcrossMemoryAndSqliteAndInvalidatesOnChange()
    {
        string tempFlac = await Fixtures.CopyForTestAsync(await Fixtures.FileNameForAsync(".flac", 1));
        try
        {
            // 先写入 ReplayGain 标签
            using (var tf = TagLib.File.Create(tempFlac))
            {
                var xiph = (TagLib.Ogg.XiphComment)tf.GetTag(TagLib.TagTypes.Xiph, true);
                xiph.SetField("REPLAYGAIN_TRACK_GAIN", "-7.50 dB");
                xiph.SetField("REPLAYGAIN_ALBUM_GAIN", "-5.25 dB");
                xiph.SetField("REPLAYGAIN_TRACK_PEAK", "0.875");
                tf.Save();
            }

            UnifiedMetadataCache.Invalidate(tempFlac);
            long readsBefore = UnifiedMetadataCache.DiskReadCount;

            // 1) 首次读取：只开盘一次，同时拿到音质参数与 ReplayGain
            AudioMetadataSnapshot? snap1 = UnifiedMetadataCache.GetOrRead(tempFlac);
            Assert.NotNull(snap1);
            Assert.Equal(readsBefore + 1, UnifiedMetadataCache.DiskReadCount);
            Assert.True(snap1!.SampleRate > 0);
            Assert.True(snap1.Channels > 0);
            Assert.Equal("flac", snap1.Codec);
            Assert.True(snap1.HasReplayGain);
            Assert.Equal(-7.50, snap1.TrackGainDb, 2);
            Assert.Equal(-5.25, snap1.AlbumGainDb, 2);
            Assert.Equal(0.875, snap1.Peak, 3);

            // 2) ReplayGainReader 二次读取：直接命中内存缓存，0 次新增磁盘读取
            var rg = ReplayGainReader.ReadForAudio(tempFlac);
            Assert.NotNull(rg);
            Assert.Equal(-7.50, rg!.Value.TrackGainDb, 2);
            Assert.Equal(readsBefore + 1, UnifiedMetadataCache.DiskReadCount);

            // 3) 清空内存模拟重启：直接命中 SQLite 持久索引，0 次新增磁盘读取
            UnifiedMetadataCache.ClearMemoryCache();
            AudioMetadataSnapshot? snap2 = UnifiedMetadataCache.GetOrRead(tempFlac);
            Assert.NotNull(snap2);
            Assert.Equal(readsBefore + 1, UnifiedMetadataCache.DiskReadCount);
            Assert.Equal(-7.50, snap2!.TrackGainDb, 2);
            Assert.Equal(snap1.SampleRate, snap2.SampleRate);

            // 4) 批量查询命中
            var batch = UnifiedMetadataCache.GetCachedBatch([tempFlac]);
            Assert.True(batch.ContainsKey(tempFlac));
            Assert.Equal(-5.25, batch[tempFlac].AlbumGainDb, 2);

            // 5) 修改文件标签（大小/修改时间变化）：缓存自动失效并重读新值
            using (var tf = TagLib.File.Create(tempFlac))
            {
                var xiph = (TagLib.Ogg.XiphComment)tf.GetTag(TagLib.TagTypes.Xiph, true);
                xiph.SetField("REPLAYGAIN_TRACK_GAIN", "-3.10 dB");
                tf.Save();
            }
            // 确保时间戳至少前进 2 秒，避免低精度文件系统同 tick
            File.SetLastWriteTimeUtc(tempFlac, File.GetLastWriteTimeUtc(tempFlac).AddSeconds(2));

            AudioMetadataSnapshot? snap3 = UnifiedMetadataCache.GetOrRead(tempFlac);
            Assert.NotNull(snap3);
            Assert.Equal(readsBefore + 2, UnifiedMetadataCache.DiskReadCount);
            Assert.Equal(-3.10, snap3!.TrackGainDb, 2);
        }
        finally
        {
            UnifiedMetadataCache.Invalidate(tempFlac);
            try { if (File.Exists(tempFlac)) File.Delete(tempFlac); } catch { }
        }
    }
}
