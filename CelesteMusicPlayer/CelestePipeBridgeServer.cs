using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// P3 本机命名管道桥接服务端（供 Flutter Windows 原生前端或其他外部界面连接现有 C# 后台）。
    ///
    /// 协议：UTF-8 换行分隔 JSON（NDJSON），完全沿用既有 `celeste.command` / `celeste.reply` v1 信封：
    /// - 客户端发送：`{"kind":"celeste.command","version":1,"requestId":"1","command":"library"}`
    /// - 服务端回复：`{"kind":"celeste.reply","version":1,"requestId":"1","ok":true,"data":{...}}`
    /// - 服务端主动推送：`{"kind":"celeste.state","version":1,"state":{...}}`
    ///
    /// 安全边界：仅限本机当前登录用户（PipeOptions.CurrentUserOnly），不监听网络端口。
    /// 支持客户端断线重连（便于 Flutter 开发期热重启），不影响现有 WebView2 日常版。
    /// </summary>
    internal sealed class CelestePipeBridgeServer : IDisposable
    {
        internal const string DefaultPipeName = "CelesteMusicPlayer.Bridge.v1";

        private static readonly JsonSerializerOptions JsonOptions = new()
        {
            PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
            DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull
        };

        private readonly IWebPlayerServices _owner;
        private readonly string _pipeName;
        private readonly Action? _onShutdownRequested;
        private readonly CancellationTokenSource _cts = new();
        private readonly ConcurrentDictionary<string, PlaylistItem> _trackIndex = new(StringComparer.Ordinal);
        private readonly ConcurrentDictionary<string, PlaylistItem> _tagWorkspace = new(StringComparer.Ordinal);
        private readonly ConcurrentDictionary<string, string?> _coverCache = new(StringComparer.OrdinalIgnoreCase);

        private readonly object _writerGate = new();
        private Channel<string>? _outbound;
        private bool _clientReady;
        private object? _lastState;
        private Task? _acceptLoop;
        private Task? _stateLoop;
        private bool _disposed;

        internal CelestePipeBridgeServer(IWebPlayerServices owner, string? pipeName = null, Action? onShutdownRequested = null)
        {
            _owner = owner ?? throw new ArgumentNullException(nameof(owner));
            _pipeName = string.IsNullOrWhiteSpace(pipeName) ? DefaultPipeName : pipeName.Trim();
            _onShutdownRequested = onShutdownRequested;
        }

        internal string PipeName => _pipeName;
        internal Func<JsonElement,object>? DesktopCommand { get; init; }

        /// <summary>
        /// 主动向 Flutter 前端推送事件（托盘菜单等后台入口触发）。
        /// 信封：{"kind":"celeste.event","version":1,"event":"window.show|ui.navigate|app.exit","target":...}
        /// </summary>
        internal void PushEvent(string name, string? target = null)
        {
            if (_disposed) return;
            SendEnvelope(new { kind = "celeste.event", version = 1, @event = name, target });
        }

        /// <summary>带数据载荷的事件推送（更新状态等）：信封与 PushEvent 一致，多一个 data 字段。</summary>
        internal void PushEventData(string name, object data)
        {
            if (_disposed) return;
            SendEnvelope(new { kind = "celeste.event", version = 1, @event = name, data });
        }

        internal void Start()
        {
            if (_acceptLoop != null) return;
            StartupLog.Write($"[PipeBridge] 启动本机命名管道服务 \\\\.\\pipe\\{_pipeName}");
            _acceptLoop = Task.Run(() => AcceptLoopAsync(_cts.Token));
            _stateLoop = Task.Run(() => StatePushLoopAsync(_cts.Token));
        }

        private async Task AcceptLoopAsync(CancellationToken ct)
        {
            while (!ct.IsCancellationRequested)
            {
                NamedPipeServerStream? pipe = null;
                try
                {
                    pipe = new NamedPipeServerStream(
                        _pipeName,
                        PipeDirection.InOut,
                        1,
                        PipeTransmissionMode.Byte,
                        PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);

                    await pipe.WaitForConnectionAsync(ct).ConfigureAwait(false);
                    StartupLog.Write($"[PipeBridge] 客户端已连接 \\\\.\\pipe\\{_pipeName}");
                    await HandleClientAsync(pipe, ct).ConfigureAwait(false);
                }
                catch (OperationCanceledException) when (ct.IsCancellationRequested)
                {
                    break;
                }
                catch (Exception ex)
                {
                    StartupLog.Write("[PipeBridge] 连接循环异常：" + ex.Message);
                    try { await Task.Delay(250, ct).ConfigureAwait(false); }
                    catch (OperationCanceledException) { break; }
                }
                finally
                {
                    ClearActiveWriter();
                    try { pipe?.Dispose(); } catch { }
                }
            }
        }

        private async Task HandleClientAsync(NamedPipeServerStream pipe, CancellationToken ct)
        {
            using var sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            using var reader = new StreamReader(pipe, new UTF8Encoding(false), detectEncodingFromByteOrderMarks: false, bufferSize: 16384, leaveOpen: true);
            using var writer = new StreamWriter(pipe, new UTF8Encoding(false), bufferSize: 16384, leaveOpen: true) { AutoFlush = true };

            var outbound = Channel.CreateUnbounded<string>(new UnboundedChannelOptions { SingleReader = true, SingleWriter = false });
            lock (_writerGate)
            {
                _outbound = outbound;
                _clientReady = false;
                _lastState = null;
            }

            Task writeLoop = Task.Run(async () =>
            {
                try
                {
                    await foreach (string line in outbound.Reader.ReadAllAsync(sessionCts.Token).ConfigureAwait(false))
                    {
                        if (!pipe.IsConnected) break;
                        await writer.WriteLineAsync(line.AsMemory(), sessionCts.Token).ConfigureAwait(false);
                        await writer.FlushAsync(sessionCts.Token).ConfigureAwait(false);
                    }
                }
                catch (OperationCanceledException) { }
                catch (IOException) { }
            });

            // 连接建立即发一次握手就绪事件
            SendEnvelope(new
            {
                kind = "celeste.hello",
                version = 1,
                pipe = _pipeName,
                pid = Environment.ProcessId
            });

            try
            {
                while (!sessionCts.IsCancellationRequested && pipe.IsConnected)
                {
                    string? line;
                    try
                    {
                        line = await reader.ReadLineAsync(sessionCts.Token).ConfigureAwait(false);
                    }
                    catch (OperationCanceledException) { break; }
                    catch (IOException) { break; }

                    if (line == null) break;
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    if (line.Length > 4_000_000) continue;

                    await ProcessCommandLineAsync(line).ConfigureAwait(false);
                }
            }
            finally
            {
                outbound.Writer.TryComplete();
                sessionCts.Cancel();
                try { await writeLoop.ConfigureAwait(false); } catch { }
            }

            StartupLog.Write("[PipeBridge] 客户端已断开");
        }

        private async Task StatePushLoopAsync(CancellationToken ct)
        {
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    await Task.Delay(250, ct).ConfigureAwait(false);
                    if (!_clientReady) continue;
                    await PushPlaybackStateAsync(force: false).ConfigureAwait(false);
                }
                catch (OperationCanceledException) when (ct.IsCancellationRequested)
                {
                    break;
                }
                catch (Exception ex)
                {
                    StartupLog.Write("[PipeBridge] 状态推送异常：" + ex.Message);
                }
            }
        }

        private async Task ProcessCommandLineAsync(string line)
        {
            string? requestId = null;
            try
            {
                using var doc = JsonDocument.Parse(line);
                JsonElement msg = doc.RootElement.Clone();
                if (!msg.TryGetProperty("kind", out var kindProp) || kindProp.GetString() != "celeste.command"
                    || !msg.TryGetProperty("version", out var verProp) || verProp.GetInt32() != 1)
                {
                    return;
                }

                string command = msg.TryGetProperty("command", out var cmdProp) ? cmdProp.GetString() ?? string.Empty : string.Empty;
                requestId = msg.TryGetProperty("requestId", out var reqProp) && reqProp.ValueKind == JsonValueKind.String
                    ? reqProp.GetString() : null;
                if (requestId?.Length > 100) return;

                object? data = await ExecuteCommandAsync(command, msg).ConfigureAwait(false);
                if (requestId != null)
                {
                    SendEnvelope(new { kind = "celeste.reply", version = 1, requestId, ok = true, data });
                }

                if (command == "ready")
                {
                    _clientReady = true;
                }

                if (command is "ready" or "playTrack" or "playAll" or "togglePlay" or "play" or "next" or "previous"
                    or "seek" or "setVolume" or "favorite" or "transport" or "setPlaybackOrder" or "audioSettings" or "queue")
                {
                    await PushPlaybackStateAsync(force: true).ConfigureAwait(false);
                }

                if (command == "shutdown")
                {
                    _ = Task.Run(() =>
                    {
                        Thread.Sleep(80);
                        _onShutdownRequested?.Invoke();
                    });
                }
            }
            catch (Exception ex)
            {
                StartupLog.WriteException("PipeBridge.Command", ex);
                if (requestId != null)
                {
                    SendEnvelope(new { kind = "celeste.reply", version = 1, requestId, ok = false, error = ex.Message });
                }
            }
        }

        private async Task<object?> ExecuteCommandAsync(string command, JsonElement msg)
        {
            switch (command)
            {
                case "desktop":
                    return await RunOnUiAsync(() => (DesktopCommand ?? throw new InvalidOperationException("桌面组件不可用"))(msg)).ConfigureAwait(false);

                case "ping":
                    return new { pong = true, version = 1, pipe = _pipeName, pid = Environment.ProcessId };

                case "ready":
                    _lastState = null;
                    return await BuildLibraryPayloadAsync().ConfigureAwait(false);

                case "library":
                    return await BuildLibraryPayloadAsync().ConfigureAwait(false);

                case "coverPath":
                {
                    string trackId = msg.TryGetProperty("trackId", out var idProp) ? idProp.GetString() ?? string.Empty : string.Empty;
                    int size = msg.TryGetProperty("size", out var sizeProp) && sizeProp.TryGetInt32(out int s) ? Math.Clamp(s, 120, 1024) : 480;
                    string? path = await ResolveCoverPathAsync(trackId, size).ConfigureAwait(false);
                    return new { trackId, path };
                }

                case "playTrack":
                {
                    string? id = msg.TryGetProperty("trackId", out var idProp) ? idProp.GetString() : null;
                    await RunOnUiAsync(() =>
                    {
                        var item = ResolveTrack(id);
                        _owner.WebPlayTrack(item);
                    }).ConfigureAwait(false);
                    return new { accepted = true };
                }

                case "playAll":
                {
                    var ids = msg.GetProperty("trackIds");
                    if (ids.GetArrayLength() > 50_000) throw new InvalidOperationException("曲目数量超出本次接口限制。");
                    string[] idList = ids.EnumerateArray().Select(e => e.GetString() ?? string.Empty).ToArray();
                    await RunOnUiAsync(() =>
                    {
                        var items = idList.Select(ResolveTrack).Distinct().ToArray();
                        _owner.WebPlayAll(items);
                    }).ConfigureAwait(false);
                    return new { accepted = true, count = idList.Length };
                }

                case "togglePlay":
                case "play":
                case "next":
                case "previous":
                    await RunOnUiAsync(() => _owner.ExecutePlaybackCommand(command)).ConfigureAwait(false);
                    return new { accepted = true };

                case "seek":
                {
                    double seconds = Finite(msg, "seconds");
                    await RunOnUiAsync(() =>
                    {
                        double max = Math.Max(0, _owner.EngineDurationValue.TotalSeconds);
                        _owner.SeekSourceSeconds(Math.Clamp(seconds, 0, max));
                    }).ConfigureAwait(false);
                    return new { accepted = true };
                }

                case "setVolume":
                {
                    double volume = Math.Clamp(Finite(msg, "volume"), 0, 100);
                    await RunOnUiAsync(() => _owner.WebSetVolume(volume)).ConfigureAwait(false);
                    return new { volume };
                }

                case "favorite":
                    await RunOnUiAsync(() => _owner.FavoriteCurrentPublic()).ConfigureAwait(false);
                    return new { accepted = true };

                case "transport":
                {
                    string action = msg.TryGetProperty("action", out var a) ? a.GetString() ?? string.Empty : string.Empty;
                    await RunOnUiAsync(() => _owner.WebTransportAction(action)).ConfigureAwait(false);
                    return new { accepted = true };
                }

                case "setPlaybackOrder":
                {
                    string order = msg.TryGetProperty("order", out var o) ? o.GetString() ?? string.Empty : string.Empty;
                    await RunOnUiAsync(() => _owner.WebSetPlaybackOrder(order)).ConfigureAwait(false);
                    return new { order };
                }

                case "nowPlaying":
                    return await RunOnUiAsync(() => _owner.WebNowPlaying()).ConfigureAwait(false);

                case "waveform":
                {
                    string trackId = msg.TryGetProperty("trackId", out var idProp) ? idProp.GetString() ?? string.Empty : string.Empty;
                    float[] peaks = await _owner.WebWaveformAsync(trackId, _cts.Token).ConfigureAwait(false);
                    return new { trackId, peaks };
                }

                case "audioReadout":
                    return await RunOnUiAsync(() => _owner.WebAudioReadout()).ConfigureAwait(false);

                case "audioChain":
                    return await RunOnUiAsync(() => _owner.WebAudioChainAsync()).ConfigureAwait(false);

                case "audioPrefs":
                    return await RunOnUiAsync(async () =>
                    {
                        string operation = msg.GetProperty("operation").GetString() ?? "get";
                        string[] allowed = { "EchoNativePlayback", "StreamingPlayback", "HiFiSoftwareVolume", "OutputBufferMs", "DsdOutputMode", "DopContainerMode", "AsioFeederEnabled", "CrossfadeMs" };
                        if (operation == "set")
                        {
                            string name = msg.GetProperty("name").GetString() ?? "";
                            if (!allowed.Contains(name)) throw new ArgumentException("未知音频偏好。");
                            var value = msg.GetProperty("value");
                            // Validate before updating; the schema already owns ranges and enum values.
                            AppSettingsStore.Update(state =>
                            {
                                if (name == "EchoNativePlayback") state.EchoNativePlayback = value.GetBoolean();
                                else if (name == "StreamingPlayback") state.StreamingPlayback = value.GetBoolean();
                                else WebSettingsSchema.Writers[name](state, value);
                            });
                            if (name == "EchoNativePlayback")
                            {
                                // Explicit user preference replaces this process's launch override.
                                Environment.SetEnvironmentVariable("CELESTE_ECHO_NATIVE", null);
                                Environment.SetEnvironmentVariable("CELESTE_ECHO_SHARED", null);
                            }
                            await ((ISettingsHost)_owner).ApplyChangesAsync(new[] { name });
                        }
                        else if (operation != "get") throw new ArgumentException("未知音频偏好操作。");
                        var settings = AppSettingsStore.Load();
                        return (object)allowed.ToDictionary(name => name, name => name == "EchoNativePlayback"
                            ? (object)(settings.EchoNativePlayback || Environment.GetEnvironmentVariable("CELESTE_ECHO_NATIVE") == "1" || Environment.GetEnvironmentVariable("CELESTE_ECHO_SHARED") == "1")
                            : name == "StreamingPlayback" ? (object)settings.StreamingPlayback : WebSettingsSchema.Readers[name](settings));
                    }).ConfigureAwait(false);

                case "audioSettings":
                    return await RunOnUiAsync(() => _owner.WebAudioSettingsAsync(msg)).ConfigureAwait(false);

                case "settings":
                    return await RunOnUiAsync(() => _owner.WebSettingsAsync(msg, this)).ConfigureAwait(false);

                case "update":
                {
                    // 直达命令：与 settings(operation:'update') 复用同一条 WebUpdateService 链路。
                    var updateArgs = new Dictionary<string, object?>(StringComparer.Ordinal) { ["operation"] = "update" };
                    if (msg.ValueKind == JsonValueKind.Object)
                        foreach (JsonProperty prop in msg.EnumerateObject())
                            if (prop.Name is not ("operation" or "kind" or "version" or "requestId" or "command"))
                                updateArgs[prop.Name] = prop.Value;
                    using JsonDocument updateDoc = JsonDocument.Parse(JsonSerializer.Serialize(updateArgs, JsonOptions));
                    return await RunOnUiAsync(() => _owner.WebSettingsAsync(updateDoc.RootElement, this)).ConfigureAwait(false);
                }

                case "sources":
                    return await RunOnUiAsync(() => _owner.WebSourcesAsync(msg)).ConfigureAwait(false);

                case "home":
                    return await RunOnUiAsync(() => _owner.WebHomeAsync(msg)).ConfigureAwait(false);

                case "browse":
                    return await RunOnUiAsync(() => _owner.WebBrowseAsync(msg, this)).ConfigureAwait(false);

                case "tags":
                    if (msg.TryGetProperty("operation", out var tagOperation) && tagOperation.GetString() == "addPaths")
                        return await AddTagPathsAsync(msg).ConfigureAwait(false);
                    return await RunOnUiAsync(async () =>
                    {
                        var result = await _owner.WebTagsAsync(msg, _trackIndex);
                        if (result is TagRenameResult renamed)
                        {
                            foreach (var pair in renamed.remap)
                            {
                                if (_trackIndex.TryRemove(pair.Key, out var item)) _trackIndex[pair.Value] = item;
                                if (_tagWorkspace.TryRemove(pair.Key, out var local)) _tagWorkspace[pair.Value] = local;
                            }
                        }
                        return result;
                    }).ConfigureAwait(false);

                case "trackAction":
                    return await RunOnUiAsync(() => _owner.WebTrackActionAsync(msg, this)).ConfigureAwait(false);

                case "albumPlaylist":
                    return await RunOnUiAsync(() =>
                    {
                        string name = (msg.GetProperty("name").GetString() ?? "").Trim();
                        if (!NamedPlaylistStore.List().Contains(name)) throw new InvalidOperationException("Playlist no longer exists.");
                        var songs = msg.GetProperty("trackIds").EnumerateArray().Select(e => ResolveTrack(e.GetString())).ToArray();
                        if (songs.Length is < 1 or > 50000) throw new ArgumentException("Select 1-50000 tracks.");
                        NamedPlaylistStore.SaveSongs(name, NamedPlaylistStore.LoadSongs(name).Concat(songs.Select(t => t.PersistenceKey)).Distinct(StringComparer.OrdinalIgnoreCase));
                        PlaylistLibraryService.Refresh();
                        return new { accepted = true };
                    }).ConfigureAwait(false);

                case "queue":
                    return await RunOnUiAsync(() => _owner.WebQueue(msg)).ConfigureAwait(false);

                case "opra":
                    return await FluidEqService.OpraAsync(msg).ConfigureAwait(false);
                case "fluidEq":
                    return FluidEqService.Execute(msg);

                case "dsp":
                    return await RunOnUiAsync(() => _owner.WebDspAsync(msg)).ConfigureAwait(false);

                case "folders":
                    return await RunOnUiAsync(() => _owner.WebFoldersAsync(msg, this)).ConfigureAwait(false);

                case "more":
                    return await RunOnUiAsync(() => _owner.WebMore(msg)).ConfigureAwait(false);

                case "diagnostics":
                    return await RunOnUiAsync(() => _owner.WebDiagnosticsAsync(msg)).ConfigureAwait(false);

                case "genius":
                    return await GeniusSearchService.HandleAsync(msg).ConfigureAwait(false);

                case "shutdown":
                    return new { shuttingDown = true };

                default:
                    throw new InvalidOperationException("不支持的管道命令：" + command);
            }
        }

        // Explicit paths only: never expands the library or changes its folder configuration.
        private async Task<object> AddTagPathsAsync(JsonElement msg)
        {
            if (!msg.TryGetProperty("paths", out var input) || input.ValueKind != JsonValueKind.Array
                || input.GetArrayLength() is < 1 or > 20000)
                throw new ArgumentException("请提供 1–20,000 个文件或文件夹路径。");
            string[] paths = input.EnumerateArray().Select(p => p.GetString()
                ?? throw new ArgumentException("路径必须为文字。")).ToArray();
            var items = await Task.Run(() =>
            {
                var files = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (string raw in paths)
                {
                    if (!Path.IsPathFullyQualified(raw)) throw new ArgumentException("请使用绝对路径：" + raw);
                    string path = Path.GetFullPath(raw);
                    if (!File.Exists(path) && !Directory.Exists(path)) throw new IOException("路径不存在：" + path);
                    if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                        throw new ArgumentException("请直接选择实际文件夹或文件，不支持链接：" + path);
                    IEnumerable<string> candidates = Directory.Exists(path)
                        ? Directory.EnumerateFiles(path, "*", new EnumerationOptions
                        { RecurseSubdirectories = true, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.ReparsePoint })
                        : new[] { path };
                    foreach (string file in candidates)
                    {
                        if (!LibraryFolderScan.AudioExtensions.Contains(Path.GetExtension(file), StringComparer.OrdinalIgnoreCase)) continue;
                        files.Add(file);
                        if (files.Count > 20000) throw new ArgumentException("每个标签工作集最多 20,000 个文件，原工作集已保留。");
                    }
                }
                return files.Select(_owner.WebTagFromPath).ToArray();
            }).ConfigureAwait(false);
            string[] ids = items.Select(WebTrackIdentity.Of).ToArray();
            if (_tagWorkspace.Keys.Union(ids, StringComparer.Ordinal).Count() > 20000)
                throw new ArgumentException("每个标签工作集最多 20,000 个文件，原工作集已保留。");
            for (int i = 0; i < items.Length; i++)
            {
                _tagWorkspace[ids[i]] = items[i];
                _trackIndex[ids[i]] = items[i];
            }
            var listMsg = JsonSerializer.SerializeToElement(new { operation = "list", scopeIds = ids, all = true });
            object payload = await RunOnUiAsync(() => _owner.WebTagsAsync(listMsg, _trackIndex)).ConfigureAwait(false);
            var rows = JsonSerializer.SerializeToElement(payload, JsonOptions).GetProperty("rows").Clone();
            return new { ids, rows };
        }

        private async Task<object> BuildLibraryPayloadAsync()
        {
            var (tracks, albums) = await RunOnUiAsync(() =>
            {
                PlaylistItem[] all = _owner.WebAllTracks();
                WebAlbumEntry[] alb = _owner.WebAlbums(all);
                return (all, alb);
            }).ConfigureAwait(false);

            _trackIndex.Clear();
            foreach (var entry in _tagWorkspace) _trackIndex[entry.Key] = entry.Value;
            var paths = new List<string>(tracks.Length);
            foreach (var item in tracks)
            {
                string id = WebTrackIdentity.Of(item);
                _trackIndex[id] = item;
                if (!string.IsNullOrWhiteSpace(item.FilePath)) paths.Add(item.FilePath);
            }

            // 直接复用 P2 统一 SQLite 元数据索引（零磁盘重开）
            var metaBatch = UnifiedMetadataCache.GetCachedBatch(paths);
            // 若有尚未写入统一元数据索引的本地曲目，或 ALAC/M4A 缺少真实位深/采样率（TagLib# 旧缓存），后台秒级补齐。
            var missingSpecPaths = new List<string>();
            foreach (var p in paths)
            {
                if (!metaBatch.TryGetValue(p, out var snap) ||
                    (UnifiedMetadataCache.IsM4aOrAlac(p, snap.Codec) && (snap.BitsPerSample <= 0 || snap.SampleRate < 8000)))
                {
                    missingSpecPaths.Add(p);
                }
            }
            if (missingSpecPaths.Count > 0) ScheduleAudioSpecsBackfill(missingSpecPaths);
            // 收藏状态整表只读一次，避免逐首查盘（与 WebHomeService 的 PersistenceKey 口径一致）。
            var statsBatch = TrackStatsStore.Load();
            var trackDtos = new object[tracks.Length];
            for (int i = 0; i < tracks.Length; i++)
            {
                var t = tracks[i];
                string id = WebTrackIdentity.Of(t);
                metaBatch.TryGetValue(t.FilePath ?? string.Empty, out var meta);
                var stats = TryGetTrackStats(statsBatch, t);
                trackDtos[i] = new
                {
                    id,
                    title = t.Title ?? string.Empty,
                    artist = t.Artist ?? string.Empty,
                    album = t.Album ?? string.Empty,
                    albumArtist = t.AlbumArtist ?? string.Empty,
                    duration = t.Duration.TotalSeconds,
                    trackNumber = t.Track,
                    discNumber = (int)t.Disc,
                    year = t.Year,
                    genre = t.Genre ?? string.Empty,
                    filePath = t.FilePath ?? string.Empty,
                    codec = !string.IsNullOrWhiteSpace(meta?.Codec)
                        ? meta!.Codec
                        : InferCodecFromPath(t.FilePath),
                    bits = meta?.BitsPerSample ?? 0,
                    sampleRate = meta?.SampleRate ?? 0,
                    bitrate = meta?.BitrateKbps ?? 0,
                    isFavorite = stats?.IsFavorite ?? false,
                    rating = stats != null && stats.Rating > 0 ? stats.Rating : t.Rating,
                    playCount = stats?.PlayCount ?? 0,
                    lastPlayedUtc = stats?.LastPlayedUtc?.ToString("O") ?? string.Empty,
                    sourceName = t.SourceName ?? string.Empty
                };
            }

            return new
            {
                trackCount = tracks.Length,
                albumCount = albums.Length,
                tracks = trackDtos,
                albums
            };
        }

        private static bool IsTrackFavorite(Dictionary<string, TrackStatsEntry> stats, PlaylistItem track)
            => TryGetTrackStats(stats, track)?.IsFavorite ?? false;

        private int _specBackfillRunning;

        private void ScheduleAudioSpecsBackfill(List<string> missingPaths)
        {
            if (Interlocked.CompareExchange(ref _specBackfillRunning, 1, 0) != 0) return;
            Task.Run(() =>
            {
                try
                {
                    int probed = 0;
                    foreach (string path in missingPaths)
                    {
                        if (_disposed || _cts.IsCancellationRequested) break;
                        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) continue;
                        try
                        {
                            if (UnifiedMetadataCache.IsM4aOrAlac(path, null) &&
                                UnifiedMetadataCache.TryReadAlacSpecificConfig(path, out int ab, out int asr, out int ach, out int akbps))
                            {
                                UnifiedMetadataCache.UpdateAudioSpecs(path, asr, ab, akbps, ach, "alac");
                            }
                            else
                            {
                                UnifiedMetadataCache.GetOrRead(path);
                            }
                            probed++;
                        }
                        catch { }
                        if (probed > 0 && probed % 400 == 0)
                        {
                            PushEvent("library.updated");
                            Thread.Sleep(15);
                        }
                    }
                    if (probed > 0 && !_disposed && !_cts.IsCancellationRequested)
                        PushEvent("library.updated");
                }
                catch (Exception ex) { StartupLog.WriteException("PipeBridge.SpecsBackfill", ex); }
                finally { Interlocked.Exchange(ref _specBackfillRunning, 0); }
            });
        }

        private static string InferCodecFromPath(string? filePath)
        {
            if (string.IsNullOrWhiteSpace(filePath)) return string.Empty;
            string ext = Path.GetExtension(filePath).TrimStart('.').ToUpperInvariant();
            return ext switch
            {
                "FLAC" => "FLAC",
                "WAV" => "WAV",
                "DSF" => "DSF",
                "DFF" => "DFF",
                "MP3" => "MP3",
                "M4A" => "M4A",
                "MP4" => "MP4",
                "AAC" => "AAC",
                "OGG" => "OGG",
                "OPUS" => "OPUS",
                "APE" => "APE",
                "WV" => "WV",
                "TTA" => "TTA",
                "AIFF" or "AIF" => "AIFF",
                "WMA" => "WMA",
                "MPC" => "MPC",
                "TAK" => "TAK",
                "ALAC" => "ALAC",
                _ => ext
            };
        }

        private static TrackStatsEntry? TryGetTrackStats(Dictionary<string, TrackStatsEntry> stats, PlaylistItem track)
        {
            string key = track.PersistenceKey;
            if (string.IsNullOrWhiteSpace(key)) return null;
            try
            {
                return stats.TryGetValue(Path.GetFullPath(key), out var entry) ? entry : null;
            }
            catch (ArgumentException)
            {
                return null;
            }
        }

        private async Task<string?> ResolveCoverPathAsync(string trackId, int size)
        {
            if (string.IsNullOrWhiteSpace(trackId)) return null;
            string cacheKey = $"{trackId}|{size}";
            if (_coverCache.TryGetValue(cacheKey, out string? hit))
            {
                if (!string.IsNullOrEmpty(hit) && File.Exists(hit)) return hit;
                if (hit == "") return null;
            }

            string? audioPath = null;
            if (_trackIndex.TryGetValue(trackId, out var item))
            {
                audioPath = item.FilePath;
            }
            else
            {
                audioPath = await RunOnUiAsync(() => _owner.WebFolderCoverPath(trackId)).ConfigureAwait(false);
            }

            if (string.IsNullOrWhiteSpace(audioPath) || !File.Exists(audioPath))
            {
                _coverCache[cacheKey] = "";
                return null;
            }

            byte[]? bytes = await Task.Run(() => _owner.ExtractCoverBytes(audioPath)).ConfigureAwait(false);
            string? cachedFile = await CoverCacheService.GetAsync(bytes, CoverCacheService.ForWebSize(size)).ConfigureAwait(false);
            _coverCache[cacheKey] = cachedFile ?? "";
            return cachedFile;
        }

        private async Task PushPlaybackStateAsync(bool force)
        {
            var snapshot = await RunOnUiAsync(() => _owner.PlaybackStateSource.Capture()).ConfigureAwait(false);
            if (!force && Equals(snapshot, _lastState)) return;
            _lastState = snapshot;
            SendEnvelope(new { kind = "celeste.state", version = 1, state = snapshot });
        }

        private PlaylistItem ResolveTrack(string? id)
        {
            if (!string.IsNullOrWhiteSpace(id) && _trackIndex.TryGetValue(id, out var item)) return item;
            if (!string.IsNullOrWhiteSpace(id))
            {
                foreach (var t in _owner.WebAllTracks())
                {
                    string tid = WebTrackIdentity.Of(t);
                    _trackIndex[tid] = t;
                    if (string.Equals(tid, id, StringComparison.Ordinal)) return t;
                }
                if (_owner.ResolveSourceTrack(id) is PlaylistItem remote) return remote;
                if (_owner.WebFolderCoverPath(id) is string folderPath && File.Exists(folderPath))
                    return _owner.WebTagFromPath(folderPath);
            }
            throw new InvalidOperationException("曲目已不在当前曲库中，请稍后重试。");
        }

        private Task RunOnUiAsync(Action action)
        {
            var tcs = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            if (!_owner.DispatcherQueue.TryEnqueue(() =>
            {
                try { action(); tcs.TrySetResult(true); }
                catch (Exception ex) { tcs.TrySetException(ex); }
            }))
            {
                tcs.TrySetException(new InvalidOperationException("后台主线程已退出。"));
            }
            return tcs.Task;
        }

        private Task<T> RunOnUiAsync<T>(Func<T> func)
        {
            var tcs = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
            if (!_owner.DispatcherQueue.TryEnqueue(() =>
            {
                try { tcs.TrySetResult(func()); }
                catch (Exception ex) { tcs.TrySetException(ex); }
            }))
            {
                tcs.TrySetException(new InvalidOperationException("后台主线程已退出。"));
            }
            return tcs.Task;
        }

        private Task<T> RunOnUiAsync<T>(Func<Task<T>> func)
        {
            var tcs = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
            if (!_owner.DispatcherQueue.TryEnqueue(async () =>
            {
                try { tcs.TrySetResult(await func().ConfigureAwait(true)); }
                catch (Exception ex) { tcs.TrySetException(ex); }
            }))
            {
                tcs.TrySetException(new InvalidOperationException("后台主线程已退出。"));
            }
            return tcs.Task;
        }

        private void SendEnvelope(object payload)
        {
            string json = JsonSerializer.Serialize(payload, JsonOptions);
            lock (_writerGate)
            {
                _outbound?.Writer.TryWrite(json);
            }
        }

        private void ClearActiveWriter()
        {
            lock (_writerGate)
            {
                _outbound?.Writer.TryComplete();
                _outbound = null;
                _clientReady = false;
                _lastState = null;
            }
        }

        private static double Finite(JsonElement msg, string key)
            => msg.TryGetProperty(key, out var p) && p.TryGetDouble(out double v) && double.IsFinite(v) ? v : 0;

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            try { _cts.Cancel(); } catch { }
            ClearActiveWriter();
            _cts.Dispose();
        }
    }
}
