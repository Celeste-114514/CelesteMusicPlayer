using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using SkiaSharp;
using Windows.Storage.Pickers;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// 网页外壳的艺术家头像编辑服务：
    /// 查询状态、本地选图、在线搜图（Apple Music / MusicBrainz）、下载候选图、保存裁剪后的 PNG、恢复默认。
    /// 仅依赖纯文件存储与 SkiaSharp，不依赖任何 WinUI 控件。
    /// </summary>
    internal sealed class WebArtistAvatarService
    {
        private const int MaxSourceBytes = 20 * 1024 * 1024;
        private const int MaxSavedPngBytes = 10 * 1024 * 1024;
        private static readonly string[] SupportedExtensions = [".jpg", ".jpeg", ".png", ".webp", ".bmp"];

        internal async Task<object> ExecuteAsync(JsonElement msg, nint pickerHost, Action<string>? onAvatarMutated = null)
        {
            string operation = msg.TryGetProperty("operation", out var opEl) ? opEl.GetString() ?? "" : "";
            string name = msg.TryGetProperty("name", out var nameEl) ? (nameEl.GetString() ?? "").Trim() : "";
            bool isAlbumArtist = msg.TryGetProperty("isAlbumArtist", out var aaEl) && aaEl.ValueKind == JsonValueKind.True;

            switch (operation)
            {
                case "status":
                    RequireName(name);
                    return StatusOf(name, isAlbumArtist);

                case "pickLocal":
                    return await PickLocalAsync(pickerHost).ConfigureAwait(true);

                case "searchOnline":
                {
                    string query = msg.TryGetProperty("query", out var qEl) ? (qEl.GetString() ?? "").Trim() : name;
                    if (string.IsNullOrWhiteSpace(query)) throw new ArgumentException("请输入要搜索的艺术家名称。");
                    string source = msg.TryGetProperty("source", out var sEl) ? (sEl.GetString() ?? "All").Trim() : "All";
                    return await SearchOnlineAsync(query, source).ConfigureAwait(false);
                }

                case "fetchOnline":
                {
                    string url = msg.TryGetProperty("url", out var uEl) ? (uEl.GetString() ?? "").Trim() : "";
                    return await FetchOnlineImageAsync(url).ConfigureAwait(false);
                }

                case "save":
                {
                    RequireName(name);
                    string dataUrl = msg.TryGetProperty("dataUrl", out var dEl) ? dEl.GetString() ?? "" : "";
                    byte[] pngBytes = DecodeAndValidatePngDataUrl(dataUrl);
                    string storeKey = ArtistAvatarStore.StoreKey(name, isAlbumArtist);
                    await ArtistAvatarStore.SaveCustomPngBytesAsync(storeKey, pngBytes).ConfigureAwait(false);
                    onAvatarMutated?.Invoke(name);
                    return StatusOf(name, isAlbumArtist, saved: true);
                }

                case "reset":
                {
                    RequireName(name);
                    string primaryKey = ArtistAvatarStore.StoreKey(name, isAlbumArtist);
                    bool deleted = false;
                    if (ArtistAvatarStore.HasCustomAvatar(primaryKey))
                    {
                        ArtistAvatarStore.DeleteCustomAvatar(primaryKey);
                        deleted = true;
                    }
                    else if (isAlbumArtist && ArtistAvatarStore.HasCustomAvatar(name))
                    {
                        ArtistAvatarStore.DeleteCustomAvatar(name);
                        deleted = true;
                    }
                    onAvatarMutated?.Invoke(name);
                    return StatusOf(name, isAlbumArtist, reset: true, hadCustom: deleted);
                }

                default:
                    throw new ArgumentException("未知的艺术家头像操作。");
            }
        }

        private static void RequireName(string name)
        {
            if (string.IsNullOrWhiteSpace(name) || name.Length > 512)
                throw new ArgumentException("艺术家名称无效。");
        }

        private static object StatusOf(string name, bool isAlbumArtist, bool saved = false, bool reset = false, bool? hadCustom = null)
        {
            bool hasCustom = ArtistAvatarStore.HasCustomAvatar(name, isAlbumArtist);
            bool hasWeb = File.Exists(ArtistAvatarStore.GetWebAvatarFilePath(name));
            string stamp = ArtistAvatarStore.GetAvatarStamp(name, isAlbumArtist);
            string kindQuery = isAlbumArtist ? "kind=albumArtist&" : "";
            string avatarUrl = $"https://celeste-cover.internal/avatar/{Uri.EscapeDataString(name)}?{kindQuery}v={stamp}";
            return new
            {
                name,
                isAlbumArtist,
                hasCustom,
                hasWeb,
                stamp,
                avatarUrl,
                saved,
                reset,
                hadCustom = hadCustom ?? hasCustom
            };
        }

        private static async Task<object> PickLocalAsync(nint pickerHost)
        {
            var picker = new FileOpenPicker();
            foreach (string ext in SupportedExtensions) picker.FileTypeFilter.Add(ext);
            WinRT.Interop.InitializeWithWindow.Initialize(picker, pickerHost);
            var file = await picker.PickSingleFileAsync();
            if (file == null) return new { canceled = true };

            string path = file.Path;
            string extLower = Path.GetExtension(path).ToLowerInvariant();
            if (!SupportedExtensions.Contains(extLower))
                throw new ArgumentException("请选择 JPG、PNG、WebP 或 BMP 格式的图片。");

            var info = new FileInfo(path);
            if (!info.Exists) throw new FileNotFoundException("所选图片文件不存在。", path);
            if (info.Length > MaxSourceBytes) throw new ArgumentException("请选择小于 20 MB 的图片。");

            byte[] bytes = await File.ReadAllBytesAsync(path).ConfigureAwait(false);
            string dataUrl = NormalizeToDataUrl(bytes);
            return new { canceled = false, dataUrl, fileName = Path.GetFileName(path) };
        }

        private static async Task<object> SearchOnlineAsync(string query, string source)
        {
            string[] sources = source switch
            {
                "iTunes" => ["iTunes"],
                "MusicBrainz" => ["MusicBrainz"],
                _ => ["iTunes", "MusicBrainz"]
            };

            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(18));
            var rawHits = new List<OnlineSongResult>();
            foreach (string src in sources)
            {
                try
                {
                    var found = await OnlineMusicApi.SearchArtistsAsync(src, query, cts.Token).ConfigureAwait(false);
                    rawHits.AddRange(found);
                }
                catch (OperationCanceledException) { throw; }
                catch (Exception ex) { StartupLog.WriteException("WebArtistAvatar.Search." + src, ex); }
            }

            var deduped = rawHits
                .Where(r => !string.IsNullOrWhiteSpace(r.CoverUrl) && IsAllowedImageUrl(r.CoverUrl!))
                .GroupBy(r => r.CoverUrl!, StringComparer.OrdinalIgnoreCase)
                .Select(g => g.First())
                .Take(12)
                .ToArray();

            using var thumbGate = new SemaphoreSlim(4);
            var tasks = deduped.Select(async hit =>
            {
                await thumbGate.WaitAsync(cts.Token).ConfigureAwait(false);
                try
                {
                    string thumbUrl = hit.CoverUrl!;
                    string? dataUrl = await TryDownloadThumbnailDataUrlAsync(thumbUrl, cts.Token).ConfigureAwait(false);
                    if (dataUrl == null) return null;
                    string platform = hit.Source switch
                    {
                        "iTunes" => "Apple Music",
                        "MusicBrainz" => "MusicBrainz",
                        _ => hit.Source ?? ""
                    };
                    return new
                    {
                        name = hit.Name ?? query,
                        platform,
                        coverUrl = thumbUrl,
                        thumbDataUrl = dataUrl
                    };
                }
                finally
                {
                    thumbGate.Release();
                }
            }).ToArray();

            var resolved = (await Task.WhenAll(tasks).ConfigureAwait(false)).Where(x => x != null).ToArray();
            return new { query, source, items = resolved };
        }

        private static async Task<string?> TryDownloadThumbnailDataUrlAsync(string url, CancellationToken outerToken)
        {
            try
            {
                using var cts = CancellationTokenSource.CreateLinkedTokenSource(outerToken);
                cts.CancelAfter(TimeSpan.FromSeconds(8));
                using var req = new HttpRequestMessage(HttpMethod.Get, url);
                req.Headers.TryAddWithoutValidation("User-Agent", "CelesteMusicPlayer/1.0");
                using var resp = await HttpClients.Default.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, cts.Token).ConfigureAwait(false);
                if (!resp.IsSuccessStatusCode) return null;
                byte[] bytes = await ReadBoundedBytesAsync(resp.Content, 5 * 1024 * 1024, cts.Token).ConfigureAwait(false);
                if (bytes.Length == 0) return null;
                return ToThumbJpegDataUrl(bytes, 200);
            }
            catch
            {
                return null;
            }
        }

        private static async Task<object> FetchOnlineImageAsync(string url)
        {
            if (!IsAllowedImageUrl(url))
                throw new ArgumentException("仅支持从受信任的 HTTPS 图片地址下载头像。");

            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            req.Headers.TryAddWithoutValidation("User-Agent", "CelesteMusicPlayer/1.0");
            using var resp = await HttpClients.Default.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, cts.Token).ConfigureAwait(false);
            if (!resp.IsSuccessStatusCode)
                throw new InvalidOperationException("下载网络图片失败（HTTP " + (int)resp.StatusCode + "）。");

            byte[] bytes = await ReadBoundedBytesAsync(resp.Content, MaxSourceBytes, cts.Token).ConfigureAwait(false);
            if (bytes.Length == 0) throw new InvalidOperationException("下载的图片为空。");

            string dataUrl = NormalizeToDataUrl(bytes);
            return new { dataUrl };
        }

        private static bool IsAllowedImageUrl(string url)
        {
            return Uri.TryCreate(url, UriKind.Absolute, out var uri)
                && uri.Scheme == Uri.UriSchemeHttps
                && !uri.IsLoopback;
        }

        private static async Task<byte[]> ReadBoundedBytesAsync(HttpContent content, int maxBytes, CancellationToken ct)
        {
            if (content.Headers.ContentLength is long len && len > maxBytes)
                throw new ArgumentException("图片体积超出限制。");

            await using var stream = await content.ReadAsStreamAsync(ct).ConfigureAwait(false);
            using var ms = new MemoryStream();
            byte[] buffer = new byte[16384];
            int total = 0;
            int read;
            while ((read = await stream.ReadAsync(buffer, ct).ConfigureAwait(false)) > 0)
            {
                total += read;
                if (total > maxBytes) throw new ArgumentException("图片体积超出限制。");
                ms.Write(buffer, 0, read);
            }
            return ms.ToArray();
        }

        /// <summary>校验并用 SkiaSharp 解码（同时自动缩限过大尺寸至 1600px 以内），输出安全干净的 PNG/JPEG dataUrl 供前端裁剪画布使用。</summary>
        private static string NormalizeToDataUrl(byte[] rawBytes)
        {
            using var bitmap = SKBitmap.Decode(rawBytes);
            if (bitmap == null || bitmap.Width <= 0 || bitmap.Height <= 0)
                throw new ArgumentException("无法识别该图片，请选择有效的 JPG / PNG / WebP / BMP 图片。");

            const int MaxEdge = 1600;
            SKBitmap target = bitmap;
            SKBitmap? resized = null;
            try
            {
                if (bitmap.Width > MaxEdge || bitmap.Height > MaxEdge)
                {
                    double scale = Math.Min((double)MaxEdge / bitmap.Width, (double)MaxEdge / bitmap.Height);
                    int w = Math.Max(1, (int)Math.Round(bitmap.Width * scale));
                    int h = Math.Max(1, (int)Math.Round(bitmap.Height * scale));
                    resized = bitmap.Resize(new SKImageInfo(w, h), new SKSamplingOptions(SKFilterMode.Linear, SKMipmapMode.Linear));
                    if (resized != null) target = resized;
                }

                using var image = SKImage.FromBitmap(target);
                using var encoded = image.Encode(SKEncodedImageFormat.Png, 95);
                if (encoded == null) throw new InvalidOperationException("图片编码失败。");
                return "data:image/png;base64," + Convert.ToBase64String(encoded.ToArray());
            }
            finally
            {
                resized?.Dispose();
            }
        }

        private static string? ToThumbJpegDataUrl(byte[] rawBytes, int maxEdge)
        {
            using var bitmap = SKBitmap.Decode(rawBytes);
            if (bitmap == null || bitmap.Width <= 0 || bitmap.Height <= 0) return null;

            SKBitmap target = bitmap;
            SKBitmap? resized = null;
            try
            {
                if (bitmap.Width > maxEdge || bitmap.Height > maxEdge)
                {
                    double scale = Math.Min((double)maxEdge / bitmap.Width, (double)maxEdge / bitmap.Height);
                    int w = Math.Max(1, (int)Math.Round(bitmap.Width * scale));
                    int h = Math.Max(1, (int)Math.Round(bitmap.Height * scale));
                    resized = bitmap.Resize(new SKImageInfo(w, h), new SKSamplingOptions(SKFilterMode.Linear, SKMipmapMode.Linear));
                    if (resized != null) target = resized;
                }

                using var image = SKImage.FromBitmap(target);
                using var encoded = image.Encode(SKEncodedImageFormat.Jpeg, 82);
                if (encoded == null) return null;
                return "data:image/jpeg;base64," + Convert.ToBase64String(encoded.ToArray());
            }
            finally
            {
                resized?.Dispose();
            }
        }

        private static byte[] DecodeAndValidatePngDataUrl(string dataUrl)
        {
            const string Prefix = "data:image/png;base64,";
            if (string.IsNullOrWhiteSpace(dataUrl) || !dataUrl.StartsWith(Prefix, StringComparison.OrdinalIgnoreCase))
                throw new ArgumentException("无效的裁剪头像数据。");

            string base64 = dataUrl.Substring(Prefix.Length);
            if (base64.Length > MaxSavedPngBytes * 2)
                throw new ArgumentException("裁剪后的头像数据过大。");

            byte[] bytes;
            try { bytes = Convert.FromBase64String(base64); }
            catch { throw new ArgumentException("裁剪头像编码格式错误。"); }

            if (bytes.Length < 16 || bytes.Length > MaxSavedPngBytes)
                throw new ArgumentException("裁剪后的头像体积无效。");

            using var bitmap = SKBitmap.Decode(bytes);
            if (bitmap == null || bitmap.Width < 32 || bitmap.Height < 32 || bitmap.Width > 2048 || bitmap.Height > 2048)
                throw new ArgumentException("裁剪后的头像尺寸无效。");

            return bytes;
        }
    }
}
