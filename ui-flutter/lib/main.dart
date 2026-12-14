import 'pages/tag_editor_page.dart';
import 'pages/settings_subpages.dart';
import 'models/ui_profile.dart';
import 'widgets/track_context_menu.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'widgets/album_context_menu.dart';

import 'bridge/pipe_client.dart';
import 'models/library_models.dart';
import 'pages/home_page.dart';
import 'pages/folders_page.dart';
import 'pages/playlists_page.dart';
import 'pages/library_pages.dart';
import 'pages/now_playing_overlay.dart';
import 'pages/queue_drawer.dart';
import 'pages/search_settings_pages.dart';
import 'pages/dsp_page.dart';
import 'theme/motion_system.dart';
import 'theme/smooth_scroll.dart';
import 'theme/symfonium_theme.dart';
import 'widgets/symfonium_widgets.dart';
import 'widgets/auxiliary_dialogs.dart';
import 'widgets/celeste_dialog.dart';
import 'widgets/profile_material.dart';
import 'window/window_controls.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await UiProfileController.instance.load();
  runApp(const CelesteFlutterApp());
}

class CelesteFlutterApp extends StatefulWidget {
  const CelesteFlutterApp({super.key});

  @override
  State<CelesteFlutterApp> createState() => _CelesteFlutterAppState();
}

class _CelesteFlutterAppState extends State<CelesteFlutterApp> {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: UiProfileController.instance,
      builder: (context, _) {
        final c = UiProfileController.instance,
            profile = UiProfileController.instance.profile;
        final system = MediaQuery.platformBrightnessOf(context);
        final dark = profile.themeMode == 'system'
            ? system == Brightness.dark
            : profile.isDark;
        CelesteMotion.speedScale =
            profile.reducedMotion ? 0 : 1 / profile.motionSpeed;
        SymfoniumPalette palette(Brightness b) => SymfoniumPalette.fromProfile(
            profile.copyWith({
              'themeMode': b == Brightness.light
                  ? 'light'
                  : profile.themeMode == 'amoled'
                      ? 'amoled'
                      : 'dark'
            }),
            b,
            dynamicCoverSeed: c.dynamicCoverSeed);
        ThemeData themed(Brightness brightness) {
          final shape = RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(profile.cornerRadius));
          return palette(brightness).toTheme(brightness).copyWith(
              cardTheme: CardThemeData(shape: shape),
              dialogTheme: DialogThemeData(shape: shape),
              listTileTheme: ListTileThemeData(shape: shape),
              popupMenuTheme: PopupMenuThemeData(shape: shape));
        }

        return MaterialApp(
            title: 'Celeste Music Player',
            debugShowCheckedModeBanner: false,
            scrollBehavior: const CelesteSmoothScrollBehavior(),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            theme: themed(Brightness.light),
            darkTheme: themed(Brightness.dark),
            home: SymfoniumShell(
                isDark: dark,
                onToggleTheme: () =>
                    c.patch({'themeMode': dark ? 'light' : 'dark'})));
      });
}

/// 路由页面栈节点，支持从主页/媒体库/搜索层层钻取并逐级返回。
sealed class _NavPage {
  const _NavPage();
}

class _CategoryPage extends _NavPage {
  final LibraryCategory category;
  const _CategoryPage(this.category);
}

class _TagEditorRoute extends _NavPage {
  final List<TrackItem> initialTracks;
  const _TagEditorRoute(this.initialTracks);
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
  final IconData icon;
  const _TrackSubsetRoute(this.title, this.tracks,
      {this.icon = Icons.music_note_rounded});
}

class _AlbumSubsetRoute extends _NavPage {
  final String title;
  final List<AlbumGroup> albums;
  const _AlbumSubsetRoute(this.title, this.albums);
}

class _ArtistSubsetRoute extends _NavPage {
  final String title;
  final List<ArtistGroup> artists;
  const _ArtistSubsetRoute(this.title, this.artists);
}

class SymfoniumShell extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;
  final CelestePipeClient? client;

  const SymfoniumShell({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
    this.client,
  });

  @override
  State<SymfoniumShell> createState() => _SymfoniumShellState();
}

class _SymfoniumShellState extends State<SymfoniumShell> {
  late final CelestePipeClient _client = widget.client ?? CelestePipeClient();
  StreamSubscription<Map<String, dynamic>>? _eventSub;

  // 严格对齐 Symfonium 左侧 4 图标导航轨：0=主页, 1=媒体库, 2=搜索, 3=设置
  int _navIndex = 0;
  final List<_NavPage> _pageStack = [];
  PageTransitionKind _transitionKind = PageTransitionKind.tab;
  String? _settingsInitialSubPage;
  bool _showNowPlaying = false;
  bool _showQueueDrawer = false;
  Map<String, String> _backendAlbumIdToTitle = const {};

  bool _connecting = true;
  String _statusText = '正在连接 C# 无窗口后台…';
  bool _hasAvailableUpdate = false;
  String _availableUpdateVersion = '';
  String _notifiedUpdateVersion = '';

  List<TrackItem> _tracks = const [];
  List<AlbumGroup> _albums = const [];
  List<ArtistGroup> _albumArtists = const [];
  List<ArtistGroup> _allArtists = const [];
  List<GenreGroup> _genres = const [];
  List<YearGroup> _years = const [];
  List<FolderGroup> _folders = const [];
  int? _mediaSourceCount;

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

  // 首页随机推荐：会话级动态种子，仅在刷新曲库时重掷一次，页面重绘不抖动。
  Random _homeRng = Random();

  Color? _dynamicBarFill;
  Color? _dynamicBarAccent;
  String _lastColorTrackId = '';

  Timer? _sleepTimer;
  DateTime? _sleepEndTime;
  bool _sleepAfterCurrentTrack = false;
  String _sleepArmedTrackId = '';
  double _volumeBeforeMute = 100;

  @override
  void initState() {
    super.initState();
    AlbumViewState.instance.addListener(_albumViewsChanged);
    _initConnection();
  }

  void _albumViewsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initConnection() async {
    setState(() {
      _connecting = true;
      _statusText = '正在连接 C# 无窗口后台…';
    });

    // The audio console owns the persisted engine preference.
    final ok = await _client.connect(enableEchoNative: false);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _connecting = false;
        _statusText = '未找到可连接的 C# 后台（请确认 CelesteMusicPlayer.exe 已就绪）';
      });
      return;
    }

    await _eventSub?.cancel();
    _eventSub = _client.events.listen(_handleBridgeEvent);
    _sentDesktopThemeKey = null;

    final ready = await _client.sendCommand('ready');
    if (!mounted) return;
    if (ready['ok'] == true && ready['data'] is Map) {
      _applyLibraryData(Map<String, dynamic>.from(ready['data'] as Map));
    }
    await Future.wait([
      _refreshHomeStats(),
      _refreshBrowseStats(),
      _refreshAudioReadout(),
      _refreshMediaSources(),
    ]);
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _statusText = '已连接 · ${_tracks.length} 首曲目 · ${_albums.length} 张专辑';
    });
    if (UiProfileController.instance.profile.autoCheckUpdates) {
      // 启动静默检查：延迟 3 秒避开开屏高峰，网络异常一律吞掉，绝不打扰播放。
      _autoUpdateTimer?.cancel();
      _autoUpdateTimer = Timer(const Duration(seconds: 3), () async {
        if (!mounted || !_client.isConnected) return;
        try {
          await _client.sendCommand(
              'settings', {'operation': 'update', 'action': 'check'});
        } catch (_) {}
      });
    }
    if (_tracks.isEmpty) {
      _emptyReloadTimer?.cancel();
      _emptyReloadTimer = Timer(const Duration(milliseconds: 1200), () {
        if (mounted && _tracks.isEmpty) {
          _reloadLibraryFromBridge();
        }
      });
    }
  }

  Future<void> _reloadLibraryFromBridge() async {
    final res = await _client.sendCommand('library');
    if (!mounted) return;
    if (res['ok'] == true && res['data'] is Map) {
      _applyLibraryData(Map<String, dynamic>.from(res['data'] as Map));
      await Future.wait([
        _refreshHomeStats(),
        _refreshBrowseStats(),
        _refreshMediaSources(),
      ]);
      if (mounted) {
        setState(() {
          _statusText = '已连接 · ${_tracks.length} 首曲目 · ${_albums.length} 张专辑';
        });
      }
    }
  }

  Future<void> _refreshMediaSources() async {
    final response =
        await _client.sendCommand('folders', {'operation': 'roots'});
    if (!mounted || response['ok'] != true) return;
    final data = response['data'] as Map? ?? {};
    final nodes = (data['nodes'] as List? ?? [])
        .whereType<Map>()
        .where((n) => n['folder'] == true);
    if (nodes.isNotEmpty) setState(() => _mediaSourceCount = nodes.length);
  }

  Future<void> _refreshHomeStats() async {
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final res = await _client.sendCommand('home', {
      'operation': 'get',
      'today': today,
      'offsetMinutes': -now.timeZoneOffset.inMinutes,
    });
    if (!mounted || res['ok'] != true || res['data'] is! Map) return;
    final data = Map<String, dynamic>.from(res['data'] as Map);

    final albumByTitle = <String, AlbumGroup>{};
    for (final a in _albums) {
      albumByTitle[a.name.toLowerCase()] = a;
    }

    // 用后端真实 recentAlbumIds 映射「最后播放的专辑」
    final recentIds =
        (data['recentAlbumIds'] as List?)?.map((e) => e.toString()).toList() ??
            const <String>[];
    final realLastPlayed = <AlbumGroup>[];
    for (final id in recentIds) {
      final title = _backendAlbumIdToTitle[id];
      if (title != null) {
        final match = albumByTitle[title.toLowerCase()];
        if (match != null && !realLastPlayed.contains(match)) {
          realLastPlayed.add(match);
        }
      }
    }

    // 用后端真实 topAlbums 优先填充「重新发现 / 热门专辑」
    final rawTopAlbums = (data['topAlbums'] as List?) ?? const [];
    final realTopAlbums = <AlbumGroup>[];
    for (final item in rawTopAlbums.whereType<Map>()) {
      final title = (item['title'] ?? '').toString().toLowerCase();
      final match = albumByTitle[title];
      if (match != null && !realTopAlbums.contains(match)) {
        realTopAlbums.add(match);
      }
    }

    if (realLastPlayed.isNotEmpty || realTopAlbums.isNotEmpty) {
      setState(() {
        if (realLastPlayed.isNotEmpty && _homeLastPlayed.isEmpty) {
          _homeLastPlayed = realLastPlayed;
        }
        if (realTopAlbums.isNotEmpty) {
          final merged = [
            ...realTopAlbums,
            ..._homeRediscover.where((a) => !realTopAlbums.contains(a))
          ];
          _homeRediscover = merged;
        }
      });
    }
  }

  Future<void> _refreshBrowseStats() async {
    final response = await _client.sendCommand('browse', {'operation': 'get'});
    if (!mounted || response['ok'] != true) return;
    final rows = ((response['data'] as Map?)?['tracks'] as List?) ?? [];
    final counts = {
      for (final row in rows.whereType<Map>())
        row['id'].toString(): (row['playCount'] as num?)?.toInt() ?? 0
    };
    final ranked = _tracks.where((t) => (counts[t.id] ?? 0) > 0).toList()
      ..sort((a, b) => counts[b.id]!.compareTo(counts[a.id]!));
    final lastPlayed = {
      for (final row in rows.whereType<Map>())
        row['id'].toString():
            DateTime.tryParse((row['lastPlayed'] ?? '').toString())
    };
    final albumLastPlayed = <AlbumGroup, DateTime>{};
    for (final album in _albums) {
      for (final track in album.tracks) {
        final date = lastPlayed[track.id];
        if (date != null &&
            (albumLastPlayed[album] == null ||
                date.isAfter(albumLastPlayed[album]!)))
          albumLastPlayed[album] = date;
      }
    }
    final recent = albumLastPlayed.keys.toList()
      ..sort((a, b) => albumLastPlayed[b]!.compareTo(albumLastPlayed[a]!));
    setState(() {
      _homeMostPlayed = ranked;
      _homeLastPlayed = recent;
    });
  }

  Future<void> _refreshAudioReadout() async {
    final readout = await _client.sendCommand('audioReadout');
    if (mounted && readout['ok'] == true && readout['data'] is Map) {
      setState(() =>
          _audioReadout = Map<String, dynamic>.from(readout['data'] as Map));
    }
  }

  /// 处理后台主动推送：播放状态快照 + 托盘/后台发起的窗口与导航事件。
  void _handleBridgeEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    if (event['kind'] == 'celeste.state' && event['state'] is Map) {
      final next = LivePlaybackState.fromSnapshot(
          Map<String, dynamic>.from(event['state'] as Map));
      setState(() => _playback = next);
      if (_sleepAfterCurrentTrack &&
          next.trackId.isNotEmpty &&
          next.trackId != _sleepArmedTrackId) {
        _client.sendCommand('pause');
        _clearSleepTimer();
      }
      if (next.trackId.isNotEmpty && next.trackId != _lastColorTrackId) {
        _lastColorTrackId = next.trackId;
        _extractDynamicBarColor(next.trackId);
        // 后台预热 1024px 高清封面，点开正在播放页时零等待直接显示。
        _client.resolveCoverPath(next.trackId, size: 1024);
      }
      return;
    }
    if (event['kind'] != 'celeste.event') return;
    switch (event['event']) {
      case 'window.show':
        CelesteWindowControls.show();
      case 'ui.toggleTheme':
        final dark = Theme.of(context).brightness == Brightness.dark;
        UiProfileController.instance
            .patch({'themeMode': dark ? 'light' : 'dark'});
      case 'ui.navigate':
        _navigateToBridgeTarget(event['target']?.toString() ?? '');
      case 'library.updated':
        _reloadLibraryFromBridge();
      case 'update.status':
        final data = event['data'];
        if (data is Map) {
          _applyUpdateStatus(Map<String, dynamic>.from(data));
        }
      case 'app.exit':
        CelesteWindowControls.close();
    }
  }

  void _applyUpdateStatus(Map<String, dynamic> status) {
    final hasUpdate = status['hasUpdate'] == true;
    final version = (status['latest'] ?? status['latestTag'] ?? '').toString();
    setState(() {
      _hasAvailableUpdate = hasUpdate;
      _availableUpdateVersion = hasUpdate ? version : '';
    });
    if (hasUpdate &&
        version.isNotEmpty &&
        version != _notifiedUpdateVersion &&
        mounted) {
      _notifiedUpdateVersion = version;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('发现新版本 $version'),
          action: SnackBarAction(
              label: '查看',
              onPressed: () => _switchTab(3, settingsSub: 'about'))));
    }
  }

  bool _lyricsOptionsVisible = false;

  void _navigateToBridgeTarget(String target) {
    switch (target) {
      case 'desktopLyrics':
        if (_lyricsOptionsVisible) return;
        _lyricsOptionsVisible = true;
        showDesktopLyricSettings(context, _client)
            .whenComplete(() => _lyricsOptionsVisible = false);
      case 'dsp':
        _switchTab(4);
      case 'settings':
        _switchTab(3);
      case 'tags':
        _switchTab(1);
        _pushPage(const _TagEditorRoute([]));
      case 'home':
        _switchTab(0);
      case 'library':
        _switchTab(1);
      case 'search':
        _switchTab(2);
    }
  }

  void _showShortcutsGuide() {
    showDialog<void>(
        context: context, builder: (_) => const ShortcutsGuideDialog());
  }

  void _clearSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    setState(() {
      _sleepEndTime = null;
      _sleepAfterCurrentTrack = false;
      _sleepArmedTrackId = '';
    });
  }

  void _setSleepTimer({Duration? duration, bool afterCurrentTrack = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (duration != null) {
      setState(() {
        _sleepEndTime = DateTime.now().add(duration);
        _sleepAfterCurrentTrack = false;
        _sleepArmedTrackId = '';
      });
      _sleepTimer = Timer(duration, () {
        if (!mounted) return;
        _client.sendCommand('pause');
        _clearSleepTimer();
      });
      return;
    }
    setState(() {
      _sleepEndTime = null;
      _sleepAfterCurrentTrack = afterCurrentTrack;
      _sleepArmedTrackId = afterCurrentTrack ? _playback.trackId : '';
    });
  }

  void _showSleepTimerDialog() {
    final remaining = _sleepEndTime?.difference(DateTime.now());
    final active = remaining != null || _sleepAfterCurrentTrack;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => CelesteDialog(
        title: '睡眠定时',
        subtitle: _sleepAfterCurrentTrack
            ? '将在当前曲目播完后暂停'
            : (remaining != null
                ? '剩余约 ${remaining.inMinutes + 1} 分钟'
                : '到点后自动暂停播放'),
        icon: Icons.bedtime_outlined,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final minutes in const [15, 30, 45, 60, 90])
              ListTile(
                dense: true,
                leading: const Icon(Icons.timer_outlined),
                title: Text('$minutes 分钟后暂停'),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _setSleepTimer(duration: Duration(minutes: minutes));
                },
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.skip_next_rounded),
              title: const Text('播完当前曲目后暂停'),
              onTap: () {
                Navigator.pop(dialogContext);
                _setSleepTimer(afterCurrentTrack: true);
              },
            ),
            if (active)
              ListTile(
                dense: true,
                leading: const Icon(Icons.close_rounded),
                title: Text(_sleepAfterCurrentTrack
                    ? '取消定时（播完当前曲目后暂停）'
                    : '取消定时（剩余约 ${remaining!.inMinutes + 1} 分钟）'),
                onTap: () {
                  Navigator.pop(dialogContext);
                  _setSleepTimer();
                },
              ),
          ],
        ),
      ),
    );
  }

  bool get _isTextEditingFocused =>
      FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  void _applyVolume(double volume) {
    setState(() {
      _playback = LivePlaybackState(
        isPlaying: _playback.isPlaying,
        title: _playback.title,
        artist: _playback.artist,
        album: _playback.album,
        trackId: _playback.trackId,
        positionSeconds: _playback.positionSeconds,
        durationSeconds: _playback.durationSeconds,
        volume: volume,
        isFavorite: _playback.isFavorite,
        playbackOrder: _playback.playbackOrder,
        shuffle: _playback.shuffle,
        repeat: _playback.repeat,
      );
    });
    _client.sendCommand('setVolume', {'volume': volume.round()});
  }

  void _adjustVolume(double delta) =>
      _applyVolume((_playback.volume + delta).clamp(0.0, 100.0));

  void _toggleMute() {
    if (_isTextEditingFocused) return;
    if (_playback.volume > 0) {
      _volumeBeforeMute = _playback.volume;
      _applyVolume(0);
    } else {
      _applyVolume(_volumeBeforeMute > 0 ? _volumeBeforeMute : 100);
    }
  }

  Future<void> _showAudioStatus() async {
    final results = await Future.wait([
      _client.sendCommand('audioReadout'),
      _client.sendCommand('audioChain'),
    ]);
    if (!mounted) return;
    Map<String, dynamic>? dataOf(Map<String, dynamic> reply) =>
        reply['ok'] == true && reply['data'] is Map
            ? Map<String, dynamic>.from(reply['data'] as Map)
            : null;
    final readout = dataOf(results[0]);
    final chain = dataOf(results[1]);
    if (readout != null) setState(() => _audioReadout = readout);
    final track = _tracks.where((t) => t.id == _playback.trackId).firstOrNull;
    showDialog<void>(
        context: context,
        builder: (dialogContext) => AudioStatusDialog(
            readout: readout,
            chain: chain,
            track: track,
            onOpenDsp: () {
              Navigator.pop(dialogContext);
              _switchTab(4);
            }));
  }

  void _applyLibraryData(Map<String, dynamic> data) {
    final rawTracks = (data['tracks'] as List?) ?? const [];
    final rawAlbums = (data['albums'] as List?) ?? const [];
    final backendIdMap = <String, String>{};
    for (final a in rawAlbums.whereType<Map>()) {
      final id = (a['id'] ?? '').toString();
      final title = (a['title'] ?? '').toString();
      if (id.isNotEmpty && title.isNotEmpty) {
        backendIdMap[id] = title;
      }
    }
    _backendAlbumIdToTitle = backendIdMap;

    final tracks = rawTracks
        .whereType<Map>()
        .map((m) => TrackItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    // 1. 聚合专辑：优先消费后台真实分组（同名不同艺术家 / 多来源不再错误合并），
    // 曲目按 (discNumber, trackNumber, title) 排序；无后台分组时按复合键本地回退。
    final albums = buildAlbumGroups(
      tracks,
      backendAlbums: rawAlbums
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList(),
    );

    // 2. 聚合专辑艺术家 & 所有艺术家
    // 专辑艺术家严格读取音频自身的 albumArtist 标签（不把仅出现在单曲 artist 里的合作歌手混进来）；
    // 仅当整个曲库没有任何曲目填写 albumArtist 标签时（如旧单测数据）才回退到专辑归组。
    final taggedAlbumArtistTracks = <String, List<TrackItem>>{};
    final canonicalDisplayName = <String, String>{};
    for (final t in tracks) {
      final raw = t.albumArtist.trim();
      if (raw.isEmpty || raw == '未知艺术家') continue;
      final key = raw.toLowerCase();
      canonicalDisplayName.putIfAbsent(key, () => raw);
      taggedAlbumArtistTracks.putIfAbsent(key, () => []).add(t);
    }

    final List<ArtistGroup> albumArtists;
    if (taggedAlbumArtistTracks.isNotEmpty) {
      albumArtists = taggedAlbumArtistTracks.entries.map((e) {
        final key = e.key;
        final name = canonicalDisplayName[key]!;
        final ts = e.value;
        final artistAlbums = albums.where((album) {
          return album.tracks
              .any((t) => t.albumArtist.trim().toLowerCase() == key);
        }).toList();
        final coverTrackId = artistAlbums
            .map((a) => a.coverTrackId)
            .firstWhere((id) => id.trim().isNotEmpty,
                orElse: () => ts
                    .map((t) => t.id)
                    .firstWhere((id) => id.trim().isNotEmpty,
                        orElse: () => ''));
        return ArtistGroup(
          name: name,
          coverTrackId: coverTrackId,
          albums: artistAlbums,
          tracks: ts,
        );
      }).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else {
      final albumArtistMap = <String, List<AlbumGroup>>{};
      for (final album in albums) {
        final name = album.artist.trim().isEmpty ? '未知艺术家' : album.artist.trim();
        albumArtistMap.putIfAbsent(name, () => []).add(album);
      }
      albumArtists = albumArtistMap.entries.map((e) {
        final artistAlbums = e.value;
        final mergedTracks = <TrackItem>[];
        final seenTrackIds = <String>{};
        for (final album in artistAlbums) {
          for (final track in album.tracks) {
            if (track.id.isEmpty || seenTrackIds.add(track.id)) {
              mergedTracks.add(track);
            }
          }
        }
        final coverAlbum = artistAlbums.firstWhere(
          (a) => a.coverTrackId.trim().isNotEmpty,
          orElse: () => artistAlbums.first,
        );
        final coverTrackId = coverAlbum.coverTrackId.trim().isNotEmpty
            ? coverAlbum.coverTrackId
            : mergedTracks
                .map((t) => t.id)
                .firstWhere((id) => id.trim().isNotEmpty, orElse: () => '');
        return ArtistGroup(
          name: e.key,
          coverTrackId: coverTrackId,
          albums: artistAlbums,
          tracks: mergedTracks,
        );
      }).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    // 所有艺术家仍按逐曲 artist 聚合，但补齐其参与过的专辑与有效封面曲目。
    final allArtistTrackMap = <String, List<TrackItem>>{};
    for (final t in tracks) {
      final name = t.artist.trim().isEmpty ? '未知艺术家' : t.artist.trim();
      allArtistTrackMap.putIfAbsent(name, () => []).add(t);
    }
    final allArtists = allArtistTrackMap.entries.map((e) {
      final name = e.key;
      final ts = e.value;
      final lower = name.toLowerCase();
      final artistAlbums = albums.where((album) {
        if (album.artist.trim().toLowerCase() == lower) return true;
        return album.tracks.any((t) => t.artist.trim().toLowerCase() == lower);
      }).toList();
      final coverTrackId = ts
          .firstWhere(
            (t) => t.id.trim().isNotEmpty,
            orElse: () => ts.first,
          )
          .id;
      return ArtistGroup(
        name: name,
        coverTrackId: coverTrackId.trim().isNotEmpty
            ? coverTrackId
            : (artistAlbums.isNotEmpty ? artistAlbums.first.coverTrackId : ''),
        albums: artistAlbums,
        tracks: ts,
      );
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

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
      return GenreGroup(
          name: e.key, coverTrackIds: coverIds, albums: gAlbums, tracks: ts);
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
      return YearGroup(
          year: e.key, coverTrackId: ts.first.id, albums: yAlbums, tracks: ts);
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
      return FolderGroup(
          path: e.key,
          displayName: name,
          coverTrackId: e.value.first.id,
          tracks: e.value);
    }).toList()
      ..sort((a, b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));

    // 6. 主页稳定区块抽样
    // Follow the backend's library insertion index rather than alphabetic order.
    final addedByTitle = {
      for (final a in rawAlbums.whereType<Map>())
        (a['title'] ?? '').toString(): (a['added'] as num?)?.toInt() ?? 0
    };
    final recentAlbums = List<AlbumGroup>.of(albums)
      ..sort((a, b) =>
          (addedByTitle[b.name] ?? 0).compareTo(addedByTitle[a.name] ?? 0));
    final rng = _homeRng = Random();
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

      _homeRecent = recentAlbums;
      _homeRediscover = shuffledAlbums;
      _homeLastPlayed = [];
      _homeRandomArtists = shuffledArtists;
      _homeRandomAlbums = List<AlbumGroup>.from(albums)..shuffle(rng);
      _homeMostPlayed = [];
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
      if (!mounted || trackId != _lastColorTrackId) return;
      UiProfileController.instance.setDynamicSeed(scheme.primary);
      setState(() {
        _dynamicBarFill = widget.isDark
            ? scheme.primaryContainer.withValues(alpha: 0.92)
            : scheme.primaryContainer;
        _dynamicBarAccent = scheme.primary;
      });
    } catch (_) {}
  }

  void _pushPage(_NavPage page) => setState(() {
        _transitionKind = PageTransitionKind.push;
        _pageStack.add(page);
      });

  void _popPage() {
    if (_pageStack.isNotEmpty) {
      setState(() {
        _transitionKind = PageTransitionKind.pop;
        _pageStack.removeLast();
      });
    }
  }

  void _switchTab(int idx, {String? settingsSub}) {
    setState(() {
      _transitionKind = PageTransitionKind.tab;
      _navIndex = idx;
      _pageStack.clear();
      _settingsInitialSubPage = settingsSub;
    });
  }

  void _openArtistByName(String name) {
    final lower = name.trim().toLowerCase();
    final found =
        _albumArtists.where((a) => a.name.toLowerCase() == lower).firstOrNull ??
            _allArtists.where((a) => a.name.toLowerCase() == lower).firstOrNull;
    if (found != null) {
      _pushPage(_ArtistDetailRoute(found));
    }
  }

  Future<void> _playTracks(List<TrackItem> list) async {
    list = list
        .where((t) => !TrackViewState.instance.blocked.contains(t.id))
        .toList();
    if (list.isEmpty) return;
    await _client
        .sendCommand('playAll', {'trackIds': list.map((t) => t.id).toList()});
  }

  Future<void> _playTrack(TrackItem track) async {
    if (TrackViewState.instance.blocked.contains(track.id)) return;
    await _client.sendCommand('playTrack', {'trackId': track.id});
  }

  /// 播放顺序统一出口：底栏的 legacy 记号（Shuffle / RepeatAll）按后台真实状态
  /// 换算成 C# `PlaybackOrder` 枚举名（Sequential / ListLoop / TrackLoop / Random / TrackOnce）。
  void _sendPlaybackOrder(String order) {
    final current = _playback.playbackOrder;
    final resolved = switch (order) {
      'Shuffle' => current == 'Random' ? 'Sequential' : 'Random',
      'RepeatAll' => switch (current) {
          'Sequential' => 'ListLoop',
          'ListLoop' => 'TrackLoop',
          'TrackLoop' => 'TrackOnce',
          'TrackOnce' => 'Sequential',
          _ => 'ListLoop',
        },
      _ => order,
    };
    _client.sendCommand('setPlaybackOrder', {'order': resolved});
  }

  Future<void> _playShuffleTracks() async {
    if (_tracks.isEmpty) return;
    final copy = _tracks.where(TrackViewState.instance.canMix).toList()
      ..shuffle(Random());
    await _playTracks(copy.take(200).toList());
  }

  Future<void> _playShuffleAlbum() async {
    if (_albums.isEmpty) return;
    final album = _albums[Random().nextInt(_albums.length)];
    await _playTracks(album.tracks);
  }

  Future<void> _playYearMix() async {
    final withYear = _tracks
        .where((t) => t.year >= 1950 && TrackViewState.instance.canMix(t))
        .toList();
    if (withYear.isEmpty) {
      await _playShuffleTracks();
      return;
    }
    final chosenYear = withYear[Random().nextInt(withYear.length)].year;
    final pool = withYear
        .where((t) => (t.year - chosenYear).abs() <= 5)
        .toList()
      ..shuffle(Random());
    await _playTracks(pool.take(150).toList());
  }

  Timer? _autoUpdateTimer;
  Timer? _emptyReloadTimer;

  @override
  void dispose() {
    AlbumViewState.instance.removeListener(_albumViewsChanged);
    _autoUpdateTimer?.cancel();
    _emptyReloadTimer?.cancel();
    _eventSub?.cancel();
    _sleepTimer?.cancel();
    _client.dispose();
    super.dispose();
  }

  bool _desktopLyricsActive = false;
  String? _sentDesktopThemeKey;

  Future<void> _toggleDesktopLyrics() async {
    final reply =
        await _client.sendCommand('desktop', {'action': 'toggleLyrics'});
    if (!mounted) return;
    final data = reply['data'];
    if (data is Map && data['desktopLyrics'] is bool) {
      setState(() => _desktopLyricsActive = data['desktopLyrics'] as bool);
    } else {
      setState(() => _desktopLyricsActive = !_desktopLyricsActive);
    }
  }

  // Send resolved M3 roles + 5-layer tokens to C# auxiliary windows whenever appearance changes.
  void _syncDesktopTheme(SymfoniumPalette p, UiProfile profile) {
    if (!_client.isConnected) return;
    final colors = [
      p.bg,
      p.rail,
      p.surfaceHigh,
      p.onBg,
      p.muted,
      p.accent,
      p.scheme!.onPrimary,
      p.tonal,
      p.tonalText
    ].map((c) => c.toARGB32() & 0xffffff).toList();
    final fontName = switch (profile.fontFamilyChoice) {
      'sans' => 'Segoe UI',
      'geometric' => 'Bahnschrift',
      'mono' => 'Consolas',
      _ => 'Microsoft YaHei UI',
    };
    final auxMat = profile.resolvedAuxSurfaceMaterial;
    final key =
        '${colors.join(",")}|${profile.auxCornerRadius}|$auxMat|${profile.resolvedAuxSeekBarStyle}|${profile.auxCoverRadiusPercent}|$fontName|${profile.auxOpacity}|${profile.auxFontScale}|${profile.auxAmbientCoverTint}|${profile.auxGlassHighlight}|${profile.auxTrayShowCover}|${profile.auxTaskbarStyle}|${profile.auxAccentFollowCover}';
    if (key == _sentDesktopThemeKey) return;
    _sentDesktopThemeKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sentDesktopThemeKey == key && _client.isConnected) {
        unawaited(_client.sendCommand('desktop', {
          'action': 'theme',
          'colors': colors,
          'cornerRadius': profile.auxCornerRadius,
          'surfaceMaterial': auxMat,
          'seekBarStyle': profile.resolvedAuxSeekBarStyle,
          'coverRadiusPercent': profile.auxCoverRadiusPercent,
          'fontFamily': fontName,
          'auxOpacity': profile.auxOpacity,
          'auxFontScale': profile.auxFontScale,
          'auxAmbientCoverTint': profile.auxAmbientCoverTint,
          'glassHighlight': profile.auxGlassHighlight,
          'auxTrayShowCover': profile.auxTrayShowCover,
          'auxTaskbarStyle': profile.auxTaskbarStyle,
          'auxAccentFollowCover': profile.auxAccentFollowCover,
        }));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = UiProfileController.instance.profile;
    final p = SymfoniumPalette.fromProfile(
        profile, MediaQuery.platformBrightnessOf(context),
        dynamicCoverSeed: UiProfileController.instance.dynamicCoverSeed);
    _syncDesktopTheme(p, profile);
    return Scaffold(
      backgroundColor: p.bg,
      body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              setState(() {
                _showNowPlaying = false;
                _showQueueDrawer = false;
              });
            },
            const SingleActivator(LogicalKeyboardKey.f1): _showShortcutsGuide,
            const SingleActivator(LogicalKeyboardKey.slash, control: true):
                _showShortcutsGuide,
            const SingleActivator(LogicalKeyboardKey.space): () =>
                _client.sendCommand('togglePlay'),
            const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true):
                () => _client.sendCommand('previous'),
            const SingleActivator(LogicalKeyboardKey.arrowRight, control: true):
                () => _client.sendCommand('next'),
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
                _switchTab(2),
            const SingleActivator(LogicalKeyboardKey.arrowUp, control: true):
                () => _adjustVolume(5),
            const SingleActivator(LogicalKeyboardKey.arrowDown, control: true):
                () => _adjustVolume(-5),
            const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute
          },
          child: Focus(
              autofocus: true,
              child: Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!profile.navOnRight) _buildLeftRail(p),
                      Expanded(
                        child: Column(
                          children: [
                            CelesteTitleBar(
                              iconColor: p.onBg.withValues(alpha: 0.78),
                              hoverBg: p.surfaceHigh,
                              height: 34,
                              leadingActions: [
                                CelesteTitleBarAction(
                                  tooltip: _desktopLyricsActive
                                      ? '隐藏桌面歌词'
                                      : '打开桌面歌词',
                                  icon: Icons.subtitles_outlined,
                                  iconColor: p.onBg.withValues(alpha: 0.78),
                                  hoverBg: p.surfaceHigh,
                                  active: _desktopLyricsActive,
                                  activeColor: p.accent,
                                  onTap: _toggleDesktopLyrics,
                                ),
                                CelesteTitleBarAction(
                                  tooltip: '打开迷你悬浮播放器',
                                  icon: Icons.picture_in_picture_alt_rounded,
                                  iconColor: p.onBg.withValues(alpha: 0.78),
                                  hoverBg: p.surfaceHigh,
                                  onTap: () => _client.sendCommand(
                                      'desktop', {'action': 'showMini'}),
                                ),
                                CelesteTitleBarAction(
                                  tooltip: '打开零散播放窗口',
                                  icon: Icons.open_in_new_rounded,
                                  iconColor: p.onBg.withValues(alpha: 0.78),
                                  hoverBg: p.surfaceHigh,
                                  onTap: () => _client.sendCommand(
                                      'desktop', {'action': 'showScattered'}),
                                ),
                              ],
                            ),
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: MediaQuery(
                                      data: MediaQuery.of(context).copyWith(
                                        padding: MediaQuery.of(context)
                                            .padding
                                            .copyWith(
                                              bottom: MediaQuery.of(context)
                                                      .padding
                                                      .bottom +
                                                  (profile.miniBarLayout ==
                                                          'symfoniumCompact'
                                                      ? 76.0
                                                      : 94.0),
                                            ),
                                      ),
                                      child: CelestePageSwitcher(
                                        kind: _transitionKind,
                                        child: KeyedSubtree(
                                          key: ValueKey<String>(
                                              _currentRouteKey()),
                                          child: TrackMenuScope(
                                              tracks: _tracks,
                                              onTags: (tracks) => _pushPage(
                                                  _TagEditorRoute(tracks)),
                                              onArtist: _openArtistByName,
                                              onAlbum: (a) => _pushPage(
                                                  _AlbumDetailRoute(a)),
                                              child: _buildBody(p)),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: SymfoniumFloatingBar(
                                      floating: profile.miniBarFloating,
                                      cornerRadius: profile.miniBarCornerRadius,
                                      layout: profile.miniBarLayout,
                                      marginH: profile.miniBarMarginH,
                                      progressStyle:
                                          profile.miniBarProgressStyle,
                                      palette: p,
                                      client: _client,
                                      playback: _playback,
                                      dynamicBarFill: _dynamicBarFill,
                                      dynamicBarAccent: _dynamicBarAccent,
                                      onTogglePlay: () =>
                                          _client.sendCommand('togglePlay'),
                                      onPrevious: () =>
                                          _client.sendCommand('previous'),
                                      onNext: () => _client.sendCommand('next'),
                                      onToggleFavorite: () =>
                                          _client.sendCommand('favorite'),
                                      onOpenQueue: () => setState(() =>
                                          _showQueueDrawer = !_showQueueDrawer),
                                      onOpenNowPlaying: () => setState(
                                          () => _showNowPlaying = true),
                                      onCycleOrder: _sendPlaybackOrder,
                                      onOpenDsp: () => _switchTab(4),
                                      qualityLabel:
                                          profile.showAudioQualityBadge
                                              ? _tracks
                                                  .where((t) =>
                                                      t.id == _playback.trackId)
                                                  .firstOrNull
                                                  ?.qualityBadge
                                              : null,
                                      onOpenAudioStatus: _showAudioStatus,
                                      onSeekSeconds: (sec) => _client
                                          .sendCommand(
                                              'seek', {'seconds': sec}),
                                      onVolumeChanged: _applyVolume,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (profile.navOnRight) _buildLeftRail(p),
                    ],
                  ),
                  // 全屏「正在播放」沉浸页（底部平滑上拉展开）
                  Positioned.fill(
                      child: IgnorePointer(
                          ignoring: !_showNowPlaying,
                          child: AnimatedSwitcher(
                            duration: CelesteMotion.emphasized,
                            reverseDuration: CelesteMotion.standard,
                            switchInCurve: CelesteMotion.emphasizedDecel,
                            switchOutCurve: CelesteMotion.emphasizedAccel,
                            transitionBuilder: (child, anim) {
                              if (CelesteMotion.reduced) {
                                return FadeTransition(
                                    opacity: anim, child: child);
                              }
                              return FadeTransition(
                                opacity: anim,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                          begin: const Offset(0, 0.08),
                                          end: Offset.zero)
                                      .animate(anim),
                                  child: child,
                                ),
                              );
                            },
                            child: _showNowPlaying
                                ? NowPlayingOverlay(
                                    key: const ValueKey<String>(
                                        'now_playing_overlay'),
                                    palette: p,
                                    client: _client,
                                    playback: _playback,
                                    dynamicFill: _dynamicBarFill,
                                    dynamicAccent: _dynamicBarAccent,
                                    onClose: () =>
                                        setState(() => _showNowPlaying = false),
                                    onTogglePlay: () =>
                                        _client.sendCommand('togglePlay'),
                                    onPrevious: () =>
                                        _client.sendCommand('previous'),
                                    onNext: () => _client.sendCommand('next'),
                                    onToggleFavorite: () =>
                                        _client.sendCommand('favorite'),
                                    onOpenQueue: () =>
                                        setState(() => _showQueueDrawer = true),
                                    onOpenDsp: () => _switchTab(4),
                                    onOpenAudioSettings: () =>
                                        _switchTab(3, settingsSub: 'playback'),
                                    onSeekSeconds: (sec) => _client
                                        .sendCommand('seek', {'seconds': sec}),
                                    onVolumeChanged: _applyVolume,
                                    onCycleOrder: _sendPlaybackOrder,
                                    sleepEndTime: _sleepEndTime,
                                    sleepAfterCurrentTrack:
                                        _sleepAfterCurrentTrack,
                                    onOpenSleepTimer: _showSleepTimerDialog,
                                  )
                                : const SizedBox.shrink(
                                    key:
                                        ValueKey<String>('now_playing_closed')),
                          ))),
                  // 右侧「播放队列」抽屉 + 半透明遮罩
                  IgnorePointer(
                    ignoring: !_showQueueDrawer,
                    child: AnimatedOpacity(
                      opacity: _showQueueDrawer ? 1.0 : 0.0,
                      duration: CelesteMotion.fast,
                      child: GestureDetector(
                        onTap: () => setState(() => _showQueueDrawer = false),
                        child: Container(
                            color: Colors.black.withValues(alpha: 0.44)),
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: CelesteMotion.standard,
                    curve: _showQueueDrawer
                        ? CelesteMotion.emphasizedDecel
                        : CelesteMotion.emphasizedAccel,
                    top: profile.surfaceMaterial == 'solid' ? 34 : 42,
                    bottom: profile.surfaceMaterial == 'solid' ? 0 : 96,
                    right: _showQueueDrawer
                        ? (profile.surfaceMaterial == 'solid' ? 0 : 12)
                        : -410,
                    child: _showQueueDrawer
                        ? QueueDrawerPanel(
                            palette: p,
                            client: _client,
                            currentTrackId: _playback.trackId,
                            onClose: () =>
                                setState(() => _showQueueDrawer = false),
                          )
                        : const SizedBox(width: 390),
                  ),
                ],
              ))),
    );
  }

  String _currentRouteKey() {
    if (_connecting) return 'connecting';
    if (!_client.isConnected) return 'disconnected';
    if (_pageStack.isEmpty) return 'tab_$_navIndex';
    final top = _pageStack.last;
    return switch (top) {
      _CategoryPage(:final category) =>
        'cat_${category.name}_${_pageStack.length}',
      _TagEditorRoute() => 'tags_${_pageStack.length}',
      _AlbumDetailRoute(:final album) =>
        'album_${album.name}_${_pageStack.length}',
      _ArtistDetailRoute(:final artist) =>
        'artist_${artist.name}_${_pageStack.length}',
      _GenreDetailRoute(:final genre) =>
        'genre_${genre.name}_${_pageStack.length}',
      _AlbumSubsetRoute(:final title) => 'albums_${title}_${_pageStack.length}',
      _ArtistSubsetRoute(:final title) =>
        'artists_${title}_${_pageStack.length}',
      _TrackSubsetRoute(:final title) => 'subset_${title}_${_pageStack.length}',
    };
  }

  Widget _buildLeftRail(SymfoniumPalette p) {
    final material = UiProfileController.instance.profile.surfaceMaterial;
    final icons = {
      'home': Icons.home_outlined,
      'library': Icons.library_music_outlined,
      'search': Icons.search,
      'settings': Icons.settings_outlined,
      'albums': Icons.album_outlined,
      'artists': Icons.people_outline,
      'playlists': Icons.queue_music,
      'tags': Icons.sell_outlined,
      'folders': Icons.folder_outlined
    };
    void open(String id) {
      switch (id) {
        case 'home':
          _switchTab(0);
        case 'library':
          _switchTab(1);
        case 'search':
          _switchTab(2);
        case 'settings':
          _switchTab(3);
        case 'tags':
          _pushPage(const _TagEditorRoute([]));
        default:
          _switchTab(1);
          _pushPage(_CategoryPage(switch (id) {
            'albums' => LibraryCategory.albums,
            'artists' => LibraryCategory.albumArtists,
            'playlists' => LibraryCategory.playlists,
            _ => LibraryCategory.files
          }));
      }
    }

    Widget railIcon(String id) {
      final isTabSelected = _pageStack.isEmpty &&
          {'home': 0, 'library': 1, 'search': 2, 'settings': 3}[id] ==
              _navIndex;
      final isTagsSelected = id == 'tags' &&
          _pageStack.isNotEmpty &&
          _pageStack.last is _TagEditorRoute;
      final selected = isTabSelected || isTagsSelected;
      final button = IconButton(
          tooltip: id == 'settings' && _hasAvailableUpdate
              ? '设置 · 发现新版本 $_availableUpdateVersion'
              : navigationLabels[id],
          style: IconButton.styleFrom(
              backgroundColor: selected && material == 'solid'
                  ? p.tonal
                  : Colors.transparent),
          onPressed: () => open(id),
          icon: Icon(icons[id], color: selected ? p.onBg : p.accent));
      final Widget railButton = id == 'settings' && _hasAvailableUpdate
          ? Stack(clipBehavior: Clip.none, children: [
              button,
              Positioned(
                  right: 7,
                  top: 7,
                  child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                          color: Colors.redAccent, shape: BoxShape.circle))),
            ])
          : button;
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: selected && material != 'solid'
              ? ProfileMaterial(
                  color: p.tonal,
                  borderRadius: BorderRadius.circular(14),
                  interactive: true,
                  child: railButton)
              : railButton);
    }

    final topItems = UiProfileController.instance.profile.navItems
        .where((id) => id != 'settings' && id != 'tags')
        .toList();

    final rail = Column(children: [
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => CelesteWindowControls.startDrag(),
        onDoubleTap: () => CelesteWindowControls.toggleMaximize(),
        child: const SizedBox(width: 64, height: 34),
      ),
      Expanded(
          child: SingleChildScrollView(
              child: Column(children: [
        const SizedBox(height: 8),
        for (final id in topItems) railIcon(id),
      ]))),
      SoundRailButton(
          p, _navIndex == 4 && _pageStack.isEmpty, () => _switchTab(4)),
      railIcon('tags'),
      railIcon('settings'),
    ]);
    if (material != 'solid') {
      return SizedBox(
          width: 64,
          height: double.infinity,
          child: ProfileMaterial(
              color: p.rail,
              borderRadius: BorderRadius.zero,
              child: Padding(
                  padding: const EdgeInsets.only(bottom: 12), child: rail)));
    }
    return Container(
        width: 64,
        height: double.infinity,
        color: p.rail,
        padding: const EdgeInsets.only(bottom: 12),
        child: rail);
  }

  Widget _buildBody(SymfoniumPalette p) {
    if (_connecting) {
      return Center(
        child: SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(
            color: p.accent,
            strokeWidth: 3,
          ),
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
            FilledButton.tonal(
                onPressed: _initConnection, child: const Text('重新连接 C# 后台')),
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
          profile: UiProfileController.instance.profile,
          palette: p,
          client: _client,
          config: _homeConfig,
          recentAlbums: AlbumViewState.instance.visible(_homeRecent),
          rediscoverAlbums: AlbumViewState.instance.visible(_homeRediscover),
          lastPlayedAlbums: AlbumViewState.instance.visible(_homeLastPlayed),
          randomArtists: _homeRandomArtists,
          randomAlbums: AlbumViewState.instance.visible(_homeRandomAlbums),
          mostPlayedTracks: _homeMostPlayed,
          playback: _playback,
          heroTrack:
              _tracks.where((t) => t.id == _playback.trackId).firstOrNull ??
                  _homeLastPlayed.firstOrNull?.tracks.firstOrNull ??
                  _tracks.firstOrNull,
          artistCount: _allArtists.length,
          albumCount: _albums.length,
          trackCount: _tracks.length,
          folderCount: _mediaSourceCount ?? _folders.length,
          onOpenFolders: () =>
              _pushPage(const _CategoryPage(LibraryCategory.files)),
          onOpenNowPlaying: () => setState(() => _showNowPlaying = true),
          onResume: () {
            if (_playback.trackId.isNotEmpty) {
              _client.sendCommand('togglePlay');
            } else if (_homeLastPlayed.isNotEmpty) {
              _playTracks(_homeLastPlayed.first.tracks);
            } else if (_tracks.isNotEmpty) {
              _playTrack(_tracks.first);
            }
          },
          onAlbumSubset: (title, albums) =>
              _pushPage(_AlbumSubsetRoute(title, albums)),
          onArtistSubset: (title, artists) =>
              _pushPage(_ArtistSubsetRoute(title, artists)),
          onTrackSubset: (title, tracks) =>
              _pushPage(_TrackSubsetRoute(title, tracks)),
          currentTrackId: _playback.trackId,
          onOpenLibrary: () => _switchTab(1),
          onOpenAudioSettings: () => _switchTab(3, settingsSub: 'playback'),
          onOpenInterfaceSettings: () =>
              _switchTab(3, settingsSub: 'interface'),
          onShuffleTracks: _playShuffleTracks,
          onShuffleAlbum: _playShuffleAlbum,
          onYearMix: _playYearMix,
          onOpenAllAlbums: () =>
              _pushPage(const _CategoryPage(LibraryCategory.albums)),
          onOpenAllArtists: () =>
              _pushPage(const _CategoryPage(LibraryCategory.allArtists)),
          onOpenAllTracks: () =>
              _pushPage(const _CategoryPage(LibraryCategory.tracks)),
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayAlbum: (al) => _playTracks(al.tracks),
          onOpenArtist: (ar) => _pushPage(_ArtistDetailRoute(ar)),
          onPlayTrack: _playTrack,
        );
      case 1:
        return LibraryHubPage(
          palette: p,
          onOpenTags: () => _pushPage(const _TagEditorRoute([])),
          onSelectCategory: (cat) => _pushPage(_CategoryPage(cat)),
          counts: UiProfileController.instance.profile.showItemCounts
              ? _libraryCounts()
              : const {},
        );
      case 2:
        return SymfoniumSearchPage(
          palette: p,
          client: _client,
          tracks: _tracks,
          albums: _albums,
          artists: _albumArtists,
          allArtists: _allArtists,
          genres: _genres,
          currentTrackId: _playback.trackId,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onOpenArtist: (ar) => _pushPage(_ArtistDetailRoute(ar)),
          onOpenGenre: (g) => _pushPage(_GenreDetailRoute(g)),
          onPlayTrack: _playTrack,
        );
      case 4:
        return DspPage(
            client: _client, palette: p, onBack: () => _switchTab(0));
      default:
        return SymfoniumSettingsPage(
          client: _client,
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
      _TagEditorRoute(:final initialTracks) => TagEditorPage(
          client: _client, initialTracks: initialTracks, onBack: _popPage),
      _AlbumDetailRoute(:final album) => AlbumDetailPage(
          palette: p,
          client: _client,
          album: album,
          moreByArtist: _albums
              .where((a) =>
                  a.artist.toLowerCase() == album.artist.toLowerCase() &&
                  a.name != album.name)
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
      _AlbumSubsetRoute(:final title, :final albums) => AlbumsGridPage(
          palette: p,
          client: _client,
          albums: albums,
          title: title,
          preserveOrder: true,
          onBack: _popPage,
          onOpenAlbum: (a) => _pushPage(_AlbumDetailRoute(a)),
          onPlayAlbum: (a) => _playTracks(a.tracks),
          onPlayTracks: _playTracks),
      _ArtistSubsetRoute(:final title, :final artists) => ArtistsGridPage(
          preserveOrder: true,
          palette: p,
          client: _client,
          artists: artists,
          title: title,
          onBack: _popPage,
          onOpenArtist: (a) => _pushPage(_ArtistDetailRoute(a)),
          onPlayTracks: _playTracks),
      _TrackSubsetRoute(:final title, :final tracks, :final icon) =>
        TracksListPage(
          preserveOrder: true,
          palette: p,
          client: _client,
          tracks: tracks,
          title: title,
          icon: icon,
          currentTrackId: _playback.trackId,
          onBack: _popPage,
          onPlayTrack: _playTrack,
          onPlayTracks: _playTracks,
        ),
      _CategoryPage(:final category) => _buildCategoryPage(p, category),
    };
  }

  String _bucketCoverId(List<TrackItem> tracks) => tracks
      .firstWhere((t) => t.id.trim().isNotEmpty, orElse: () => tracks.first)
      .id;

  List<TrackBucketGroup> _trackBuckets(Map<String, List<TrackItem>> buckets,
      {List<String>? order}) {
    final keys = order ??
        (buckets.keys.toList()
          ..sort((a, b) => buckets[b]!.length.compareTo(buckets[a]!.length)));
    return [
      for (final key in keys)
        if (buckets[key] != null && buckets[key]!.isNotEmpty)
          TrackBucketGroup(
            id: key,
            name: key,
            subtitle: '${buckets[key]!.length} 首曲目',
            coverTrackId: _bucketCoverId(buckets[key]!),
            tracks: buckets[key]!,
          ),
    ];
  }

  List<TrackBucketGroup> _decadeGroups() {
    final map = <String, List<AlbumGroup>>{};
    for (final album in _albums) {
      final label = album.year > 0 ? '${album.year ~/ 10 * 10}s' : '更早';
      map.putIfAbsent(label, () => []).add(album);
    }
    final keys = map.keys.toList()
      ..sort((a, b) {
        if (a == '更早') return 1;
        if (b == '更早') return -1;
        return b.compareTo(a);
      });
    return [
      for (final key in keys)
        TrackBucketGroup(
          id: 'decade_$key',
          name: key,
          subtitle: '${map[key]!.length} 张专辑',
          coverTrackId: map[key]!.first.coverTrackId,
          tracks: [for (final album in map[key]!) ...album.tracks],
          albums: map[key]!,
        ),
    ];
  }

  Map<LibraryCategory, int> _libraryCounts() {
    final comp = _albums.where((a) {
      final lower = a.artist.toLowerCase();
      return lower.contains('various') ||
          lower.contains('群星') ||
          lower.contains('合辑');
    }).length;
    final multiArtist = _albums
        .where((a) => a.tracks.map((t) => t.artist).toSet().length > 2)
        .length;
    return {
      LibraryCategory.albums: _albums.length,
      LibraryCategory.albumArtists: _albumArtists.length,
      LibraryCategory.allArtists: _allArtists.length,
      LibraryCategory.tracks: _tracks.length,
      LibraryCategory.genres: _genres.length,
      LibraryCategory.files: _mediaSourceCount ?? _folders.length,
      LibraryCategory.favorites: _tracks.where((t) => t.isFavorite).length,
      LibraryCategory.recentlyPlayed:
          _tracks.where((t) => t.lastPlayedUtc.isNotEmpty).length,
      LibraryCategory.mostPlayed: _tracks.where((t) => t.playCount > 0).length,
      LibraryCategory.rated: _tracks.where((t) => t.rating > 0).length,
      LibraryCategory.unplayed: _tracks.where((t) => t.playCount == 0).length,
      LibraryCategory.hiRes: _tracks.where((t) => t.isLossless).length,
      LibraryCategory.formats: _tracks
          .map((t) => t.effectiveCodec)
          .where((c) => c.isNotEmpty)
          .toSet()
          .length,
      LibraryCategory.sampleRates:
          _tracks.map((t) => t.sampleRateLabel).toSet().length,
      LibraryCategory.years: _years.length,
      LibraryCategory.decades: _decadeGroups().length,
      LibraryCategory.compilations: comp > 0 ? comp : multiArtist,
      LibraryCategory.sources: _tracks
          .map((t) => t.sourceName.isEmpty ? '本地音乐' : t.sourceName)
          .toSet()
          .length,
    };
  }

  Widget _trackSubsetPage(
          SymfoniumPalette p, String title, List<TrackItem> tracks,
          {IconData icon = Icons.music_note_rounded,
          bool preserveOrder = false,
          bool showPlayCount = false}) =>
      TracksListPage(
        palette: p,
        client: _client,
        tracks: tracks,
        title: title,
        icon: icon,
        preserveOrder: preserveOrder,
        showPlayCount: showPlayCount,
        currentTrackId: _playback.trackId,
        onBack: _popPage,
        onPlayTrack: _playTrack,
        onPlayTracks: _playTracks,
      );

  Widget _trackBucketPage(SymfoniumPalette p, String title, IconData icon,
          List<TrackBucketGroup> groups) =>
      SimpleGroupGridPage<TrackBucketGroup>(
        palette: p,
        client: _client,
        title: title,
        icon: icon,
        items: groups,
        labelOf: (g) => g.name,
        subLabelOf: (g) => g.subtitle,
        coverIdOf: (g) => g.coverTrackId,
        onBack: _popPage,
        onOpenItem: (g) =>
            _pushPage(_TrackSubsetRoute(g.name, g.tracks, icon: icon)),
      );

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
          onOpenItem: (y) =>
              _pushPage(_TrackSubsetRoute('${y.year} 年曲目', y.tracks)),
        );
      case LibraryCategory.files:
        return FoldersPage(
          palette: p,
          client: _client,
          tracks: _tracks,
          onBack: _popPage,
          onLibraryChanged: () async {
            final reply = await _client.sendCommand('library');
            if (reply['ok'] != true) throw StateError('${reply['error']}');
            if (mounted)
              _applyLibraryData(
                  Map<String, dynamic>.from(reply['data'] as Map));
          },
          onRootCount: (count) {
            if (mounted) setState(() => _mediaSourceCount = count);
          },
        );
      case LibraryCategory.compilations:
        final comp = _albums.where((a) {
          final lower = a.artist.toLowerCase();
          return lower.contains('various') ||
              lower.contains('群星') ||
              lower.contains('合辑');
        }).toList();
        return AlbumsGridPage(
          palette: p,
          client: _client,
          albums: comp.isNotEmpty
              ? comp
              : _albums
                  .where(
                      (a) => a.tracks.map((t) => t.artist).toSet().length > 2)
                  .toList(),
          title: '合辑',
          onBack: _popPage,
          onOpenAlbum: (al) => _pushPage(_AlbumDetailRoute(al)),
          onPlayAlbum: (al) => _playTracks(al.tracks),
          onPlayTracks: _playTracks,
        );
      case LibraryCategory.playlists:
        return PlaylistsHubPage(
            palette: p, client: _client, tracks: _tracks, onBack: _popPage);
      case LibraryCategory.favorites:
        return _trackSubsetPage(
            p, '我喜欢的', _tracks.where((t) => t.isFavorite).toList(),
            icon: Icons.favorite_rounded);
      case LibraryCategory.recentlyPlayed:
        final recent = _tracks.where((t) => t.lastPlayedUtc.isNotEmpty).toList()
          ..sort((a, b) => b.lastPlayedUtc.compareTo(a.lastPlayedUtc));
        return _trackSubsetPage(p, '最近播放', recent,
            icon: Icons.history_rounded, preserveOrder: true);
      case LibraryCategory.mostPlayed:
        final most = _tracks.where((t) => t.playCount > 0).toList()
          ..sort((a, b) => b.playCount.compareTo(a.playCount));
        return _trackSubsetPage(p, '最多播放', most,
            icon: Icons.trending_up_rounded,
            preserveOrder: true,
            showPlayCount: true);
      case LibraryCategory.unplayed:
        return _trackSubsetPage(
            p, '从未播放', _tracks.where((t) => t.playCount == 0).toList(),
            icon: Icons.do_not_disturb_on_outlined);
      case LibraryCategory.rated:
        final buckets = <String, List<TrackItem>>{};
        for (final t in _tracks) {
          if (t.rating >= 1 && t.rating <= 5) {
            buckets.putIfAbsent('${t.rating} 星', () => []).add(t);
          }
        }
        return _trackBucketPage(
            p,
            '高分评分',
            Icons.star_rounded,
            _trackBuckets(buckets,
                order: const ['5 星', '4 星', '3 星', '2 星', '1 星']));
      case LibraryCategory.hiRes:
        final buckets = <String, List<TrackItem>>{};
        for (final t in _tracks) {
          buckets.putIfAbsent(t.qualityTier, () => []).add(t);
        }
        return _trackBucketPage(
            p,
            'Hi-Res / 无损',
            Icons.high_quality_rounded,
            _trackBuckets(buckets,
                order: const ['DSD 母带', 'Hi-Res 无损', 'CD 无损', '有损音频', '其他规格']));
      case LibraryCategory.formats:
        final buckets = <String, List<TrackItem>>{};
        for (final t in _tracks) {
          final codec = t.effectiveCodec;
          buckets.putIfAbsent(codec.isEmpty ? '未知格式' : codec, () => []).add(t);
        }
        return _trackBucketPage(
            p, '音频格式', Icons.audiotrack_rounded, _trackBuckets(buckets));
      case LibraryCategory.sampleRates:
        final buckets = <String, List<TrackItem>>{};
        for (final t in _tracks) {
          buckets.putIfAbsent(t.sampleRateLabel, () => []).add(t);
        }
        double rateOf(String label) => label == 'DSD'
            ? double.infinity
            : double.tryParse(label.split(' ').first) ?? -1;
        final order = buckets.keys.toList()
          ..sort((a, b) => rateOf(b).compareTo(rateOf(a)));
        return _trackBucketPage(p, '采样率', Icons.graphic_eq_rounded,
            _trackBuckets(buckets, order: order));
      case LibraryCategory.decades:
        return SimpleGroupGridPage<TrackBucketGroup>(
          palette: p,
          client: _client,
          title: '年代',
          icon: Icons.date_range_outlined,
          items: _decadeGroups(),
          labelOf: (g) => g.name,
          subLabelOf: (g) => g.subtitle,
          coverIdOf: (g) => g.coverTrackId,
          onBack: _popPage,
          onOpenItem: (g) => _pushPage(_AlbumSubsetRoute(
              g.name == '更早' ? '更早的专辑' : '${g.name} 专辑', g.albums)),
        );
      case LibraryCategory.sources:
        final buckets = <String, List<TrackItem>>{};
        for (final t in _tracks) {
          buckets
              .putIfAbsent(
                  t.sourceName.isEmpty ? '本地音乐' : t.sourceName, () => [])
              .add(t);
        }
        return _trackBucketPage(
            p, '媒体来源', Icons.devices_outlined, _trackBuckets(buckets));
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

class SoundRailButton extends StatelessWidget {
  const SoundRailButton(this.palette, this.selected, this.open, {super.key});
  final SymfoniumPalette palette;
  final bool selected;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: IconButton(
          tooltip: '音效处理',
          isSelected: selected,
          style: IconButton.styleFrom(
              backgroundColor: selected ? palette.tonal : Colors.transparent),
          onPressed: open,
          icon: Icon(Icons.equalizer_rounded,
              color: selected ? palette.onBg : palette.accent)));
}
