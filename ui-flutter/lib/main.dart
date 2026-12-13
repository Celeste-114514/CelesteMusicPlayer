import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import 'bridge/pipe_client.dart';
import 'models/library_models.dart';
import 'pages/home_page.dart';
import 'pages/library_pages.dart';
import 'pages/search_settings_pages.dart';
import 'theme/symfonium_theme.dart';
import 'widgets/symfonium_widgets.dart';
import 'window/window_controls.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CelesteFlutterApp());
}

class CelesteFlutterApp extends StatefulWidget {
  const CelesteFlutterApp({super.key});

  @override
  State<CelesteFlutterApp> createState() => _CelesteFlutterAppState();
}

class _CelesteFlutterAppState extends State<CelesteFlutterApp> {
  ThemeMode _themeMode = ThemeMode.dark;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Celeste Music Player',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: SymfoniumPalette.buildTheme(Brightness.light),
      darkTheme: SymfoniumPalette.buildTheme(Brightness.dark),
      home: SymfoniumShell(
        isDark: _themeMode == ThemeMode.dark,
        onToggleTheme: () => setState(() {
          _themeMode = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
        }),
      ),
    );
  }
}

/// 路由页面栈节点，支持从主页/媒体库/搜索层层钻取并逐级返回。
sealed class _NavPage {
  const _NavPage();
}

class _CategoryPage extends _NavPage {
  final LibraryCategory category;
  const _CategoryPage(this.category);
}

class _AlbumDetailRoute extends _NavPage {
  final AlbumGroup album;
  const _AlbumDetailRoute(this.album);
}

class _ArtistDetailRoute extends _NavPage {
  final ArtistGroup artist;
  const _ArtistDetailRoute(this.artist);
}

class _GenreDetailRoute extends _NavPage {
  final GenreGroup genre;
  const _GenreDetailRoute(this.genre);
}

class _TrackSubsetRoute extends _NavPage {
  final String title;
  final List<TrackItem> tracks;
  const _TrackSubsetRoute(this.title, this.tracks);
}

class SymfoniumShell extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;

  const SymfoniumShell({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  @override
  State<SymfoniumShell> createState() => _SymfoniumShellState();
}

class _SymfoniumShellState extends State<SymfoniumShell> {
  final CelestePipeClient _client = CelestePipeClient();
  StreamSubscription<Map<String, dynamic>>? _eventSub;

  // 严格对齐 Symfonium 左侧 4 图标导航轨：0=主页, 1=媒体库, 2=搜索, 3=设置
  int _navIndex = 0;
  final List<_NavPage> _pageStack = [];
  String? _settingsInitialSubPage;

  bool _connecting = true;
  String _statusText = '正在连接 C# 无窗口后台…';

  List<TrackItem> _tracks = const [];
  List<AlbumGroup> _albums = const [];
  List<ArtistGroup> _albumArtists = const [];
  List<ArtistGroup> _allArtists = const [];
  List<GenreGroup> _genres = const [];
  List<YearGroup> _years = const [];
  List<FolderGroup> _folders = const [];

  // 主页稳定抽样列表
  List<AlbumGroup> _homeRecent = const [];
  List<AlbumGroup> _homeRediscover = const [];
  List<AlbumGroup> _homeLastPlayed = const [];
  List<ArtistGroup> _homeRandomArtists = const [];
  List<AlbumGroup> _homeRandomAlbums = const [];
  List<TrackItem> _homeMostPlayed = const [];

  final HomeSectionConfig _homeConfig = HomeSectionConfig();
  LivePlaybackState _playback = const LivePlaybackState();
  Map<String, dynamic>? _audioReadout;

  Color? _dynamicBarFill;
  Color? _dynamicBarAccent;
  String _lastColorTrackId = '';

  @override
  void initState() {
    super.initState();
    _initConnection();
  }

  Future<void> _initConnection() async {
    setState(() {
      _connecting = true;
      _statusText = '正在连接 C# 无窗口后台…';
    });

    final ok = await _client.connect(enableEchoNative: true);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _connecting = false;
        _statusText = '未找到可连接的 C# 后台（请确认 CelesteMusicPlayer.exe 已就绪）';
      });
      return;
    }

    await _eventSub?.cancel();
    _eventSub = _client.events.listen((event) {
      if (!mounted) return;
      if (event['kind'] == 'celeste.state' && event['state'] is Map) {
        final next = LivePlaybackState.fromSnapshot(Map<String, dynamic>.from(event['state'] as Map));
        setState(() => _playback = next);
        if (next.trackId.isNotEmpty && next.trackId != _lastColorTrackId) {
          _lastColorTrackId = next.trackId;
          _extractDynamicBarColor(next.trackId);
        }
      }
    });

    final ready = await _client.sendCommand('ready');
    if (!mounted) return;
    if (ready['ok'] == true && ready['data'] is Map) {
      _applyLibraryData(Map<String, dynamic>.from(ready['data'] as Map));
    }
    await _refreshAudioReadout();
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _statusText = '已连接 · ${_tracks.length} 首曲目 · ${_albums.length} 张专辑';
    });
  }

  Future<void> _refreshAudioReadout() async {
    final readout = await _client.sendCommand('audioReadout');
    if (mounted && readout['ok'] == true && readout['data'] is Map) {
      setState(() => _audioReadout = Map<String, dynamic>.from(readout['data'] as Map));
    }
  }

  void _applyLibraryData(Map<String, dynamic> data) {
    final rawTracks = (data['tracks'] as List?) ?? const [];
    final tracks = rawTracks
        .whereType<Map>()
        .map((m) => TrackItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    // 1. 聚合专辑
    final albumMap = <String, List<TrackItem>>{};
    for (final t in tracks) {
      final key = t.album.isEmpty ? '未知专辑' : t.album;
      albumMap.putIfAbsent(key, () => []).add(t);
    }
    final albums = albumMap.entries.map((e) {
      final list = e.value..sort((a, b) => a.trackNumber.compareTo(b.trackNumber));
      final first = list.first;
      return AlbumGroup(
        name: e.key,
        artist: first.displayArtist,
        year: first.year,
        coverTrackId: first.id,
        tracks: list,
      );
    }).toList();

    // 2. 聚合专辑艺术家 & 所有艺术家
    List<ArtistGroup> buildArtists(String Function(TrackItem) keyOf) {
      final tMap = <String, List<TrackItem>>{};
      final aMap = <String, List<AlbumGroup>>{};
      for (final t in tracks) {
        final name = keyOf(t).trim().isEmpty ? '未知艺术家' : keyOf(t).trim();
        tMap.putIfAbsent(name, () => []).add(t);
      }
      for (final al in albums) {
        final name = al.artist.trim().isEmpty ? '未知艺术家' : al.artist.trim();
        aMap.putIfAbsent(name, () => []).add(al);
      }
      final result = tMap.entries.map((e) {
        final ts = e.value;
        final als = aMap[e.key] ?? const <AlbumGroup>[];
        return ArtistGroup(
          name: e.key,
          coverTrackId: als.isNotEmpty ? als.first.coverTrackId : ts.first.id,
          albums: als,
          tracks: ts,
        );
      }).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return result;
    }

    final albumArtists = buildArtists((t) => t.displayArtist);
    final allArtists = buildArtists((t) => t.artist);

    // 3. 聚合流派
    final genreTrackMap = <String, List<TrackItem>>{};
    for (final t in tracks) {
      if (t.genre.trim().isEmpty) continue;
      for (final raw in t.genre.split(RegExp(r'[;,/]'))) {
        final g = raw.trim();
        if (g.isNotEmpty) {
          genreTrackMap.putIfAbsent(g, () => []).add(t);
        }
      }
    }
    final genres = genreTrackMap.entries.map((e) {
      final ts = e.value;
      final albumNames = ts.map((t) => t.album).toSet();
      final gAlbums = albums.where((a) => albumNames.contains(a.name)).toList();
      final coverIds = <String>[];
      for (final a in gAlbums) {
        if (a.coverTrackId.isNotEmpty && !coverIds.contains(a.coverTrackId)) {
          coverIds.add(a.coverTrackId);
          if (coverIds.length >= 4) break;
        }
      }
      if (coverIds.isEmpty && ts.isNotEmpty) coverIds.add(ts.first.id);
      return GenreGroup(name: e.key, coverTrackIds: coverIds, albums: gAlbums, tracks: ts);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    // 4. 聚合年份
    final yearMap = <int, List<TrackItem>>{};
    for (final t in tracks) {
      if (t.year > 1900) {
        yearMap.putIfAbsent(t.year, () => []).add(t);
      }
    }
    final years = yearMap.entries.map((e) {
      final ts = e.value;
      final names = ts.map((t) => t.album).toSet();
      final yAlbums = albums.where((a) => names.contains(a.name)).toList();
      return YearGroup(year: e.key, coverTrackId: ts.first.id, albums: yAlbums, tracks: ts);
    }).toList()
      ..sort((a, b) => b.year.compareTo(a.year));

    // 5. 聚合文件夹
    final folderMap = <String, List<TrackItem>>{};
    for (final t in tracks) {
      folderMap.putIfAbsent(t.folderPath, () => []).add(t);
    }
    final folders = folderMap.entries.map((e) {
      final parts = e.key.split('\\');
      final name = parts.isNotEmpty ? parts.last : e.key;
      return FolderGroup(path: e.key, displayName: name, coverTrackId: e.value.first.id, tracks: e.value);
    }).toList()
      ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));

    // 6. 主页稳定区块抽样
    final rng = Random(42);
    final shuffledAlbums = List<AlbumGroup>.from(albums)..shuffle(rng);
    final shuffledArtists = List<ArtistGroup>.from(albumArtists)..shuffle(rng);

    setState(() {
      _tracks = tracks;
      _albums = albums;
      _albumArtists = albumArtists;
      _allArtists = allArtists;
      _genres = genres;
      _years = years;
      _folders = folders;

      _homeRecent = albums.reversed.take(16).toList();
      _homeRediscover = shuffledAlbums.take(10).toList();
      _homeLastPlayed = albums.take(6).toList();
      _homeRandomArtists = shuffledArtists.take(12).toList();
      _homeRandomAlbums = shuffledAlbums.skip(10).take(12).toList();
      _homeMostPlayed = tracks.take(8).toList();
    });
  }

  Future<void> _extractDynamicBarColor(String trackId) async {
    final path = await _client.resolveCoverPath(trackId, size: 240);
    if (!mounted || path == null || !File(path).existsSync()) return;
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: FileImage(File(path)),
        brightness: widget.isDark ? Brightness.dark : Brightness.light,
      );
      if (!mounted) return;
      setState(() {
        _dynamicBarFill = widget.isDark
            ? scheme.primaryContainer.withValues(alpha: 0.92)
            : scheme.primaryContainer;
        _dynamicBarAccent = scheme.primary;
      });
    } catch (_) {}
  }

  void _pushPage(_NavPage page) => setState(() => _pageStack.add(page));
  void _popPage() {
    if (_pageStack.isNotEmpty) setState(() => _pageStack.removeLast());
  }

  void _switchTab(int idx, {String? settingsSub}) {
    setState(() {
      _navIndex = idx;
      _pageStack.clear();
      _settingsInitialSubPage = settingsSub;
    });
  }

  void _openArtistByName(String name) {
    final lower = name.trim().toLowerCase();
    final found = _albumArtists.where((a) => a.name.toLowerCase() == lower).firstOrNull ??
        _allArtists.where((a) => a.name.toLowerCase() == lower).firstOrNull;
    if (found != null) {
      _pushPage(_ArtistDetailRoute(found));
    }
  }

  Future<void> _playTracks(List<TrackItem> list) async {
    if (list.isEmpty) return;
    await _client.sendCommand('playAll', {'trackIds': list.map((t) => t.id).toList()});
  }

  Future<void> _playTrack(TrackItem track) async {
    await _client.sendCommand('playTrack', {'trackId': track.id});
  }

  Future<void> _playShuffleTracks() async {
    if (_tracks.isEmpty) return;
    final copy = List<TrackItem>.from(_tracks)..shuffle(Random());
    await _playTracks(copy.take(200).toList());
  }

  Future<void> _playShuffleAlbum() async {
    if (_albums.isEmpty) return;
    final album = _albums[Random().nextInt(_albums.length)];
    await _playTracks(album.tracks);
  }

  Future<void> _playYearMix() async {
    final withYear = _tracks.where((t) => t.year >= 1950).toList();
    if (withYear.isEmpty) {
      await _playShuffleTracks();
      return;
    }
    final chosenYear = withYear[Random().nextInt(withYear.length)].year;
    final pool = withYear.where((t) => (t.year - chosenYear).abs() <= 5).toList()..shuffle(Random());
    await _playTracks(pool.take(150).toList());
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.isDark ? SymfoniumPalette.dark : SymfoniumPalette.light;
    return Scaffold(
      backgroundColor: p.bg,
      body: Row(
        children: [
          _buildLeftRail(p),
          Expanded(
            child: Column(
              children: [
                CelesteTitleBar(
                  iconColor: p.onBg.withValues(alpha: 0.78),
                  hoverBg: p.surfaceHigh,
                  height: 34,
                ),
                Expanded(child: _buildBody(p)),
                SymfoniumFloatingBar(
                  palette: p,
                  client: _client,
                  playback: _playback,
                  dynamicBarFill: _dynamicBarFill,
                  dynamicBarAccent: _dynamicBarAccent,
                  onTogglePlay: () => _client.sendCommand('togglePlay'),
                  onPrevious: () => _client.sendCommand('previous'),
                  onNext: () => _client.sendCommand('next'),
                  onSeekSeconds: (sec) => _client.sendCommand('seek', {'positionSeconds': sec}),
                  onVolumeChanged: (v) {
                    setState(() {
                      _playback = LivePlaybackState(
                        isPlaying: _playback.isPlaying,
                        title: _playback.title,
                        artist: _playback.artist,
                        album: _playback.album,
                        trackId: _playback.trackId,
                        positionSeconds: _playback.positionSeconds,
                        durationSeconds: _playback.durationSeconds,
                        volume: v,
                        isFavorite: _playback.isFavorite,
                      );
                    });
                    _client.sendCommand('setVolume', {'volume': v.round()});
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 严格对齐 Symfonium 左侧 64px 4 图标导航轨（顶部：主页 / 媒体库 / 搜索；底部：设置）。
  Widget _buildLeftRail(SymfoniumPalette p) {
    Widget railBtn(int idx, IconData icon, IconData activeIcon, String tooltip) {
      final selected = _navIndex == idx;
      return Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _switchTab(idx),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: selected ? p.tonal.withValues(alpha: 0.55) : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              selected ? activeIcon : icon,
              size: 21,
              color: selected ? p.onBg : p.muted,
            ),
          ),
        ),
      );
    }

    return Container(
      width: 64,
      color: p.rail,
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => CelesteWindowControls.startDrag(),
                onDoubleTap: () => CelesteWindowControls.toggleMaximize(),
                child: const SizedBox(width: 64, height: 34),
              ),
              const SizedBox(height: 10),
              railBtn(0, Icons.home_outlined, Icons.home_rounded, '主页'),
              const SizedBox(height: 28),
              railBtn(1, Icons.library_music_outlined, Icons.library_music_rounded, '媒体库'),
              const SizedBox(height: 28),
              railBtn(2, Icons.search_rounded, Icons.saved_search_rounded, '搜索'),
            ],
          ),
          railBtn(3, Icons.settings_outlined, Icons.settings_rounded, '设置'),
        ],
      ),
    );
  }

  Widget _buildBody(SymfoniumPalette p) {
    if (_connecting) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: p.accent),
            const SizedBox(height: 16),
            Text(_statusText, style: TextStyle(color: p.muted, fontSize: 13)),
          ],
        ),
      );
    }

    if (!_client.isConnected) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link_off_rounded, size: 42, color: p.muted),
            const SizedBox(height: 12),
            Text(_statusText, style: TextStyle(color: p.onBg, fontSize: 14)),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: _initConnection, child: const Text('重新连接 C# 后台')),
          ],
        ),
      );
    }

    if (_pageStack.isNotEmpty) {
      return _buildStackedPage(p, _pageStack.last);
    }

    switch (_navIndex) {
      case 0:
        return SymfoniumHomePage(
          palette: p,
          client: _client,
          config: _homeConfig,
          recentAlbums: _homeRecent,
          rediscoverAlbums: _homeRediscover,
          lastPlayedAlbums: _homeLastPlayed,
          randomArtists: _homeRandomArtists,
          randomAlbums: _homeRandomAlbums,
          mostPlayedTracks: _homeMostPlayed,
          currentTrackId: _playback.trackId,
          onOpenLibrary: () => _switchTab(1),
          onOpenAudioSettings: () => _switchTab(3, settingsSub: 'playback'),
          onOpenInterfaceSettings: () => _switchTab(3, settingsSub: 'interface'),
          onShuffleTracks: _playShuffleTracks,
          onShuffleAlbum: _playShuffleAlbum,
          onYearMix: _playYearMix,
          onOpenAllAlbums: () => _pushPage(const _CategoryPage(LibraryCategory.albums)),
          onOpenAllArtists: () => _pushPage(const _CategoryPage(LibraryCategory.albumArtists)),
          onOpenAllTracks: () => _pushPage(const _CategoryPage(LibraryCategory.tracks)),
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayAlbum: (al) => _playTracks(al.tracks),
          onOpenArtist: (ar) => _pushPage(_ArtistDetailRoute(ar)),
          onPlayTrack: _playTrack,
        );
      case 1:
        return LibraryHubPage(
          palette: p,
          onSelectCategory: (cat) => _pushPage(_CategoryPage(cat)),
        );
      case 2:
        return SymfoniumSearchPage(
          palette: p,
          client: _client,
          tracks: _tracks,
          albums: _albums,
          artists: _albumArtists,
          genres: _genres,
          currentTrackId: _playback.trackId,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onOpenArtist: (ar) => _pushPage(_ArtistDetailRoute(ar)),
          onPlayTrack: _playTrack,
        );
      default:
        return SymfoniumSettingsPage(
          palette: p,
          isDark: widget.isDark,
          onToggleTheme: widget.onToggleTheme,
          homeConfig: _homeConfig,
          onHomeConfigChanged: () => setState(() {}),
          audioReadout: _audioReadout,
          onRefreshAudioReadout: _refreshAudioReadout,
          trackCount: _tracks.length,
          albumCount: _albums.length,
          initialSubPage: _settingsInitialSubPage,
        );
    }
  }

  Widget _buildStackedPage(SymfoniumPalette p, _NavPage route) {
    return switch (route) {
      _AlbumDetailRoute(:final album) => AlbumDetailPage(
          palette: p,
          client: _client,
          album: album,
          moreByArtist: _albums
              .where((a) => a.artist.toLowerCase() == album.artist.toLowerCase() && a.name != album.name)
              .take(12)
              .toList(),
          currentTrackId: _playback.trackId,
          onBack: _popPage,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onOpenArtistName: _openArtistByName,
          onPlayTrack: _playTrack,
          onPlayTracks: _playTracks,
        ),
      _ArtistDetailRoute(:final artist) => ArtistDetailPage(
          palette: p,
          client: _client,
          artist: artist,
          currentTrackId: _playback.trackId,
          onBack: _popPage,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayTrack: _playTrack,
          onPlayTracks: _playTracks,
        ),
      _GenreDetailRoute(:final genre) => AlbumsGridPage(
          palette: p,
          client: _client,
          albums: genre.albums,
          title: '流派 · ${genre.name}',
          onBack: _popPage,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayAlbum: (al) => _playTracks(al.tracks),
          onPlayTracks: _playTracks,
        ),
      _TrackSubsetRoute(:final title, :final tracks) => TracksListPage(
          palette: p,
          client: _client,
          tracks: tracks,
          title: title,
          currentTrackId: _playback.trackId,
          onBack: _popPage,
          onPlayTrack: _playTrack,
          onPlayTracks: _playTracks,
        ),
      _CategoryPage(:final category) => _buildCategoryPage(p, category),
    };
  }

  Widget _buildCategoryPage(SymfoniumPalette p, LibraryCategory cat) {
    switch (cat) {
      case LibraryCategory.albums:
        return AlbumsGridPage(
          palette: p,
          client: _client,
          albums: _albums,
          onBack: _popPage,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayAlbum: (al) => _playTracks(al.tracks),
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.albumArtists:
        return ArtistsGridPage(
          palette: p,
          client: _client,
          artists: _albumArtists,
          title: '专辑艺术家',
          onBack: _popPage,
          onOpenArtist: (ar) => _pushPage(_ArtistDetailRoute(ar)),
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.allArtists:
        return ArtistsGridPage(
          palette: p,
          client: _client,
          artists: _allArtists,
          title: '所有艺术家',
          onBack: _popPage,
          onOpenArtist: (ar) => _pushPage(_ArtistDetailRoute(ar)),
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.genres:
        return GenresGridPage(
          palette: p,
          client: _client,
          genres: _genres,
          onBack: _popPage,
          onOpenGenre: (g) => _pushPage(_GenreDetailRoute(g)),
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.tracks:
        return TracksListPage(
          palette: p,
          client: _client,
          tracks: _tracks,
          currentTrackId: _playback.trackId,
          onBack: _popPage,
          onPlayTrack: _playTrack,
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.years:
        return SimpleGroupGridPage<YearGroup>(
          palette: p,
          client: _client,
          title: '年份',
          icon: Icons.calendar_today_outlined,
          items: _years,
          labelOf: (y) => '${y.year}',
          subLabelOf: (y) => '${y.albums.length} 张专辑 · ${y.tracks.length} 首曲目',
          coverIdOf: (y) => y.coverTrackId,
          onBack: _popPage,
          onOpenItem: (y) => _pushPage(_TrackSubsetRoute('${y.year} 年曲目', y.tracks)),
        );
      case LibraryCategory.files:
        return SimpleGroupGridPage<FolderGroup>(
          palette: p,
          client: _client,
          title: '文件',
          icon: Icons.folder_outlined,
          items: _folders,
          labelOf: (f) => f.displayName,
          subLabelOf: (f) => '${f.tracks.length} 首曲目 · ${f.path}',
          coverIdOf: (f) => f.coverTrackId,
          onBack: _popPage,
          onOpenItem: (f) => _pushPage(_TrackSubsetRoute(f.displayName, f.tracks)),
        );
      case LibraryCategory.compilations:
        final comp = _albums.where((a) {
          final lower = a.artist.toLowerCase();
          return lower.contains('various') || lower.contains('群星') || lower.contains('合辑');
        }).toList();
        return AlbumsGridPage(
          palette: p,
          client: _client,
          albums: comp.isNotEmpty ? comp : _albums.where((a) => a.tracks.map((t) => t.artist).toSet().length > 2).toList(),
          title: '合辑',
          onBack: _popPage,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayAlbum: (al) => _playTracks(al.tracks),
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.playlists:
      case LibraryCategory.internetRadio:
      case LibraryCategory.composers:
      case LibraryCategory.labels:
        final label = switch (cat) {
          LibraryCategory.playlists => '播放列表',
          LibraryCategory.internetRadio => '网络收音机',
          LibraryCategory.composers => '作曲家',
          LibraryCategory.labels => '音乐厂牌',
          _ => '媒体库',
        };
        return Column(
          children: [
            SymfoniumSubHeader(palette: p, title: label, onBack: _popPage),
            Expanded(
              child: Center(
                child: Text('$label 将在下一阶段接入 C# 后台完整读写接口',
                    style: TextStyle(color: p.muted, fontSize: 13.5)),
              ),
            ),
          ],
        );
    }
  }
}
