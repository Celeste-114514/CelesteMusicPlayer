import 'settings_search_index.dart';
import 'interface_customizer_page.dart';
import 'settings_subpages.dart';
import 'audio_settings_page.dart';
import 'dsp_page.dart';
import '../widgets/track_context_menu.dart';
import '../widgets/artist_context_menu.dart';
import '../widgets/album_context_menu.dart';
import '../widgets/genius_search_dialog.dart';
import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../models/ui_profile.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/symfonium_widgets.dart';
import 'home_page.dart';
import 'library_pages.dart';

const List<SortOption> _searchSortOptions = [
  SortOption('relevance', '相关度', icon: Icons.auto_awesome_rounded),
  SortOption('title', '曲目标题', icon: Icons.music_note_rounded),
  SortOption('artist', '艺术家', icon: Icons.person_outline_rounded),
  SortOption('album', '专辑', icon: Icons.album_outlined),
  SortOption('year', '发行年份', icon: Icons.calendar_today_outlined),
  SortOption('duration', '时长', icon: Icons.timer_outlined),
  SortOption('quality', '音质规格', icon: Icons.graphic_eq_rounded),
];

/// 严格还原 Symfonium 搜索页（顶部圆角搜索栏 + 多选 FilterChips + 仅喜爱的项目开关）。
class SymfoniumSearchPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<TrackItem> tracks;
  final List<AlbumGroup> albums;
  final List<ArtistGroup> artists;
  final List<ArtistGroup> allArtists;
  final List<GenreGroup> genres;
  final String currentTrackId;
  final ValueChanged<AlbumGroup> onOpenAlbum;
  final ValueChanged<ArtistGroup> onOpenArtist;
  final ValueChanged<GenreGroup>? onOpenGenre;
  final ValueChanged<TrackItem> onPlayTrack;

  const SymfoniumSearchPage({
    super.key,
    required this.palette,
    required this.client,
    required this.tracks,
    required this.albums,
    required this.artists,
    this.allArtists = const [],
    this.genres = const [],
    required this.currentTrackId,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    this.onOpenGenre,
    required this.onPlayTrack,
  });

  @override
  State<SymfoniumSearchPage> createState() => _SymfoniumSearchPageState();
}

class _SymfoniumSearchPageState extends State<SymfoniumSearchPage> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';
  bool _favoritesOnly = false;
  String _sortField = 'relevance';
  bool _asc = true;
  bool _artistsExpanded = false;
  bool _albumsExpanded = false;
  final Set<String> _filters = {'albumArtists', 'albums', 'tracks'};

  @override
  void initState() {
    super.initState();
    final preference =
        UiProfileController.instance.getSort('search', 'relevance');
    _sortField =
        validSortField(_searchSortOptions, preference.field, 'relevance');
    _asc = preference.asc;
  }

  void _applySort(String field, bool asc) {
    setState(() {
      _sortField = field;
      _asc = asc;
    });
    UiProfileController.instance.setSort('search', field, asc);
  }

  void _toggleSort() => _applySort(_sortField, !_asc);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleFilter(String key) {
    setState(() {
      if (key == 'all') {
        if (_filters.length >= 5) {
          _filters
            ..clear()
            ..addAll(['albumArtists', 'albums', 'tracks']);
        } else {
          _filters.addAll([
            'albumArtists',
            'albums',
            'tracks',
            'allArtists',
            'genres',
          ]);
        }
        return;
      }
      if (_filters.contains(key)) {
        if (_filters.length > 1) _filters.remove(key);
      } else {
        _filters.add(key);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final q = _query.trim().toLowerCase();

    // 艺术家：专辑艺术家查 widget.artists，所有艺术家查 widget.allArtists，
    // 两者都勾选时按名称去重合并；「仅喜爱」只保留含喜爱曲目的艺术家。
    final matchedArtists = <ArtistGroup>[];
    if (q.isNotEmpty &&
        (_filters.contains('albumArtists') ||
            _filters.contains('allArtists'))) {
      final pool = <ArtistGroup>[
        if (_filters.contains('albumArtists')) ...widget.artists,
        if (_filters.contains('allArtists'))
          ...(widget.allArtists.isNotEmpty
              ? widget.allArtists
              : widget.artists),
      ];
      final seenNames = <String>{};
      for (final a in pool) {
        if (!a.name.toLowerCase().contains(q)) continue;
        if (_favoritesOnly && !a.tracks.any((t) => t.isFavorite)) continue;
        if (seenNames.add(a.name.toLowerCase())) matchedArtists.add(a);
      }
    }

    final matchedAlbums = q.isEmpty || !_filters.contains('albums')
        ? const <AlbumGroup>[]
        : widget.albums
            .where((a) =>
                (a.name.toLowerCase().contains(q) ||
                    a.artist.toLowerCase().contains(q)) &&
                (!_favoritesOnly || a.tracks.any((t) => t.isFavorite)))
            .toList();

    final matchedGenres = q.isEmpty || !_filters.contains('genres')
        ? const <GenreGroup>[]
        : widget.genres
            .where((g) =>
                g.name.toLowerCase().contains(q) &&
                (!_favoritesOnly || g.tracks.any((t) => t.isFavorite)))
            .toList();

    // 横向区默认展示前 24 条，超出时末尾提供「展开全部」按钮，不再固定截断。
    final visibleArtists =
        _artistsExpanded ? matchedArtists : matchedArtists.take(24).toList();
    final visibleAlbums =
        _albumsExpanded ? matchedAlbums : matchedAlbums.take(24).toList();

    final List<TrackItem> filteredTracks =
        q.isEmpty || !_filters.contains('tracks')
            ? const <TrackItem>[]
            : widget.tracks.where((t) {
                if (_favoritesOnly && !t.isFavorite) return false;
                return t.title.toLowerCase().contains(q) ||
                    t.artist.toLowerCase().contains(q) ||
                    t.album.toLowerCase().contains(q);
              }).toList();
    final List<TrackItem> sortedTracks = _sortField == 'relevance'
        ? (_asc ? filteredTracks : filteredTracks.reversed.toList())
        : sortTracksByField(filteredTracks, _sortField, _asc);
    final matchedTracks = sortedTracks;

    final hasResults = matchedArtists.isNotEmpty ||
        matchedAlbums.isNotEmpty ||
        matchedGenres.isNotEmpty ||
        matchedTracks.isNotEmpty;

    return Column(
      children: [
        // 顶部深色筛选面板区（与真机图 6 一致）
        Container(
          color: p.rail.withValues(alpha: 0.7),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      onChanged: (v) => setState(() => _query = v),
                      style: TextStyle(color: p.onBg, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: '搜索一下',
                        hintStyle: TextStyle(color: p.muted, fontSize: 14),
                        filled: true,
                        fillColor: p.surfaceHigh,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                onPressed: () {
                                  _controller.clear();
                                  setState(() => _query = '');
                                },
                                icon: Icon(Icons.close_rounded,
                                    color: p.muted, size: 18),
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      final q = _controller.text.trim();
                      if (widget.client != null) {
                        showGeniusSearchDialog(
                          context,
                          client: widget.client!,
                          palette: p,
                          initialQuery: q,
                        );
                      } else if (q.isNotEmpty) {
                        openMusicSearch(q, genius: true);
                      }
                    },
                    icon: const Icon(Icons.travel_explore_rounded, size: 18),
                    label: const Text('Genius 搜索'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _chip(
                      p, 'all', '全部', Icons.apps_rounded, _filters.length >= 5),
                  _chip(p, 'albumArtists', '专辑艺术家', Icons.groups_outlined,
                      _filters.contains('albumArtists')),
                  _chip(p, 'albums', '专辑', Icons.album_outlined,
                      _filters.contains('albums')),
                  _chip(p, 'tracks', '曲目', Icons.music_note_rounded,
                      _filters.contains('tracks')),
                  _chip(p, 'allArtists', '所有艺术家', Icons.people_outline_rounded,
                      _filters.contains('allArtists')),
                  _chip(p, 'genres', '流派', Icons.style_outlined,
                      _filters.contains('genres')),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    height: 30,
                    child: FittedBox(
                      child: Switch(
                        value: _favoritesOnly,
                        onChanged: (v) => setState(() => _favoritesOnly = v),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('仅喜爱的项目',
                      style: TextStyle(
                          color: p.onBg.withValues(alpha: 0.88), fontSize: 13)),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: !hasResults
              ? Align(
                  alignment: const Alignment(0, -0.78),
                  child: Text('无结果',
                      style: TextStyle(color: p.muted, fontSize: 13.5)),
                )
              : CustomScrollView(
                  cacheExtent: 600,
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 14)),
                    if (matchedArtists.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('艺术家 (${matchedArtists.length})',
                                  style: TextStyle(
                                      color: p.accent,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 120,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: visibleArtists.length +
                                      (matchedArtists.length >
                                              visibleArtists.length
                                          ? 1
                                          : 0),
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 14),
                                  itemBuilder: (_, i) {
                                    if (i == visibleArtists.length) {
                                      return SizedBox(
                                        width: 88,
                                        child: Center(
                                          child: TextButton(
                                            onPressed: () => setState(
                                                () => _artistsExpanded = true),
                                            child: Text(
                                              '展开全部（共 ${matchedArtists.length} 项）',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                  color: p.accent,
                                                  fontSize: 12),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    final a = visibleArtists[i];
                                    return GestureDetector(
                                      onTap: () => widget.onOpenArtist(a),
                                      onSecondaryTapDown: (d) =>
                                          showArtistContextMenu(context,
                                              position: d.globalPosition,
                                              artist: a,
                                              client: widget.client,
                                              palette: p),
                                      child: SizedBox(
                                        width: 88,
                                        child: Column(
                                          children: [
                                            CoverImage(
                                              client: widget.client,
                                              trackId: a.coverTrackId,
                                              size: 82,
                                              circle: true,
                                              palette: p,
                                              fallbackIcon:
                                                  Icons.person_outline_rounded,
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              a.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                  color: p.onBg, fontSize: 12),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                          ),
                        ),
                      ),
                    if (matchedAlbums.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('专辑 (${matchedAlbums.length})',
                                  style: TextStyle(
                                      color: p.accent,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 174,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: visibleAlbums.length +
                                      (matchedAlbums.length >
                                              visibleAlbums.length
                                          ? 1
                                          : 0),
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 12),
                                  itemBuilder: (_, i) {
                                    if (i == visibleAlbums.length) {
                                      return SizedBox(
                                        width: 128,
                                        child: Center(
                                          child: TextButton(
                                            onPressed: () => setState(
                                                () => _albumsExpanded = true),
                                            child: Text(
                                              '展开全部（共 ${matchedAlbums.length} 项）',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                  color: p.accent,
                                                  fontSize: 12),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    final al = visibleAlbums[i];
                                    return SizedBox(
                                      width: 128,
                                      child: AlbumCoverTile(
                                        album: al,
                                        client: widget.client,
                                        palette: p,
                                        onSecondaryTapDown: (d) =>
                                            showAlbumContextMenu(context,
                                                position: d.globalPosition,
                                                album: al,
                                                client: widget.client,
                                                palette: p,
                                                onPlay: (_) =>
                                                    widget.onOpenAlbum(al)),
                                        onOpen: () => widget.onOpenAlbum(al),
                                        onPlay: () => widget.onOpenAlbum(al),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                          ),
                        ),
                      ),
                    if (matchedGenres.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('流派 (${matchedGenres.length})',
                                  style: TextStyle(
                                      color: p.accent,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final g in matchedGenres)
                                    TactilePress(
                                      onTap: () =>
                                          widget.onOpenGenre?.call(g),
                                      pressedScale: 0.94,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: p.surfaceHigh
                                              .withValues(alpha: 0.55),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                              color: p.accent
                                                  .withValues(alpha: 0.25)),
                                        ),
                                        child: Text(
                                          '${g.name} · ${g.tracks.length} 首',
                                          style: TextStyle(
                                              color: p.onBg, fontSize: 12.5),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                            ],
                          ),
                        ),
                      ),
                    if (matchedTracks.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('曲目 (${matchedTracks.length})',
                                  style: TextStyle(
                                      color: p.accent,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              SymfoniumSortBar(
                                palette: p,
                                sortLabel: sortLabelFor(
                                    _searchSortOptions, _sortField, '相关度'),
                                ascending: _asc,
                                onToggleSort: _toggleSort,
                                sortOptions: _searchSortOptions,
                                activeSortId: _sortField,
                                onSelectSort: (field) =>
                                    _applySort(field, _asc),
                              ),
                              const SizedBox(height: 2),
                            ],
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverFixedExtentList(
                          itemExtent: 58,
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final t = matchedTracks[index];
                              final active = t.id == widget.currentTrackId;
                              return TrackMenuRegion(
                                  track: t,
                                  client: widget.client,
                                  palette: p,
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 4),
                                    leading: CoverImage(
                                        client: widget.client,
                                        trackId: t.id,
                                        size: 40,
                                        radius: 6,
                                        palette: p),
                                    title: Text(
                                      t.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: active ? p.accent : p.onBg,
                                          fontSize: 13.5),
                                    ),
                                    subtitle: Text(
                                      '${t.artist} · ${t.album}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: p.muted, fontSize: 12),
                                    ),
                                    trailing: Text(fmtDuration(t.duration),
                                        style: TextStyle(
                                            color: p.muted, fontSize: 12)),
                                    onTap: () => widget.onPlayTrack(t),
                                  ));
                            },
                            childCount: matchedTracks.length,
                          ),
                        ),
                      ),
                    ],
                    SliverToBoxAdapter(
                        child: SizedBox(height: 20 + bottomInset)),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _chip(SymfoniumPalette p, String key, String label, IconData icon,
      bool selected) {
    return TactilePress(
      onTap: () => _toggleFilter(key),
      pressedScale: 0.94,
      child: AnimatedContainer(
        duration: CelesteMotion.fast,
        curve: CelesteMotion.standardCurve,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? p.tonal.withValues(alpha: 0.72)
              : p.surfaceHigh.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? p.accent.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected && key != 'all' ? Icons.check_rounded : icon,
              size: 14,
              color: selected ? p.tonalText : p.accent,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? p.tonalText : p.onBg.withValues(alpha: 0.82),
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 严格还原 Symfonium 分组圆角卡片设置页（图 5）+ 真实可用的「界面」和「播放」二级设置页。
class SymfoniumSettingsPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final HomeSectionConfig homeConfig;
  final VoidCallback onHomeConfigChanged;
  final Map<String, dynamic>? audioReadout;
  final VoidCallback onRefreshAudioReadout;
  final int trackCount;
  final int albumCount;
  final String? initialSubPage;
  final CelestePipeClient? client;

  const SymfoniumSettingsPage({
    super.key,
    required this.palette,
    required this.isDark,
    required this.onToggleTheme,
    required this.homeConfig,
    required this.onHomeConfigChanged,
    required this.audioReadout,
    required this.onRefreshAudioReadout,
    required this.trackCount,
    required this.albumCount,
    this.initialSubPage,
    this.client,
  });

  @override
  State<SymfoniumSettingsPage> createState() => _SymfoniumSettingsPageState();
}

class _SymfoniumSettingsPageState extends State<SymfoniumSettingsPage> {
  String? _subPage;

  @override
  void initState() {
    super.initState();
    _subPage = widget.initialSubPage;
  }

  @override
  void didUpdateWidget(covariant SymfoniumSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.client != oldWidget.client) {
      defs = [];
      requested = false;
      if (search.text.trim().isNotEmpty) loadIndex();
    }
    if (widget.initialSubPage != oldWidget.initialSubPage &&
        widget.initialSubPage != null) {
      search.clear();
      target = null;
      _subPage = widget.initialSubPage;
    }
  }

  final search = TextEditingController();
  String? target;
  List<Map> defs = [];
  bool requested = false;
  Future<void> loadIndex() async {
    final client = widget.client;
    if (requested || client == null) return;
    requested = true;
    try {
      final reply = await client.sendCommand('settings', {'operation': 'get'});
      final data = reply['data'];
      if (!mounted || widget.client != client) return;
      if (data is Map && data['defs'] is List)
        setState(() => defs = (data['defs'] as List).whereType<Map>().toList());
      else
        requested = false;
    } catch (_) {
      requested = false;
    }
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void select(String? id, [String? item]) {
    search.clear();
    setState(() {
      _subPage = id;
      target = item;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 760;
        final p = widget.palette;
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        final id = _subPage == 'about' ? 'advanced' : _subPage ?? 'interface';
        final selected = id == 'dsp' ? 'playback' : id;
        final info = sections[selected] ?? sections['interface']!;
        final query = search.text.trim();
        final rail = Material(
            color: p.rail,
            child: Column(children: [
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                      controller: search,
                      onChanged: (v) {
                        if (v.trim().isNotEmpty) loadIndex();
                        setState(() {});
                      },
                      style: TextStyle(color: p.onBg),
                      decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: p.surfaceHigh,
                          hintText: '搜索设置项…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清空',
                                  onPressed: () {
                                    search.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.clear)),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none)))),
              Expanded(
                  child: ListView(
                      key: ValueKey(query),
                      primary: false,
                      padding: EdgeInsets.only(
                          left: 8, right: 8, bottom: bottomInset),
                      children: [
                    if (query.isEmpty)
                      for (final e in sections.entries)
                        ListTile(
                            dense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            minLeadingWidth: 20,
                            shape: const StadiumBorder(),
                            selected: wide && selected == e.key,
                            selectedColor: p.accent,
                            selectedTileColor: p.surfaceHigh,
                            textColor: p.onBg,
                            iconColor: p.onBg,
                            leading: Icon(e.value.$1, size: 20),
                            title: Text(e.value.$2),
                            subtitle: Text(e.value.$3,
                                style: TextStyle(color: p.muted, fontSize: 11)),
                            onTap: () => select(e.key))
                    else
                      ...results(query, p)
                  ]))
            ]));
        if (!wide && _subPage == null) return rail;
        final VoidCallback? back = wide ? null : () => select(null);
        final Widget page = switch (id) {
          'lyrics' ||
          'sources' ||
          'cache' ||
          'system' ||
          'dsp' when widget.client == null =>
            Column(children: [
              SymfoniumSubHeader(
                  palette: p,
                  title: '设置',
                  icon: Icons.settings_outlined,
                  onBack: back),
              const Material(child: ListTile(title: Text('后台尚未连接，请连接后重试'))),
            ]),
          'interface' => KeyedSubtree(
              key: const ValueKey('settings_interface'),
              child: InterfaceCustomizerPage(onBack: back)),
          'playback' => KeyedSubtree(
              key: const ValueKey('settings_playback'),
              child: widget.client == null
                  ? _buildPlaybackSubPage(p, back)
                  : AudioSettingsPage(
                      client: widget.client!,
                      palette: p,
                      onBack: back,
                      onOpenDsp: () => select('dsp'))),
          'dsp' => DspPage(
              client: widget.client!,
              palette: p,
              onBack: () => select('playback')),
          'lyrics' => LyricsSettingsPage(
              client: widget.client!, palette: p, onBack: back),
          'sources' =>
            MediaSourcesPage(client: widget.client!, palette: p, onBack: back),
          'system' => GeneralSystemSettingsPage(
              client: widget.client!, palette: p, onBack: back),
          'cache' => CacheOnlineSettingsPage(
              client: widget.client!, palette: p, onBack: back),
          'about' || 'advanced' => widget.client == null
              ? _buildAboutSubPage(p, back)
              : AdvancedAboutPage(
                  client: widget.client!, palette: p, onBack: back),
          _ => const SizedBox.shrink(),
        };
        final detail = Column(children: [
          if (wide && id != 'dsp')
            ListTile(
                title: Text(info.$2,
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 20,
                        fontWeight: FontWeight.w600)),
                subtitle: Text(info.$3, style: TextStyle(color: p.muted))),
          if (target != null)
            Material(
                color: p.surfaceHigh,
                child: ListTile(
                    dense: true,
                    leading: Icon(Icons.search, color: p.accent),
                    title: Text('定位到「$target」'),
                    trailing: IconButton(
                        tooltip: '关闭定位提示',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => target = null)))),
          Expanded(child: KeyedSubtree(key: ValueKey(id), child: page))
        ]);
        if (!wide) return detail;
        return Row(children: [
          SizedBox(width: 240, child: rail),
          VerticalDivider(width: 1, color: p.muted.withValues(alpha: .25)),
          Expanded(child: detail)
        ]);
      });
  Iterable<Widget> results(String query, SymfoniumPalette p) sync* {
    bool found = false;
    for (final e in sections.entries) {
      final names = matches(e.key, query, defs).toList();
      if (names.isEmpty) continue;
      found = true;
      yield Padding(
          padding: const EdgeInsets.all(10),
          child: Text(e.value.$2, style: TextStyle(color: p.accent)));
      for (final name in names)
        yield ListTile(
            dense: true,
            textColor: p.onBg,
            title: Text(name),
            onTap: () => select(e.key, name));
    }
    if (!found) yield const Center(child: Text('未找到相关设置'));
  }

  Widget _buildPlaybackSubPage(SymfoniumPalette p, VoidCallback? back) {
    final r = widget.audioReadout;
    return ListView(
      padding: EdgeInsets.fromLTRB(
          16, 4, 18, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        SymfoniumSubHeader(
          palette: p,
          title: '播放与 音频链路',
          onBack: back,
          trailing: FilledButton.tonalIcon(
            onPressed: widget.onRefreshAudioReadout,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('刷新状态'),
          ),
        ),
        _groupTitle(p, '当前输出读数'),
        _cardContainer(
          p,
          Padding(
            padding: const EdgeInsets.all(16),
            child: r == null
                ? Text('暂无实时音频读数（开始播放后将展示完整 原生解码与输出参数）',
                    style: TextStyle(color: p.muted, fontSize: 13))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: r.entries
                        .map((e) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 170,
                                    child: Text(e.key,
                                        style: TextStyle(
                                            color: p.muted, fontSize: 13)),
                                  ),
                                  Expanded(
                                    child: Text('${e.value}',
                                        style: TextStyle(
                                            color: p.onBg,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500)),
                                  ),
                                ],
                              ),
                            ))
                        .toList(),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutSubPage(SymfoniumPalette p, VoidCallback? back) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
          16, 4, 18, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        SymfoniumSubHeader(palette: p, title: '关于 Celeste', onBack: back),
        _cardContainer(
          p,
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Celeste Music Player · Flutter Windows 原生界面',
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(
                  '设计语言：Symfonium Material Design 3\n'
                  '架构：Flutter Windows 原生前端 + Win32 C++ OVERLAPPED 命名管道桥接 + C# 无窗口后台（P2 SQLite 统一元数据 + 原生音频宿主）\n'
                  '当前曲库：${widget.trackCount} 首曲目 · ${widget.albumCount} 张专辑',
                  style: TextStyle(color: p.muted, fontSize: 13, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupTitle(SymfoniumPalette p, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      child: Text(text,
          style: TextStyle(
              color: p.accent, fontSize: 13, fontWeight: FontWeight.w600)),
    );
  }

  Widget _cardContainer(SymfoniumPalette p, Widget child) {
    return Material(
      color: widget.isDark
          ? const Color(0xFF182234)
          : p.surfaceHigh.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
