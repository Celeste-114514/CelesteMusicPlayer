using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.IO;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 统一音频元数据快照（P2：与界面完全解耦，供起播引擎、音质徽标与未来任意前端桥接直接消费）。
    /// 以 (MtimeUtcTicks, FileSize) 作为失效键：文件被修改或重打标签后自动重读。
    /// </summary>
    public sealed record AudioMetadataSnapshot(
        string FilePath,
        long MtimeUtcTicks,
        long FileSize,
        string Codec,
        int BitsPerSample,
        int SampleRate,
        int Channels,
        int BitrateKbps,
        long DurationMs,
        bool HasReplayGain,
        double TrackGainDb,
        double AlbumGainDb,
        double Peak)
    {
        public (double TrackGainDb, double AlbumGainDb, double Peak)? ReplayGain
            => HasReplayGain ? (TrackGainDb, AlbumGainDb, Peak) : null;
    }

    /// <summary>
    /// P2 统一音频元数据缓存：一首歌一次打开文件同时提取音频规格（编码、位深、采样率、声道、码率、时长）
    /// 与 ReplayGain（Xiph / ID3v2 / APE），双层缓存（内存 + SQLite audio_metadata_index）。
    /// </summary>
    public static class UnifiedMetadataCache
    {
        private static readonly ConcurrentDictionary<string, AudioMetadataSnapshot> MemoryCache =
            new(StringComparer.OrdinalIgnoreCase);

        private static long _diskReads;

        /// <summary>进程内实际触发磁盘 TagLib 读取的次数（用于诊断与测试验证缓存命中）。</summary>
        public static long DiskReadCount => System.Threading.Interlocked.Read(ref _diskReads);

        /// <summary>清空内存缓存（不影响 SQLite 持久索引，测试跨重启命中时使用）。</summary>
        public static void ClearMemoryCache() => MemoryCache.Clear();

        /// <summary>使单曲缓存失效（例如标签编辑器保存后调用）。</summary>
        public static void Invalidate(string filePath)
        {
            if (string.IsNullOrWhiteSpace(filePath)) return;
            MemoryCache.TryRemove(filePath, out _);
            LibraryDb.DeleteAudioMetadata(filePath);
        }

        /// <summary>
        /// 优先查内存与 SQLite 索引；未命中或文件修改时间/大小变化时，单次打开文件读全音频规格与 ReplayGain 并回写索引。
        /// </summary>
        public static AudioMetadataSnapshot? GetOrRead(string filePath)
        {
            if (string.IsNullOrWhiteSpace(filePath) || !TryGetStamp(filePath, out var stamp))
            {
                return null;
            }

            if (MemoryCache.TryGetValue(filePath, out var mem)
                && mem.MtimeUtcTicks == stamp.MtimeUtc
                && mem.FileSize == stamp.Size)
            {
                return mem;
            }

            AudioMetadataSnapshot? dbHit = LibraryDb.TryLoadAudioMetadata(filePath, stamp);
            if (dbHit != null)
            {
                MemoryCache[filePath] = dbHit;
                return dbHit;
            }

            AudioMetadataSnapshot? fresh = ReadFromDiskSingleOpen(filePath, stamp);
            if (fresh != null)
            {
                MemoryCache[filePath] = fresh;
                LibraryDb.UpsertAudioMetadata(fresh);
            }
            return fresh;
        }

        /// <summary>
        /// 批量查询已入库的音频规格与 ReplayGain（仅读内存/SQLite，不主动扫盘），供列表视图与外部前端桥接使用。
        /// </summary>
        public static Dictionary<string, AudioMetadataSnapshot> GetCachedBatch(IEnumerable<string> filePaths)
        {
            var results = new Dictionary<string, AudioMetadataSnapshot>(StringComparer.OrdinalIgnoreCase);
            var pending = new Dictionary<string, LibraryDb.TagFileStamp>(StringComparer.OrdinalIgnoreCase);
            foreach (string path in filePaths)
            {
                if (string.IsNullOrWhiteSpace(path) || results.ContainsKey(path) || pending.ContainsKey(path))
                    continue;
                if (!TryGetStamp(path, out var stamp))
                    continue;
                if (MemoryCache.TryGetValue(path, out var mem)
                    && mem.MtimeUtcTicks == stamp.MtimeUtc
                    && mem.FileSize == stamp.Size)
                {
                    results[path] = mem;
                }
                else
                {
                    pending[path] = stamp;
                }
            }

            if (pending.Count > 0)
            {
                foreach (var kv in LibraryDb.LoadAudioMetadataBatch(pending))
                {
                    MemoryCache[kv.Key] = kv.Value;
                    results[kv.Key] = kv.Value;
                }
            }

            return results;
        }

        /// <summary>
        /// 用 FFmpeg 补探到的精确编码器/位深/码率/声道丰富已有缓存并落盘（解决 m4a 等二义容器重复探测）。
        /// </summary>
        public static void UpdateAudioSpecs(string filePath, int sampleRate, int bitsPerSample, int bitrateKbps, int channels, string codec)
        {
            if (string.IsNullOrWhiteSpace(filePath) || !TryGetStamp(filePath, out var stamp))
                return;

            AudioMetadataSnapshot? existing = GetOrRead(filePath);
            if (existing == null)
            {
                existing = new AudioMetadataSnapshot(
                    filePath, stamp.MtimeUtc, stamp.Size,
                    codec ?? string.Empty, bitsPerSample, sampleRate, channels, bitrateKbps, 0,
                    false, 0, 0, 1.0);
            }
            else
            {
                existing = existing with
                {
                    MtimeUtcTicks = stamp.MtimeUtc,
                    FileSize = stamp.Size,
                    Codec = !string.IsNullOrWhiteSpace(codec) ? codec : existing.Codec,
                    BitsPerSample = bitsPerSample > 0 ? bitsPerSample : existing.BitsPerSample,
                    SampleRate = sampleRate > 0 ? sampleRate : existing.SampleRate,
                    Channels = channels > 0 ? channels : existing.Channels,
                    BitrateKbps = bitrateKbps > 0 ? bitrateKbps : existing.BitrateKbps
                };
            }

            MemoryCache[filePath] = existing;
            LibraryDb.UpsertAudioMetadata(existing);
        }

        private static bool TryGetStamp(string filePath, out LibraryDb.TagFileStamp stamp)
        {
            stamp = default;
            try
            {
                var info = new FileInfo(filePath);
                if (!info.Exists) return false;
                stamp = new LibraryDb.TagFileStamp(info.LastWriteTimeUtc.Ticks, info.Length);
                return true;
            }
            catch
            {
                return false;
            }
        }

        private static AudioMetadataSnapshot? ReadFromDiskSingleOpen(string path, LibraryDb.TagFileStamp stamp)
        {
            System.Threading.Interlocked.Increment(ref _diskReads);
            try
            {
                using TagLib.File tagFile = TagLib.File.Create(path);
                int sampleRate = 0, bits = 0, channels = 0, bitrate = 0;
                long durationMs = 0;
                string codec = string.Empty;

                var pr = tagFile.Properties;
                if (pr != null)
                {
                    sampleRate = pr.AudioSampleRate;
                    bits = pr.BitsPerSample;
                    channels = pr.AudioChannels;
                    bitrate = pr.AudioBitrate;
                    durationMs = (long)Math.Max(0, pr.Duration.TotalMilliseconds);
                    codec = InferCodec(path, pr);
                }

                // TagLib# 对 ALAC (.m4a) 常把 24-bit 返回成 0/16，且把 88.2k/96k/192kHz 返回成 1Hz 或 0。
                // 直接读 MP4 容器内的 24 字节 ALACSpecificConfig 原子（耗时 ~0.05ms），100% 拿到真实位深与采样率。
                if (IsM4aOrAlac(path, codec) && (bits <= 0 || sampleRate < 8000 || !string.Equals(codec, "alac", StringComparison.OrdinalIgnoreCase)))
                {
                    if (TryReadAlacSpecificConfig(path, out int alacBits, out int alacRate, out int alacCh, out int alacKbps))
                    {
                        codec = "alac";
                        bits = alacBits;
                        sampleRate = alacRate;
                        if (alacCh > 0) channels = alacCh;
                        if (bitrate <= 0 && alacKbps > 0) bitrate = alacKbps;
                    }
                }

                ExtractReplayGain(tagFile, out bool hasRg, out double trackGain, out double albumGain, out double peak);
                return new AudioMetadataSnapshot(
                    FilePath: path,
                    MtimeUtcTicks: stamp.MtimeUtc,
                    FileSize: stamp.Size,
                    Codec: codec,
                    BitsPerSample: bits,
                    SampleRate: sampleRate,
                    Channels: channels,
                    BitrateKbps: bitrate,
                    DurationMs: durationMs,
                    HasReplayGain: hasRg,
                    TrackGainDb: trackGain,
                    AlbumGainDb: albumGain,
                    Peak: peak);
            }
            catch
            {
                return null;
            }
        }

        internal static bool IsM4aOrAlac(string? path, string? codec)
        {
            if (string.Equals(codec, "alac", StringComparison.OrdinalIgnoreCase)) return true;
            string ext = Path.GetExtension(path ?? string.Empty);
            return ext.Equals(".m4a", StringComparison.OrdinalIgnoreCase)
                || ext.Equals(".mp4", StringComparison.OrdinalIgnoreCase);
        }

        /// <summary>
        /// 直接解析 MP4/M4A 头部 24 字节 ALACSpecificConfig 原子，获取 Apple Lossless 的真实位深与采样率。
        /// 仅读文件前 256KB，零进程开销（~0.05ms/首），彻底绕开 TagLib# 对 24-bit/96kHz ALAC 的读取缺陷。
        /// </summary>
        public static bool TryReadAlacSpecificConfig(string path, out int bits, out int sampleRate, out int channels, out int bitrateKbps)
        {
            bits = 0;
            sampleRate = 0;
            channels = 0;
            bitrateKbps = 0;
            try
            {
                if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return false;
                using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
                int toRead = (int)Math.Min(fs.Length, 262144);
                if (toRead < 32) return false;
                byte[] buf = new byte[toRead];
                int read = fs.Read(buf, 0, toRead);
                for (int i = 0; i <= read - 32; i++)
                {
                    if (buf[i] != (byte)'a' || buf[i + 1] != (byte)'l' || buf[i + 2] != (byte)'a' || buf[i + 3] != (byte)'c')
                        continue;
                    foreach (int off in new[] { 8, 4 })
                    {
                        int p = i + off;
                        if (p + 24 > read) continue;
                        uint frameLen = ReadU32BE(buf, p);
                        byte compat = buf[p + 4];
                        byte bitDepth = buf[p + 5];
                        byte ch = buf[p + 9];
                        uint avgBitRate = ReadU32BE(buf, p + 16);
                        uint sr = ReadU32BE(buf, p + 20);
                        if (compat == 0 &&
                            (bitDepth == 16 || bitDepth == 24 || bitDepth == 32) &&
                            ch is >= 1 and <= 8 &&
                            sr is >= 8000 and <= 768000 &&
                            frameLen is >= 256 and <= 65536)
                        {
                            bits = bitDepth;
                            sampleRate = (int)sr;
                            channels = ch;
                            bitrateKbps = (int)(avgBitRate / 1000);
                            return true;
                        }
                    }
                }
            }
            catch { }
            return false;
        }

        private static uint ReadU32BE(byte[] b, int offset) =>
            ((uint)b[offset] << 24) | ((uint)b[offset + 1] << 16) | ((uint)b[offset + 2] << 8) | b[offset + 3];

        private static string InferCodec(string path, TagLib.Properties pr)
        {
            try
            {
                foreach (var c in pr.Codecs)
                {
                    if (c is TagLib.IAudioCodec ac && !string.IsNullOrWhiteSpace(ac.Description))
                    {
                        string d = ac.Description.ToLowerInvariant();
                        if (d.Contains("flac")) return "flac";
                        if (d.Contains("alac") || d.Contains("apple lossless")) return "alac";
                        if (d.Contains("aac") || d.Contains("mpeg-4 audio")) return "aac";
                        if (d.Contains("mp3") || d.Contains("mpeg version 1 audio, layer 3")) return "mp3";
                        if (d.Contains("opus")) return "opus";
                        if (d.Contains("vorbis")) return "vorbis";
                        if (d.Contains("wavpack")) return "wavpack";
                        if (d.Contains("monkey")) return "ape";
                        if (d.Contains("pcm")) return "pcm";
                    }
                }
            }
            catch { }

            string ext = (Path.GetExtension(path)?.TrimStart('.') ?? string.Empty).ToLowerInvariant();
            return ext is "flac" or "mp3" or "wav" or "aiff" or "aif" or "ape" or "wv" or "tta" or "opus" or "ogg" or "dsf" or "dff"
                ? ext
                : string.Empty;
        }

        private static void ExtractReplayGain(TagLib.File tagFile, out bool any, out double trackGain, out double albumGain, out double peak)
        {
            trackGain = 0;
            albumGain = 0;
            peak = 1.0;
            any = false;

            try
            {
                if (tagFile.GetTag(TagLib.TagTypes.Xiph) is TagLib.Ogg.XiphComment x)
                {
                    if (ParseDb(x.GetFirstField("REPLAYGAIN_TRACK_GAIN"), out double tg)) { trackGain = tg; any = true; }
                    if (ParseDb(x.GetFirstField("REPLAYGAIN_ALBUM_GAIN"), out double ag)) { albumGain = ag; any = true; }
                    if (ParsePeak(x.GetFirstField("REPLAYGAIN_TRACK_PEAK"), out double p)) peak = p;
                }
            }
            catch (Exception caught) { StartupLog.WriteException("UnifiedMetadataCache.Xiph", caught); }

            try
            {
                if (tagFile.GetTag(TagLib.TagTypes.Id3v2) is TagLib.Id3v2.Tag id)
                {
                    foreach (var f in id.GetFrames<TagLib.Id3v2.UserTextInformationFrame>())
                    {
                        string desc = f.Description ?? string.Empty;
                        string val = f.Text?.Length > 0 ? f.Text[0] : string.Empty;
                        if (desc.Equals("REPLAYGAIN_TRACK_GAIN", StringComparison.OrdinalIgnoreCase)) { if (ParseDb(val, out double tg)) { trackGain = tg; any = true; } }
                        else if (desc.Equals("REPLAYGAIN_ALBUM_GAIN", StringComparison.OrdinalIgnoreCase)) { if (ParseDb(val, out double ag)) { albumGain = ag; any = true; } }
                        else if (desc.Equals("REPLAYGAIN_TRACK_PEAK", StringComparison.OrdinalIgnoreCase)) { if (ParsePeak(val, out double p)) peak = p; }
                    }
                }
            }
            catch (Exception caught) { StartupLog.WriteException("UnifiedMetadataCache.Id3v2", caught); }

            try
            {
                if (tagFile.GetTag(TagLib.TagTypes.Ape) is TagLib.Ape.Tag ape)
                {
                    var itemTg = ape.GetItem("REPLAYGAIN_TRACK_GAIN");
                    if (itemTg != null && ParseDb(itemTg.ToString(), out double tg)) { trackGain = tg; any = true; }
                    var itemAg = ape.GetItem("REPLAYGAIN_ALBUM_GAIN");
                    if (itemAg != null && ParseDb(itemAg.ToString(), out double ag)) { albumGain = ag; any = true; }
                    var itemPk = ape.GetItem("REPLAYGAIN_TRACK_PEAK");
                    if (itemPk != null && ParsePeak(itemPk.ToString(), out double p)) peak = p;
                }
            }
            catch (Exception caught) { StartupLog.WriteException("UnifiedMetadataCache.Ape", caught); }
        }

        private static bool ParseDb(string? s, out double db)
        {
            db = 0;
            if (string.IsNullOrWhiteSpace(s)) return false;
            s = s.Trim();
            int i = s.IndexOfAny(new[] { ' ', '\t' });
            string num = i >= 0 ? s[..i] : s;
            num = num.TrimEnd('d', 'B', 'D', 'b');
            return double.TryParse(num, NumberStyles.Float, CultureInfo.InvariantCulture, out db);
        }

        private static bool ParsePeak(string? s, out double peak)
        {
            peak = 1.0;
            if (string.IsNullOrWhiteSpace(s)) return false;
            return double.TryParse(s.Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out peak);
        }
    }
}
