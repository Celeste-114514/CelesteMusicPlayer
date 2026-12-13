import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import 'bridge/pipe_client.dart';
import 'models/library_models.dart';
import 'theme/symfonium_theme.dart';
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

  int _navIndex = 0; // 0=主页, 1=曲库, 2=搜索, 3=音频链路, 4=设置
  bool _connecting = true;
  String _statusText = '正在连接 C# 后台命名管道…';

  List<TrackItem> _tracks = const [];
  List<AlbumGroup> _albums = const [];
  AlbumGroup? _selectedAlbum;
  LivePlaybackState _playback = const LivePlaybackState();

  // 底栏封面动态取色（随当前在播封面自动变化）
  Color? _dynamicBarFill;
  Color? _dynamicBarAccent;
  String _lastColorTrackId = '';

  // 主页自定义显示开关（Symfonium 特色）
  bool _showHero = true;
  bool _showMixes = true;
  bool _showRecentAlbums = true;
  bool _showAllAlbums = true;

  // 搜索与音频信息
  String _searchQuery = '';
  Map<String, dynamic>? _audioReadout;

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
        _statusText = '未找到可连接的 C# 后台（请确认 CelesteMusicPlayer.exe 已构建）';
      });
      return;
    }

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
    final readout = await _client.sendCommand('audioReadout');
    if (mounted && readout['ok'] == true && readout['data'] is Map) {
      setState(() => _audioReadout = Map<String, dynamic>.from(readout['data'] as Map));
    }
    setState(() {
      _connecting = false;
      _statusText = '已连接 · ${_tracks.length} 首曲目 · ${_albums.length} 张专辑';
    });
  }

  void _applyLibraryData(Map<String, dynamic> data) {
    final rawTracks = (data['tracks'] as List?) ?? const [];
    final tracks = rawTracks
        .whereType<Map>()
        .map((m) => TrackItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final albumMap = <String, List<TrackItem>>{};
    for (final t in tracks) {
      final key = t.album.isEmpty ? '未知专辑' : t.album;
      albumMap.putIfAbsent(key, () => []).add(t);
    }

    final albums = albumMap.entries.map((e) {
      final list = e.value;
      list.sort((a, b) => a.trackNumber.compareTo(b.trackNumber));
      final first = list.first;
      return AlbumGroup(
        name: e.key,
        artist: first.albumArtist.isNotEmpty ? first.albumArtist : first.artist,
        year: first.year,
        coverTrackId: first.id,
        tracks: list,
      );
    }).toList();

    setState(() {
      _tracks = tracks;
      _albums = albums;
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

  Future<void> _playShuffleTracks() async {
    if (_tracks.isEmpty) return;
    final copy = List<TrackItem>.from(_tracks)..shuffle(Random());
    final ids = copy.take(200).map((t) => t.id).toList();
    await _client.sendCommand('playAll', {'trackIds': ids});
  }

  Future<void> _playShuffleAlbum() async {
    if (_albums.isEmpty) return;
    final album = _albums[Random().nextInt(_albums.length)];
    await _client.sendCommand('playAll', {'trackIds': album.tracks.map((t) => t.id).toList()});
  }

  Future<void> _playYearMix() async {
    final withYear = _tracks.where((t) => t.year >= 1950).toList();
    if (withYear.isEmpty) {
      await _playShuffleTracks();
      return;
    }
    final chosenYear = withYear[Random().nextInt(withYear.length)].year;
    final pool = withYear.where((t) => (t.year - chosenYear).abs() <= 5).toList()..shuffle(Random());
    await _client.sendCommand('playAll', {'trackIds': pool.take(150).map((t) => t.id).toList()});
  }

  Future<void> _playAlbum(AlbumGroup album) async {
    await _client.sendCommand('playAll', {'trackIds': album.tracks.map((t) => t.id).toList()});
  }

  Future<void> _playTrack(TrackItem track) async {
    await _client.sendCommand('playTrack', {'trackId': track.id});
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
                Expanded(child: _buildMainContent(p)),
                _buildSymfoniumBottomBar(p),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 严格 64px 极简左侧图标轨（与 Symfonium 真机图一致）
  Widget _buildLeftRail(SymfoniumPalette p) {
    Widget railBtn(int idx, IconData icon, IconData activeIcon, String tooltip) {
      final selected = _navIndex == idx && _selectedAlbum == null;
      return Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => setState(() {
            _navIndex = idx;
            _selectedAlbum = null;
          }),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: selected ? p.surfaceHigh : Colors.transparent,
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
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            children: [
              // 顶部 34px 与右侧自绘顶栏对齐，同为窗口拖放区
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => CelesteWindowControls.startDrag(),
                onDoubleTap: () => CelesteWindowControls.toggleMaximize(),
                child: const SizedBox(width: 64, height: 34),
              ),
              const SizedBox(height: 6),
              railBtn(0, Icons.home_outlined, Icons.home_rounded, '主页'),
              const SizedBox(height: 20),
              railBtn(1, Icons.library_music_outlined, Icons.library_music_rounded, '曲库（专辑 / 全部曲目）'),
              const SizedBox(height: 20),
              railBtn(2, Icons.search_rounded, Icons.search_rounded, '搜索'),
              const SizedBox(height: 20),
              railBtn(3, Icons.tune_rounded, Icons.tune_rounded, '音频链路与 ECHO 状态'),
            ],
          ),
          railBtn(4, Icons.settings_outlined, Icons.settings_rounded, '设置与主页自定义'),
        ],
      ),
    );
  }

  Widget _buildMainContent(SymfoniumPalette p) {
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

    if (_selectedAlbum != null) {
      return _buildAlbumDetail(_selectedAlbum!, p);
    }

    switch (_navIndex) {
      case 0:
        return _buildSymfoniumHome(p);
      case 1:
        return _buildLibraryPage(p);
      case 2:
        return _buildSearchPage(p);
      case 3:
        return _buildAudioChainPage(p);
      default:
        return _buildSettingsPage(p);
    }
  }

  /// 主页：严格对齐 Symfonium 真机图（顶部居中徽标 + 3 极简工具图标 + 3 枚 Tonal 混播按钮 + 无外框满屏 8 列封面墙）
  Widget _buildSymfoniumHome(SymfoniumPalette p) {
    final recentAlbums = _albums.reversed.take(16).toList();
    return CustomScrollView(
      slivers: [
        if (_showHero)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 14),
              child: Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: p.accent, width: 4.2),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'C',
                      style: TextStyle(
                        color: p.accent,
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '曲库筛选',
                        onPressed: () => setState(() => _navIndex = 1),
                        icon: Icon(Icons.filter_alt_outlined, color: p.accent, size: 22),
                      ),
                      const SizedBox(width: 96),
                      IconButton(
                        tooltip: '播放队列与音质链路',
                        onPressed: () => setState(() => _navIndex = 3),
                        icon: Icon(Icons.playlist_play_rounded, color: p.accent, size: 24),
                      ),
                      const SizedBox(width: 96),
                      IconButton(
                        tooltip: '自定义主页区块',
                        onPressed: () => setState(() => _navIndex = 4),
                        icon: Icon(Icons.dashboard_customize_outlined, color: p.accent, size: 21),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        if (_showMixes)
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                  child: Row(
                    children: [
                      Expanded(child: _tonalMixButton(p, Icons.shuffle_rounded, '曲目混播', _playShuffleTracks)),
                      const SizedBox(width: 12),
                      Expanded(child: _tonalMixButton(p, Icons.album_outlined, '专辑混播', _playShuffleAlbum)),
                      const SizedBox(width: 12),
                      Expanded(child: _tonalMixButton(p, Icons.calendar_today_outlined, '年代混播', _playYearMix)),
                    ],
                  ),
                ),
              ),
            ),
          ),

        if (_showRecentAlbums) ...[
          _sectionHeader(p, '最近添加的专辑', onMore: () => setState(() => _navIndex = 1)),
          _albumCoverGrid(p, recentAlbums),
        ],

        if (_showAllAlbums && _albums.length > 16) ...[
          _sectionHeader(p, '专辑库（共 ${_albums.length} 张）', onMore: () => setState(() => _navIndex = 1)),
          _albumCoverGrid(p, _albums.take(32).toList()),
        ],

        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
  }

  Widget _tonalMixButton(SymfoniumPalette p, IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: p.tonal,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: p.tonalText, size: 20),
              const SizedBox(height: 6),
              Text(label, style: TextStyle(color: p.tonalText, fontSize: 12, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }

  SliverToBoxAdapter _sectionHeader(SymfoniumPalette p, String title, {VoidCallback? onMore}) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 20, 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: TextStyle(color: p.onBg, fontSize: 15, fontWeight: FontWeight.w600)),
            if (onMore != null)
              IconButton(
                onPressed: onMore,
                icon: Icon(Icons.chevron_right_rounded, color: p.accent, size: 22),
              ),
          ],
        ),
      ),
    );
  }

  SliverPadding _albumCoverGrid(SymfoniumPalette p, List<AlbumGroup> list) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 168,
          mainAxisSpacing: 16,
          crossAxisSpacing: 14,
          childAspectRatio: 0.78,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) => _AlbumCoverTile(
            album: list[index],
            client: _client,
            palette: p,
            onOpen: () => setState(() => _selectedAlbum = list[index]),
            onPlay: () => _playAlbum(list[index]),
          ),
          childCount: list.length,
        ),
      ),
    );
  }

  Widget _buildAlbumDetail(AlbumGroup album, SymfoniumPalette p) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 24, 12),
          child: Row(
            children: [
              IconButton(
                onPressed: () => setState(() => _selectedAlbum = null),
                icon: Icon(Icons.arrow_back_rounded, color: p.onBg),
              ),
              const SizedBox(width: 8),
              _CoverImage(client: _client, trackId: album.coverTrackId, size: 72, radius: 10, palette: p),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(album.name, style: TextStyle(color: p.onBg, fontSize: 20, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      '${album.artist} · ${album.tracks.length} 首曲目${album.year > 0 ? ' · ${album.year}' : ''}',
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: () => _playAlbum(album),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('播放整张专辑'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: album.tracks.length,
            itemBuilder: (context, i) {
              final t = album.tracks[i];
              final active = t.id == _playback.trackId;
              return ListTile(
                dense: true,
                leading: SizedBox(
                  width: 28,
                  child: Text(
                    t.trackNumber > 0 ? '${t.trackNumber}' : '${i + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: active ? p.accent : p.muted, fontWeight: active ? FontWeight.w700 : null),
                  ),
                ),
                title: Text(
                  t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: active ? p.accent : p.onBg, fontWeight: active ? FontWeight.w600 : null),
                ),
                subtitle: Text(
                  t.qualityBadge.isNotEmpty ? '${t.artist} · ${t.qualityBadge}' : t.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
                trailing: Text(_fmtDuration(t.duration), style: TextStyle(color: p.muted, fontSize: 12)),
                onTap: () => _playTrack(t),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLibraryPage(SymfoniumPalette p) {
    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: p.onBg,
              unselectedLabelColor: p.muted,
              indicatorColor: p.accent,
              tabs: [
                Tab(text: '专辑 (${_albums.length})'),
                Tab(text: '全部曲目 (${_tracks.length})'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                CustomScrollView(
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                    _albumCoverGrid(p, _albums),
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                ),
                ListView.builder(
                  itemCount: _tracks.length,
                  itemExtent: 56,
                  itemBuilder: (context, i) {
                    final t = _tracks[i];
                    final active = t.id == _playback.trackId;
                    return ListTile(
                      leading: _CoverImage(client: _client, trackId: t.id, size: 40, radius: 6, palette: p),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: active ? p.accent : p.onBg, fontSize: 13)),
                      subtitle: Text(
                        '${t.artist} · ${t.album}${t.qualityBadge.isNotEmpty ? ' · ${t.qualityBadge}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.muted, fontSize: 11),
                      ),
                      trailing: Text(_fmtDuration(t.duration), style: TextStyle(color: p.muted, fontSize: 12)),
                      onTap: () => _playTrack(t),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchPage(SymfoniumPalette p) {
    final q = _searchQuery.trim().toLowerCase();
    final matched = q.isEmpty
        ? _tracks.take(40).toList()
        : _tracks.where((t) =>
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q) ||
            t.album.toLowerCase().contains(q)).take(120).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: TextField(
            autofocus: true,
            style: TextStyle(color: p.onBg),
            decoration: InputDecoration(
              hintText: '搜索曲名、专辑、艺术家…（共 ${_tracks.length} 首）',
              hintStyle: TextStyle(color: p.muted),
              prefixIcon: Icon(Icons.search_rounded, color: p.muted),
              filled: true,
              fillColor: p.rail,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: matched.length,
            itemExtent: 56,
            itemBuilder: (context, i) {
              final t = matched[i];
              return ListTile(
                leading: _CoverImage(client: _client, trackId: t.id, size: 40, radius: 6, palette: p),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.onBg, fontSize: 13)),
                subtitle: Text('${t.artist} · ${t.album}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 11)),
                trailing: Text(_fmtDuration(t.duration), style: TextStyle(color: p.muted, fontSize: 12)),
                onTap: () => _playTrack(t),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAudioChainPage(SymfoniumPalette p) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('音频引擎与 ECHO 实时链路', style: TextStyle(color: p.onBg, fontSize: 18, fontWeight: FontWeight.w600)),
            FilledButton.tonalIcon(
              onPressed: () async {
                final r = await _client.sendCommand('audioReadout');
                if (mounted && r['ok'] == true && r['data'] is Map) {
                  setState(() => _audioReadout = Map<String, dynamic>.from(r['data'] as Map));
                }
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('刷新读数'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: p.rail, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('连接状态：$_statusText', style: TextStyle(color: p.onBg, fontSize: 13)),
              const SizedBox(height: 8),
              Text(
                _audioReadout == null ? '暂无活跃播放会话' : _audioReadout.toString(),
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsPage(SymfoniumPalette p) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('外观与主页自定义（Material 3）', style: TextStyle(color: p.onBg, fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        SwitchListTile(
          title: Text('深色主题（同 Symfonium 参考图）', style: TextStyle(color: p.onBg)),
          value: widget.isDark,
          onChanged: (_) => widget.onToggleTheme(),
        ),
        const Divider(),
        SwitchListTile(
          title: Text('主页显示顶部徽标与工具图标行', style: TextStyle(color: p.onBg)),
          value: _showHero,
          onChanged: (v) => setState(() => _showHero = v),
        ),
        SwitchListTile(
          title: Text('主页显示三枚混播按钮', style: TextStyle(color: p.onBg)),
          value: _showMixes,
          onChanged: (v) => setState(() => _showMixes = v),
        ),
        SwitchListTile(
          title: Text('主页显示「最近添加的专辑」封面墙', style: TextStyle(color: p.onBg)),
          value: _showRecentAlbums,
          onChanged: (v) => setState(() => _showRecentAlbums = v),
        ),
        SwitchListTile(
          title: Text('主页显示「专辑库」封面墙', style: TextStyle(color: p.onBg)),
          value: _showAllAlbums,
          onChanged: (v) => setState(() => _showAllAlbums = v),
        ),
      ],
    );
  }

  /// 标志性 Symfonium 底部进度填充播放条（整条进度推进自带封面动态取色 + PC 快捷控制）
  Widget _buildSymfoniumBottomBar(SymfoniumPalette p) {
    final fillColor = _dynamicBarFill ?? p.defaultBarFill;
    final accentColor = _dynamicBarAccent ?? p.defaultBarAccent;
    final hasTrack = _playback.title.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalWidth = constraints.maxWidth;
          return GestureDetector(
            onTapUp: (details) {
              if (_playback.durationSeconds <= 0 || totalWidth <= 0) return;
              final ratio = (details.localPosition.dx / totalWidth).clamp(0.0, 1.0);
              _client.sendCommand('seek', {'seconds': _playback.durationSeconds * ratio});
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 56,
                color: p.barBg,
                child: Stack(
                  children: [
                    // 封面取色进度填充层
                    AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 220),
                      alignment: Alignment.centerLeft,
                      widthFactor: _playback.progress,
                      heightFactor: 1.0,
                      child: Container(color: fillColor),
                    ),
                    // 前景信息与 PC 控制
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          if (hasTrack)
                            _CoverImage(client: _client, trackId: _playback.trackId, size: 40, radius: 7, palette: p)
                          else
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(color: p.surfaceHigh, borderRadius: BorderRadius.circular(7)),
                              child: Icon(Icons.music_note_rounded, color: p.muted, size: 20),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  hasTrack ? _playback.title : '等待播放 · 点击任意专辑开始',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.onBg, fontSize: 13.5, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  hasTrack ? _playback.artist : _statusText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.onBg.withValues(alpha: 0.78), fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          if (hasTrack)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Text(
                                '${_fmtDuration(_playback.positionSeconds)} / ${_fmtDuration(_playback.durationSeconds)}',
                                style: TextStyle(color: p.onBg.withValues(alpha: 0.75), fontSize: 11.5),
                              ),
                            ),
                          IconButton(
                            tooltip: '上一首',
                            onPressed: () => _client.sendCommand('previous'),
                            icon: Icon(Icons.skip_previous_rounded, color: p.onBg, size: 20),
                          ),
                          IconButton(
                            tooltip: '播放 / 暂停',
                            onPressed: () => _client.sendCommand('togglePlay'),
                            icon: Icon(
                              _playback.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              color: accentColor,
                              size: 26,
                            ),
                          ),
                          IconButton(
                            tooltip: '下一首',
                            onPressed: () => _client.sendCommand('next'),
                            icon: Icon(Icons.skip_next_rounded, color: p.onBg, size: 20),
                          ),
                          SizedBox(
                            width: 90,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2.5,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                                activeTrackColor: accentColor,
                                thumbColor: accentColor,
                                inactiveTrackColor: p.onBg.withValues(alpha: 0.2),
                              ),
                              child: Slider(
                                value: _playback.volume.clamp(0, 100),
                                min: 0,
                                max: 100,
                                onChanged: (v) {
                                  setState(() => _playback = LivePlaybackState(
                                        isPlaying: _playback.isPlaying,
                                        title: _playback.title,
                                        artist: _playback.artist,
                                        album: _playback.album,
                                        trackId: _playback.trackId,
                                        positionSeconds: _playback.positionSeconds,
                                        durationSeconds: _playback.durationSeconds,
                                        volume: v,
                                        isFavorite: _playback.isFavorite,
                                      ));
                                  _client.sendCommand('setVolume', {'volume': v});
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static String _fmtDuration(double sec) {
    if (!sec.isFinite || sec < 0) return '00:00';
    final total = sec.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class _AlbumCoverTile extends StatefulWidget {
  final AlbumGroup album;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  const _AlbumCoverTile({
    required this.album,
    required this.client,
    required this.palette,
    required this.onOpen,
    required this.onPlay,
  });

  @override
  State<_AlbumCoverTile> createState() => _AlbumCoverTileState();
}

class _AlbumCoverTileState extends State<_AlbumCoverTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _CoverImage(
                    client: widget.client,
                    trackId: widget.album.coverTrackId,
                    size: 240,
                    radius: 8,
                    palette: p,
                    expand: true,
                  ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 140),
                    opacity: _hovered ? 1.0 : 0.0,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Material(
                          color: p.accent,
                          shape: const CircleBorder(),
                          elevation: 4,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: widget.onPlay,
                            child: const Padding(
                              padding: EdgeInsets.all(7),
                              child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.onBg, fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
            Text(
              widget.album.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverImage extends StatefulWidget {
  final CelestePipeClient client;
  final String trackId;
  final double size;
  final double radius;
  final SymfoniumPalette palette;
  final bool expand;

  const _CoverImage({
    required this.client,
    required this.trackId,
    required this.size,
    required this.radius,
    required this.palette,
    this.expand = false,
  });

  @override
  State<_CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<_CoverImage> {
  String? _path;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _CoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackId != widget.trackId) {
      _path = null;
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.trackId.isEmpty) return;
    final resolved = await widget.client.resolveCoverPath(widget.trackId, size: widget.size > 160 ? 240 : 120);
    if (mounted && resolved != null && File(resolved).existsSync()) {
      setState(() => _path = resolved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _path != null
        ? Image.file(
            File(_path!),
            fit: BoxFit.cover,
            cacheWidth: widget.size > 160 ? 320 : 120,
            errorBuilder: (_, __, ___) => _placeholder(),
          )
        : _placeholder();

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: widget.expand ? child : SizedBox(width: widget.size, height: widget.size, child: child),
    );
  }

  Widget _placeholder() {
    return Container(
      color: widget.palette.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(Icons.album_rounded, color: widget.palette.muted.withValues(alpha: 0.45), size: widget.size * 0.36),
    );
  }
}
