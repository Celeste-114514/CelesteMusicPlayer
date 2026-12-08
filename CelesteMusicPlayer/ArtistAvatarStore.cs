using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 艺术家头像本地存储（按艺术家名哈希文件名，保存在应用本地目录）。
    /// </summary>
    public static class ArtistAvatarStore
    {
        private static string GetFolderPath()
        {
            string root;
            try
            {
                root = ApplicationData.Current.LocalFolder.Path;
            }
            catch
            {
                root = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "CelesteMusicPlayer");
            }

            string folder = Path.Combine(root, "ArtistAvatars");
            Directory.CreateDirectory(folder);
            return folder;
        }

        public static string StoreKey(string artistName, bool isAlbumArtist)
        {
            string clean = (artistName ?? string.Empty).Trim();
            return isAlbumArtist ? "aa|" + clean : clean;
        }

        public static string GetAvatarFilePath(string artistName)
        {
            byte[] hash = SHA256.HashData(Encoding.UTF8.GetBytes((artistName ?? string.Empty).Trim().ToLowerInvariant()));
            string name = Convert.ToHexString(hash.AsSpan(0, 8));
            return Path.Combine(GetFolderPath(), name + ".png");
        }

        /// <summary>
        /// 按优先级解析本地已存在的艺术家头像文件路径：
        /// 1) 当前分类的自定义头像（专辑艺人带 aa| 前缀）
        /// 2) 专辑艺人模式下若无专属自定义头像，回退到同名艺术家的自定义头像
        /// 3) 网络头像磁盘缓存（Web/*.jpg）
        /// </summary>
        public static string? ResolveAvatarFilePath(string artistName, bool isAlbumArtist = false)
        {
            string clean = (artistName ?? string.Empty).Trim();
            if (clean.Length == 0) return null;

            string primaryCustom = GetAvatarFilePath(StoreKey(clean, isAlbumArtist));
            if (File.Exists(primaryCustom)) return primaryCustom;

            if (isAlbumArtist)
            {
                string plainCustom = GetAvatarFilePath(clean);
                if (File.Exists(plainCustom)) return plainCustom;
            }

            string webPath = GetWebAvatarFilePath(clean);
            if (File.Exists(webPath)) return webPath;

            return null;
        }

        public static bool HasCustomAvatar(string artistName, bool isAlbumArtist)
        {
            string clean = (artistName ?? string.Empty).Trim();
            if (clean.Length == 0) return false;
            if (File.Exists(GetAvatarFilePath(StoreKey(clean, isAlbumArtist)))) return true;
            return isAlbumArtist && File.Exists(GetAvatarFilePath(clean));
        }

        public static string GetAvatarStamp(string artistName, bool isAlbumArtist = false)
        {
            string? path = ResolveAvatarFilePath(artistName, isAlbumArtist);
            if (path == null) return "0";
            try { return File.GetLastWriteTimeUtc(path).Ticks.ToString(); }
            catch { return "0"; }
        }

        public static async Task SaveCustomPngBytesAsync(string storeKey, byte[] pngBytes)
        {
            if (pngBytes == null || pngBytes.Length == 0)
            {
                throw new ArgumentException("头像图片数据为空。");
            }

            string path = GetAvatarFilePath(storeKey);
            string tempPath = path + ".tmp-" + Guid.NewGuid().ToString("N");
            try
            {
                await File.WriteAllBytesAsync(tempPath, pngBytes).ConfigureAwait(false);
                File.Move(tempPath, path, overwrite: true);
            }
            catch
            {
                try { if (File.Exists(tempPath)) File.Delete(tempPath); } catch { }
                throw;
            }
        }

        public static async Task<BitmapImage?> TryLoadAsync(string artistName)
        {
            string path = GetAvatarFilePath(artistName);
            if (!File.Exists(path))
            {
                return null;
            }

            try
            {
                var image = new BitmapImage();
                StorageFile file = await StorageFile.GetFileFromPathAsync(path);
                using IRandomAccessStream stream = await file.OpenReadAsync();
                await image.SetSourceAsync(stream);
                return image;
            }
            catch
            {
                return null;
            }
        }

        public static async Task SavePngAsync(string artistName, byte[] bgraPixels, uint width, uint height)
        {
            string path = GetAvatarFilePath(artistName);
            StorageFolder folder = await StorageFolder.GetFolderFromPathAsync(GetFolderPath());
            StorageFile file = await folder.CreateFileAsync(
                Path.GetFileName(path),
                CreationCollisionOption.ReplaceExisting);

            using IRandomAccessStream stream = await file.OpenAsync(FileAccessMode.ReadWrite);
            BitmapEncoder encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, stream);
            encoder.SetPixelData(
                BitmapPixelFormat.Bgra8,
                BitmapAlphaMode.Premultiplied,
                width,
                height,
                96,
                96,
                bgraPixels);
            await encoder.FlushAsync();
        }

        public static bool HasCustomAvatar(string artistName)
            => File.Exists(GetAvatarFilePath(artistName));

        public static void DeleteCustomAvatar(string artistName)
        {
            string path = GetAvatarFilePath(artistName);
            if (File.Exists(path))
            {
                File.Delete(path);
            }
        }

        // ---- 网络头像磁盘缓存（与自定义头像分离，便于下次打开不重新联网搜索）----
        private static string GetWebCacheFolderPath()
        {
            string root;
            try
            {
                root = ApplicationData.Current.LocalFolder.Path;
            }
            catch
            {
                root = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "CelesteMusicPlayer");
            }

            string folder = Path.Combine(root, "ArtistAvatars", "Web");
            Directory.CreateDirectory(folder);
            return folder;
        }

        private static string GetWebCacheFilePath(string artistName)
        {
            byte[] hash = SHA256.HashData(Encoding.UTF8.GetBytes(artistName.Trim().ToLowerInvariant()));
            string name = Convert.ToHexString(hash.AsSpan(0, 8));
            return Path.Combine(GetWebCacheFolderPath(), name + ".jpg");
        }

        public static async Task<BitmapImage?> TryLoadWebAsync(string artistName)
        {
            string path = GetWebCacheFilePath(artistName);
            if (!File.Exists(path))
            {
                return null;
            }

            try
            {
                var image = new BitmapImage();
                StorageFile file = await StorageFile.GetFileFromPathAsync(path);
                using IRandomAccessStream stream = await file.OpenReadAsync();
                await image.SetSourceAsync(stream);
                return image;
            }
            catch
            {
                return null;
            }
        }

        /// <summary>网络头像磁盘缓存路径（按艺术家名，与自定义头像的 key 不同——
        /// 自定义头像在 album artist 模式下带 "aa|" 前缀，网络头像一律用纯艺术家名）。
        /// 文件不一定存在；调用方先 File.Exists 再读。网页版头像解析也用这个路径。</summary>
        public static string GetWebAvatarFilePath(string artistName)
            => GetWebCacheFilePath(artistName ?? string.Empty);

        public static async Task SaveWebAsync(string artistName, byte[] imageBytes)
        {
            if (imageBytes == null || imageBytes.Length == 0)
            {
                return;
            }

            try
            {
                string path = GetWebCacheFilePath(artistName);
                StorageFolder folder = await StorageFolder.GetFolderFromPathAsync(GetWebCacheFolderPath());
                StorageFile file = await folder.CreateFileAsync(
                    Path.GetFileName(path),
                    CreationCollisionOption.ReplaceExisting);
                await FileIO.WriteBytesAsync(file, imageBytes);
            }
            catch (Exception caught) { global::CelesteMusicPlayer.StartupLog.WriteException("ArtistAvatarStore.cs", caught); }
        }
    }
}
