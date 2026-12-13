using System;
using System.Globalization;
using System.IO;
using System.Text.Json;

namespace CelesteMusicPlayer
{
    /// <summary>ReplayGain 模式（对齐 ECHO ReplayGainConfig.mode）。</summary>
    public enum ReplayGainMode
    {
        Off = 0,
        Track = 1,
        Album = 2
    }

    /// <summary>响度归一化（ReplayGain）状态与持久化。</summary>
    public sealed class ReplayGainState
    {
        public ReplayGainMode Mode { get; set; } = ReplayGainMode.Off;

        /// <summary>额外增益（dB），在曲目/专辑增益基础上叠加。</summary>
        public double PreampDb { get; set; }

        /// <summary>防削波：若 peak×gain&gt;1 则将增益压到不削波的最大值。</summary>
        public bool PreventClipping { get; set; } = true;

        public ReplayGainState Clone() => new()
        {
            Mode = Mode,
            PreampDb = PreampDb,
            PreventClipping = PreventClipping
        };

        public void Normalize()
        {
            PreampDb = Math.Clamp(PreampDb, -24, 24);
        }
    }

    public static class ReplayGainStore
    {
        private const string FileName = "replaygain.json";
        private static ReplayGainState? _cache;
        private static readonly object Gate = new();

        private static string GetFilePath()
        {
            // 与主设置(AppSettingsStore)同源：固定路径，规避 packaged 下 ApplicationData 路径漂浮导致重启读回默认。
            string root = AppSettingsStore.GetConfigDirectory();
            Directory.CreateDirectory(root);
            return Path.Combine(root, FileName);
        }

        public static ReplayGainState Load()
        {
            lock (Gate)
            {
                if (_cache == null)
                {
                    _cache = JsonFile.Read(GetFilePath(), new ReplayGainState());
                    _cache.Normalize();
                }

                return JsonFile.DeepClone(_cache);
            }
        }

        public static void Save(ReplayGainState state)
        {
            lock (Gate)
            {
                _cache = state ?? new ReplayGainState();
                _cache.Normalize();
                JsonFile.Write(GetFilePath(), _cache);
            }
        }
    }

    /// <summary>从各种音源读取的 ReplayGain 元数据（dB 与 peak 均为线性/对数原值）。</summary>
    public static class ReplayGainReader
    {
        /// <summary>读取源文件的 ReplayGain（track/album 增益 dB 与 peak 线性标量）。优先命中 P2 SQLite 统一索引，失败返回 null。</summary>
        public static (double TrackGainDb, double AlbumGainDb, double Peak)? ReadForAudio(string path)
        {
            if (string.IsNullOrWhiteSpace(path)) return null;
            return UnifiedMetadataCache.GetOrRead(path)?.ReplayGain;
        }
    }
}
