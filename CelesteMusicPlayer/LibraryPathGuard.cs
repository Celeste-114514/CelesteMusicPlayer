using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 音乐库路径守卫：把应用自己的内部缓存目录挡在音乐库之外 ——
    /// 扫描、会话恢复、手动添加，所有「进媒体库」的入口统一过滤。
    ///
    /// 背景（2026-09-26 用户报 bug）：DSD 预加载缓存（默认 D:\CelesteDsdCache）里的
    /// *.dop24.wav 曾被写进曲库会话（library_session.file_path），于是每次重启都把
    /// 这批无标签缓存 WAV 恢复进音乐库，专辑艺术家页多出一个「未知艺术家」。
    /// 用户把缓存文件夹手动加进媒体库再删除只能清掉当次列表，重启后又被会话恢复回来。
    /// 这些文件是程序内部产物（字节内容就是 DoP 帧流，不能当普通音乐管理），
    /// 任何时候都不该被扫描 / 收录 / 持久化进曲库。
    ///
    /// 两级口径（2026-09-26 用户明确要求）：
    ///   · 纯内部产物（DSD DoP 缓存 / FFmpeg 转码缓存）—— 哪儿都不去：
    ///     媒体库、曲库会话、播放队列持久化，全部挡住。
    ///   · WebDAV 下载缓存 —— 不进媒体库（网络音乐归网络音乐库视图管，
    ///     本地曲库只收用户自己的音乐文件夹），但允许留在播放队列里
    ///     （那是用户自己选来播的曲目；队列是瞬态播放状态，不是曲库）。
    /// </summary>
    internal static class LibraryPathGuard
    {
        /// <summary>DSD 整轨预加载缓存文件扩展名（DoP24 紧凑容器 WAV）。</summary>
        public const string DopCacheExtension = ".dop24.wav";

        // 每次设置变更换一份快照。旧扫描即使稍后才读完，也不会覆盖新配置。
        private sealed record RootSet(string[] Internal, string WebDav);
        private static Lazy<RootSet> _roots = new(ReadRoots);
        private static RootSet Roots => Volatile.Read(ref _roots).Value;

        static LibraryPathGuard()
        {
            AppSettingsStore.Changed += () => Volatile.Write(ref _roots, new Lazy<RootSet>(ReadRoots));
        }

        private static RootSet ReadRoots()
        {
            var settings = AppSettingsStore.Load();
            string dsd = Normalize(string.IsNullOrWhiteSpace(settings.DsdCachePath)
                ? AppCachePaths.DsdDefaultCacheRoot : settings.DsdCachePath);
            string transcode = Normalize(AppCachePaths.TranscodeCacheDir);
            string webDav = Normalize(string.IsNullOrWhiteSpace(settings.WebDavCacheDir)
                ? AppCachePaths.WebDavCacheDefaultRoot : settings.WebDavCacheDir);
            return new RootSet(string.Equals(dsd, transcode, StringComparison.OrdinalIgnoreCase)
                ? [transcode] : [dsd, transcode], webDav);
        }

        private static string Normalize(string? path)
        {
            if (string.IsNullOrWhiteSpace(path))
            {
                return string.Empty;
            }

            string trimmed = path.Trim();
            try
            {
                trimmed = Path.GetFullPath(trimmed);
            }
            catch
            {
                // 非法路径按原样比较
            }

            return Path.TrimEndingDirectorySeparator(trimmed);
        }

        public static IReadOnlyList<string> CacheRoots => Roots.Internal;

        /// <summary>应被挡在媒体库之外的缓存根目录全集（DSD / 转码 / WebDAV）。</summary>
        public static IReadOnlyList<string> LibraryExcludedRoots
        {
            get
            {
                var roots = Roots;
                var all = new List<string>(roots.Internal);
                string webdav = roots.WebDav;
                if (webdav.Length > 0 && !all.Any(r => string.Equals(r, webdav, StringComparison.OrdinalIgnoreCase)))
                {
                    all.Add(webdav);
                }

                return all;
            }
        }

        // 比较目录边界，避免为每首歌反复拼接分隔符，也不能把同名前缀的相邻目录当作缓存。
        private static bool Under(string path, string root) =>
            root.Length > 0 && path.StartsWith(root, StringComparison.OrdinalIgnoreCase)
            && (path.Length == root.Length || Path.EndsInDirectorySeparator(root)
                || path[root.Length] == Path.DirectorySeparatorChar);

        private static bool IsInternal(string path, RootSet roots)
        {
            foreach (string root in roots.Internal)
                if (Under(path, root)) return true;
            return false;
        }

        private static bool IsExcludedPath(string path)
        {
            if (path.Length == 0) return false;
            var roots = Roots;
            return IsInternal(path, roots) || Under(path, roots.WebDav);
        }

        public static bool IsInternalCacheDir(string? dir) => IsExcludedPath(Normalize(dir));

        // 纯内部产物连播放队列也不能进。WebDAV 文件则只从本地音乐库排除。
        public static bool IsInternalCacheFile(string? path)
        {
            string n = Normalize(path);
            return n.Length > 0 && (n.EndsWith(DopCacheExtension, StringComparison.OrdinalIgnoreCase)
                || IsInternal(n, Roots));
        }

        public static bool IsWebDavCacheFile(string? path)
        {
            string n = Normalize(path);
            if (n.Length == 0 || n.EndsWith(DopCacheExtension, StringComparison.OrdinalIgnoreCase)) return false;
            var roots = Roots;
            return Under(n, roots.WebDav) && !IsInternal(n, roots);
        }

        public static bool IsLibraryExcludedFile(string? path)
        {
            string n = Normalize(path);
            return n.EndsWith(DopCacheExtension, StringComparison.OrdinalIgnoreCase) || IsExcludedPath(n);
        }
    }
}
