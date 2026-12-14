using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// Genius 音乐百科与歌词检索服务：
    /// 优先使用 Genius 公开多类型检索接口（无需 API Key 即开即用），
    /// 若配置了环境变量 CELESTE_GENIUS_TOKEN 则走官方 api.genius.com/search。
    /// </summary>
    internal static class GeniusSearchService
    {
        private const string PublicMultiSearchBase = "https://genius.com/api/search/multi?per_page=8&q=";
        private const string OfficialSearchBase = "https://api.genius.com/search?q=";

        internal static async Task<object> HandleAsync(JsonElement msg, CancellationToken ct = default)
        {
            string action = ReadString(msg, "action");
            if (string.IsNullOrWhiteSpace(action)) action = "search";

            switch (action)
            {
                case "search":
                {
                    string query = ReadString(msg, "query").Trim();
                    if (string.IsNullOrWhiteSpace(query))
                        throw new ArgumentException("请输入要搜索的歌曲、专辑或艺术家名称。");
                    return await SearchAsync(query, ct).ConfigureAwait(false);
                }

                case "open":
                {
                    string url = ReadString(msg, "url").Trim();
                    bool ok = OpenGeniusUrl(url);
                    return new { opened = ok, url };
                }

                default:
                    throw new ArgumentException("未知的 Genius 操作：" + action);
            }
        }

        internal static bool OpenGeniusUrl(string? url)
        {
            if (string.IsNullOrWhiteSpace(url)) return false;
            if (!Uri.TryCreate(url, UriKind.Absolute, out Uri? uri)) return false;
            if (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)) return false;
            if (!string.Equals(uri.Host, "genius.com", StringComparison.OrdinalIgnoreCase) &&
                !uri.Host.EndsWith(".genius.com", StringComparison.OrdinalIgnoreCase))
                return false;

            try
            {
                Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
                return true;
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("GeniusSearchService.OpenUrl", ex);
                return false;
            }
        }

        private static async Task<object> SearchAsync(string query, CancellationToken ct)
        {
            using var budget = CancellationTokenSource.CreateLinkedTokenSource(ct);
            budget.CancelAfter(TimeSpan.FromSeconds(12));

            string? token = Environment.GetEnvironmentVariable("CELESTE_GENIUS_TOKEN");
            string encoded = Uri.EscapeDataString(query);
            string webSearchUrl = "https://genius.com/search?q=" + encoded;

            if (!string.IsNullOrWhiteSpace(token))
            {
                using var req = new HttpRequestMessage(HttpMethod.Get, OfficialSearchBase + encoded);
                req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Trim());
                req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                using var resp = await HttpClients.Default.SendAsync(req, HttpCompletionOption.ResponseContentRead, budget.Token).ConfigureAwait(false);
                resp.EnsureSuccessStatusCode();
                string json = await resp.Content.ReadAsStringAsync(budget.Token).ConfigureAwait(false);
                return ParseOfficialResponse(query, webSearchUrl, json);
            }
            else
            {
                using var req = new HttpRequestMessage(HttpMethod.Get, PublicMultiSearchBase + encoded);
                req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
                using var resp = await HttpClients.Default.SendAsync(req, HttpCompletionOption.ResponseContentRead, budget.Token).ConfigureAwait(false);
                resp.EnsureSuccessStatusCode();
                string json = await resp.Content.ReadAsStringAsync(budget.Token).ConfigureAwait(false);
                return ParseMultiResponse(query, webSearchUrl, json);
            }
        }

        internal static Dictionary<string, object?> ParseMultiResponse(string query, string webSearchUrl, string json)
        {
            var songs = new List<Dictionary<string, object?>>();
            var artists = new List<Dictionary<string, object?>>();
            var albums = new List<Dictionary<string, object?>>();

            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.TryGetProperty("response", out var response) &&
                response.TryGetProperty("sections", out var sections) &&
                sections.ValueKind == JsonValueKind.Array)
            {
                foreach (var section in sections.EnumerateArray())
                {
                    string type = ReadString(section, "type");
                    if (!section.TryGetProperty("hits", out var hits) || hits.ValueKind != JsonValueKind.Array)
                        continue;

                    foreach (var hit in hits.EnumerateArray())
                    {
                        if (!hit.TryGetProperty("result", out var res) || res.ValueKind != JsonValueKind.Object)
                            continue;

                        string hitType = ReadString(hit, "type");
                        if (type == "song" || hitType == "song" || (type == "top_hit" && hitType == "song"))
                        {
                            var dto = BuildSongDto(res);
                            if (dto != null && !ContainsId(songs, dto["id"])) songs.Add(dto);
                        }
                        else if (type == "artist" || hitType == "artist")
                        {
                            var dto = BuildArtistDto(res);
                            if (dto != null && !ContainsId(artists, dto["id"])) artists.Add(dto);
                        }
                        else if (type == "album" || hitType == "album")
                        {
                            var dto = BuildAlbumDto(res);
                            if (dto != null && !ContainsId(albums, dto["id"])) albums.Add(dto);
                        }
                    }
                }
            }

            return new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["query"] = query,
                ["webUrl"] = webSearchUrl,
                ["songs"] = songs,
                ["artists"] = artists,
                ["albums"] = albums
            };
        }

        internal static Dictionary<string, object?> ParseOfficialResponse(string query, string webSearchUrl, string json)
        {
            var songs = new List<Dictionary<string, object?>>();
            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.TryGetProperty("response", out var response) &&
                response.TryGetProperty("hits", out var hits) &&
                hits.ValueKind == JsonValueKind.Array)
            {
                foreach (var hit in hits.EnumerateArray())
                {
                    if (!hit.TryGetProperty("result", out var res) || res.ValueKind != JsonValueKind.Object)
                        continue;
                    var dto = BuildSongDto(res);
                    if (dto != null && !ContainsId(songs, dto["id"])) songs.Add(dto);
                }
            }

            return new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["query"] = query,
                ["webUrl"] = webSearchUrl,
                ["songs"] = songs,
                ["artists"] = new List<Dictionary<string, object?>>(),
                ["albums"] = new List<Dictionary<string, object?>>()
            };
        }

        private static Dictionary<string, object?>? BuildSongDto(JsonElement res)
        {
            string url = ReadString(res, "url");
            string title = ReadString(res, "title");
            if (string.IsNullOrWhiteSpace(title)) title = ReadString(res, "full_title");
            if (string.IsNullOrWhiteSpace(title) || string.IsNullOrWhiteSpace(url)) return null;

            string artist = ReadString(res, "artist_names");
            if (string.IsNullOrWhiteSpace(artist) && res.TryGetProperty("primary_artist", out var pa))
                artist = ReadString(pa, "name");

            long pageviews = 0;
            if (res.TryGetProperty("stats", out var stats) &&
                stats.TryGetProperty("pageviews", out var pv) &&
                pv.ValueKind == JsonValueKind.Number)
            {
                pv.TryGetInt64(out pageviews);
            }

            return new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["id"] = ReadId(res, "id"),
                ["title"] = title,
                ["artist"] = artist,
                ["fullTitle"] = ReadString(res, "full_title"),
                ["url"] = url,
                ["thumbnail"] = FirstNonEmpty(ReadString(res, "song_art_image_thumbnail_url"), ReadString(res, "header_image_thumbnail_url")),
                ["releaseDate"] = ReadString(res, "release_date_for_display"),
                ["pageviews"] = pageviews
            };
        }

        private static Dictionary<string, object?>? BuildArtistDto(JsonElement res)
        {
            string name = ReadString(res, "name");
            string url = ReadString(res, "url");
            if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(url)) return null;
            return new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["id"] = ReadId(res, "id"),
                ["name"] = name,
                ["url"] = url,
                ["thumbnail"] = FirstNonEmpty(ReadString(res, "image_url"), ReadString(res, "header_image_url"))
            };
        }

        private static Dictionary<string, object?>? BuildAlbumDto(JsonElement res)
        {
            string name = ReadString(res, "name");
            string url = ReadString(res, "url");
            if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(url)) return null;
            string artist = "";
            if (res.TryGetProperty("artist", out var a)) artist = ReadString(a, "name");
            return new Dictionary<string, object?>(StringComparer.Ordinal)
            {
                ["id"] = ReadId(res, "id"),
                ["name"] = name,
                ["artist"] = artist,
                ["url"] = url,
                ["thumbnail"] = ReadString(res, "cover_art_thumbnail_url"),
                ["releaseDate"] = ReadString(res, "release_date_for_display")
            };
        }

        private static bool ContainsId(List<Dictionary<string, object?>> list, object? id)
        {
            string key = id?.ToString() ?? "";
            if (string.IsNullOrEmpty(key)) return false;
            foreach (var item in list)
                if (string.Equals(item["id"]?.ToString(), key, StringComparison.Ordinal))
                    return true;
            return false;
        }

        private static string FirstNonEmpty(params string[] values)
        {
            foreach (var v in values)
                if (!string.IsNullOrWhiteSpace(v)) return v;
            return string.Empty;
        }

        private static string ReadId(JsonElement el, string prop)
        {
            if (!el.TryGetProperty(prop, out var v)) return string.Empty;
            return v.ValueKind switch
            {
                JsonValueKind.Number => v.GetRawText(),
                JsonValueKind.String => v.GetString() ?? string.Empty,
                _ => string.Empty
            };
        }

        private static string ReadString(JsonElement el, string prop)
        {
            if (el.TryGetProperty(prop, out var v) && v.ValueKind == JsonValueKind.String)
                return v.GetString() ?? string.Empty;
            return string.Empty;
        }
    }
}
