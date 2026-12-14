import '../models/ui_profile.dart';
import '../widgets/artwork_generator.dart';
import '../widgets/artist_context_menu.dart';
import '../widgets/cascading_context_menu.dart';
import '../widgets/track_context_menu.dart';
import 'dart:math';

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/symfonium_widgets.dart';
import '../widgets/album_context_menu.dart';

enum LibraryCategory {
  albums,
  albumArtists,
  genres,
  tracks,
  playlists,
  files,
  internetRadio,
  composers,
  allArtists,
  compilations,
  years,
  labels,
  favorites,
  recentlyPlayed,
  mostPlayed,
  rated,
  unplayed,
  hiRes,
  formats,
  sampleRates,
  decades,
  sources,
}

const List<SortOption> _albumSortOptions = [
  SortOption('name', '专辑名称', icon: Icons.album_outlined),
  SortOption('artist', '专辑艺术家', icon: Icons.person_outline_rounded),
  SortOption('year', '发行年份', icon: Icons.calendar_today_outlined),
  SortOption('trackCount', '曲目数量', icon: Icons.format_list_numbered_rounded),
  SortOption('duration', '总时长', icon: Icons.timer_outlined),
  SortOption('quality', '音质规格', icon: Icons.graphic_eq_rounded),
  SortOption('random', '随机排序', icon: Icons.shuffle_rounded),
];

const List<SortOption> _artistSortOptions = [
  SortOption('name', '艺术家名称', icon: Icons.person_outline_rounded),
  SortOption('albumCount', '专辑数量', icon: Icons.album_outlined),
  SortOption('trackCount', '曲目数量', icon: Icons.format_list_numbered_rounded),
  SortOption('duration', '总时长', icon: Icons.timer_outlined),
  SortOption('random', '随机排序', icon: Icons.shuffle_rounded),
];

const List<SortOption> _trackSortOptions = [
  SortOption('title', '曲目标题', icon: Icons.music_note_rounded),
  SortOption('artist', '艺术家', icon: Icons.person_outline_rounded),
  SortOption('album', '专辑', icon: Icons.album_outlined),
  SortOption('trackNumber', '曲目号', icon: Icons.format_list_numbered_rounded),
  SortOption('year', '发行年份', icon: Icons.calendar_today_outlined),
  SortOption('duration', '时长', icon: Icons.timer_outlined),
  SortOption('quality', '音质规格', icon: Icons.graphic_eq_rounded),
  SortOption('codec', '音频格式', icon: Icons.audiotrack_rounded),
  SortOption('favorite', '喜欢优先', icon: Icons.favorite_rounded),
];

const List<SortOption> _albumDetailSortOptions = [
  SortOption('trackNumber', '曲目号', icon: Icons.format_list_numbered_rounded),
  SortOption('title', '曲目标题', icon: Icons.music_note_rounded),
  SortOption('artist', '艺术家', icon: Icons.person_outline_rounded),
  SortOption('duration', '时长', icon: Icons.timer_outlined),
  SortOption('favorite', '喜欢优先', icon: Icons.favorite_rounded),
];

const List<SortOption> _artistAlbumSortOptions = [
  SortOption('year', '发行年份', icon: Icons.calendar_today_outlined),
  SortOption('name', '专辑名称', icon: Icons.album_outlined),
  SortOption('trackCount', '曲目数量', icon: Icons.format_list_numbered_rounded),
  SortOption('duration', '总时长', icon: Icons.timer_outlined),
];

const List<SortOption> _artistTrackSortOptions = [
  SortOption('default', '专辑 + 曲目号', icon: Icons.album_outlined),
  SortOption('title', '曲目标题', icon: Icons.music_note_rounded),
  SortOption('year', '发行年份', icon: Icons.calendar_today_outlined),
  SortOption('duration', '时长', icon: Icons.timer_outlined),
  SortOption('quality', '音质规格', icon: Icons.graphic_eq_rounded),
  SortOption('favorite', '喜欢优先', icon: Icons.favorite_rounded),
];

const List<SortOption> _genreSortOptions = [
  SortOption('name', '流派名称', icon: Icons.category_outlined),
  SortOption('trackCount', '曲目数量', icon: Icons.music_note_rounded),
  SortOption('albumCount', '专辑数量', icon: Icons.album_outlined),
  SortOption('duration', '总时长', icon: Icons.timer_outlined),
];

int naturalCompare(String left, String right) {
  final a = left.trim().toLowerCase();
  final b = right.trim().toLowerCase();
  var ai = 0;
  var bi = 0;
  while (ai < a.length && bi < b.length) {
    final ac = a.codeUnitAt(ai);
    final bc = b.codeUnitAt(bi);
    final aDigit = ac >= 48 && ac <= 57;
    final bDigit = bc >= 48 && bc <= 57;
    if (aDigit && bDigit) {
      var aZero = ai;
      while (aZero < a.length && a.codeUnitAt(aZero) == 48) aZero++;
      var bZero = bi;
      while (bZero < b.length && b.codeUnitAt(bZero) == 48) bZero++;
      var aEnd = aZero;
      while (aEnd < a.length) {
        final c = a.codeUnitAt(aEnd);
        if (c < 48 || c > 57) break;
        aEnd++;
      }
      var bEnd = bZero;
      while (bEnd < b.length) {
        final c = b.codeUnitAt(bEnd);
        if (c < 48 || c > 57) break;
        bEnd++;
      }
      final aLength = aEnd - aZero;
      final bLength = bEnd - bZero;
      if (aLength != bLength) return aLength.compareTo(bLength);
      for (var i = 0; i < aLength; i++) {
        final cmp = a.codeUnitAt(aZero + i).compareTo(b.codeUnitAt(bZero + i));
        if (cmp != 0) return cmp;
      }
      ai = aEnd;
      bi = bEnd;
    } else {
      if (ac != bc) return ac.compareTo(bc);
      ai++;
      bi++;
    }
  }
  final aRest = a.length - ai;
  final bRest = b.length - bi;
  return aRest.compareTo(bRest);
}

int stableTextHash(String text) {
  var hash = 0x811c9dc5 & 0x7fffffff;
  for (final code in text.codeUnits) {
    hash ^= code & 0x7fffffff;
    hash = (hash * 16777619) & 0x7fffffff;
  }
  hash ^= hash >> 13;
  hash = (hash * 1274126177) & 0x7fffffff;
  hash ^= hash >> 16;
  return hash & 0x7fffffff;
}

int trackQualityScore(TrackItem track) {
  if (track.bits > 0 && track.sampleRate > 0)
    return track.bits * track.sampleRate;
  if (track.bitrate > 0) return track.bitrate * 1000;
  return 0;
}

int _compareText(String a, String b, bool asc, {bool missingLast = false}) {
  final aMissing = a.trim().isEmpty;
  final bMissing = b.trim().isEmpty;
  if (aMissing != bMissing) {
    if (missingLast) return aMissing ? 1 : -1;
    return aMissing ? -1 : 1;
  }
  final cmp = naturalCompare(a, b);
  return asc ? cmp : -cmp;
}

int _compareNumber(num a, num b, bool asc) {
  final aMissing = !a.isFinite || a <= 0;
  final bMissing = !b.isFinite || b <= 0;
  if (aMissing != bMissing) return aMissing ? 1 : -1;
  if (aMissing) return 0;
  final cmp = a.compareTo(b);
  return asc ? cmp : -cmp;
}

int _compareFavorite(bool a, bool b, bool asc) {
  if (a == b) return 0;
  final cmp = a ? -1 : 1;
  return asc ? cmp : -cmp;
}

int _albumTieBreak(AlbumGroup a, AlbumGroup b) {
  var cmp = naturalCompare(a.name, b.name);
  if (cmp != 0) return cmp;
  cmp = naturalCompare(a.artist, b.artist);
  if (cmp != 0) return cmp;
  return a.year.compareTo(b.year);
}

int _artistTieBreak(ArtistGroup a, ArtistGroup b) =>
    naturalCompare(a.name, b.name);

int _trackTieBreak(TrackItem a, TrackItem b) {
  var cmp = naturalCompare(a.album, b.album);
  if (cmp != 0) return cmp;
  cmp = a.trackNumber.compareTo(b.trackNumber);
  if (cmp != 0) return cmp;
  cmp = naturalCompare(a.title, b.title);
  if (cmp != 0) return cmp;
  return naturalCompare(a.id, b.id);
}

int _genreTieBreak(GenreGroup a, GenreGroup b) =>
    naturalCompare(a.name, b.name);

List<AlbumGroup> sortAlbumsByField(
    Iterable<AlbumGroup> source, String field, bool asc) {
  final list = List<AlbumGroup>.from(source);
  int primary(AlbumGroup a, AlbumGroup b) {
    switch (field) {
      case 'artist':
        return _compareText(a.artist, b.artist, asc, missingLast: true);
      case 'year':
        return _compareNumber(a.year, b.year, asc);
      case 'trackCount':
        return _compareNumber(a.tracks.length, b.tracks.length, asc);
      case 'duration':
        return _compareNumber(a.totalDuration, b.totalDuration, asc);
      case 'quality':
        return _compareNumber(
            a.tracks.isEmpty ? 0 : trackQualityScore(a.tracks.first),
            b.tracks.isEmpty ? 0 : trackQualityScore(b.tracks.first),
            asc);
      case 'random':
        final cmp = stableTextHash('album:${a.artist}|${a.name}|${a.year}')
            .compareTo(stableTextHash('album:${b.artist}|${b.name}|${b.year}'));
        return asc ? cmp : -cmp;
      case 'name':
      default:
        return _compareText(a.name, b.name, asc, missingLast: true);
    }
  }

  list.sort((a, b) {
    final cmp = primary(a, b);
    return cmp != 0 ? cmp : _albumTieBreak(a, b);
  });
  return list;
}

List<ArtistGroup> sortArtistsByField(
    Iterable<ArtistGroup> source, String field, bool asc) {
  final list = List<ArtistGroup>.from(source);
  int primary(ArtistGroup a, ArtistGroup b) {
    switch (field) {
      case 'albumCount':
        return _compareNumber(a.albums.length, b.albums.length, asc);
      case 'trackCount':
        return _compareNumber(a.tracks.length, b.tracks.length, asc);
      case 'duration':
        return _compareNumber(a.totalDuration, b.totalDuration, asc);
      case 'random':
        final cmp = stableTextHash('artist:${a.name}')
            .compareTo(stableTextHash('artist:${b.name}'));
        return asc ? cmp : -cmp;
      case 'name':
      default:
        return _compareText(a.name, b.name, asc, missingLast: true);
    }
  }

  list.sort((a, b) {
    final cmp = primary(a, b);
    return cmp != 0 ? cmp : _artistTieBreak(a, b);
  });
  return list;
}

List<GenreGroup> sortGenresByField(
    Iterable<GenreGroup> source, String field, bool asc) {
  final list = List<GenreGroup>.from(source);
  double duration(GenreGroup group) =>
      group.tracks.fold(0.0, (sum, track) => sum + track.duration);
  int primary(GenreGroup a, GenreGroup b) {
    switch (field) {
      case 'trackCount':
        return _compareNumber(a.tracks.length, b.tracks.length, asc);
      case 'albumCount':
        return _compareNumber(a.albums.length, b.albums.length, asc);
      case 'duration':
        return _compareNumber(duration(a), duration(b), asc);
      case 'name':
      default:
        return _compareText(a.name, b.name, asc, missingLast: true);
    }
  }

  list.sort((a, b) {
    final cmp = primary(a, b);
    return cmp != 0 ? cmp : _genreTieBreak(a, b);
  });
  return list;
}

List<TrackItem> sortTracksByField(
    Iterable<TrackItem> source, String field, bool asc) {
  final list = List<TrackItem>.from(source);
  if (field == 'relevance') return list;
  int primary(TrackItem a, TrackItem b) {
    switch (field) {
      case 'title':
        return _compareText(a.title, b.title, asc, missingLast: true);
      case 'artist':
        return _compareText(a.artist, b.artist, asc, missingLast: true);
      case 'album':
        return _compareText(a.album, b.album, asc, missingLast: true);
      case 'trackNumber':
        final discCmp = _compareNumber(a.discNumber, b.discNumber, asc);
        if (discCmp != 0) return discCmp;
        return _compareNumber(a.trackNumber, b.trackNumber, asc);
      case 'year':
        return _compareNumber(a.year, b.year, asc);
      case 'duration':
        return _compareNumber(a.duration, b.duration, asc);
      case 'quality':
        return _compareNumber(trackQualityScore(a), trackQualityScore(b), asc);
      case 'codec':
        return _compareText(a.codec, b.codec, asc, missingLast: true);
      case 'favorite':
        return _compareFavorite(a.isFavorite, b.isFavorite, asc);
      case 'default':
      default:
        final albumCmp = _compareText(a.album, b.album, asc, missingLast: true);
        if (albumCmp != 0) return albumCmp;
        final discCmp = _compareNumber(a.discNumber, b.discNumber, asc);
        if (discCmp != 0) return discCmp;
        return _compareNumber(a.trackNumber, b.trackNumber, asc);
    }
  }

  list.sort((a, b) {
    final cmp = primary(a, b);
    return cmp != 0 ? cmp : _trackTieBreak(a, b);
  });
  return list;
}

String sortLabelFor(
    List<SortOption> options, String? activeId, String fallback) {
  for (final option in options) {
    if (option.id == activeId) return option.label;
  }
  return fallback;
}

String validSortField(List<SortOption> options, String field, String fallback) {
  for (final option in options) {
    if (option.id == field) return field;
  }
  return fallback;
}

List<String> artistArtworkTrackIds(ArtistGroup artist) {
  final ids = <String>[];
  void add(String id) {
    final trimmed = id.trim();
    if (trimmed.isNotEmpty && !ids.contains(trimmed)) ids.add(trimmed);
  }

  for (final album in artist.albums) {
    add(album.coverTrackId);
    if (ids.length >= 4) break;
  }
  if (ids.length < 4) {
    add(artist.coverTrackId);
    for (final t in artist.tracks.take(4)) {
      add(t.id);
    }
  }
  return ids.take(4).toList();
}

class LibraryHubPage extends StatelessWidget {
  final SymfoniumPalette palette;
  final ValueChanged<LibraryCategory> onSelectCategory;
  final VoidCallback? onOpenTags;
  final Map<LibraryCategory, int> counts;

  const LibraryHubPage({
    super.key,
    required this.palette,
    required this.onSelectCategory,
    this.onOpenTags,
    this.counts = const {},
  });

  static const _core = <(LibraryCategory, IconData, String)>[
    (LibraryCategory.albums, Icons.album_outlined, '专辑'),
    (LibraryCategory.albumArtists, Icons.groups_outlined, '专辑艺术家'),
    (LibraryCategory.allArtists, Icons.people_outline_rounded, '所有艺术家'),
    (LibraryCategory.tracks, Icons.music_note_rounded, '曲目'),
    (LibraryCategory.genres, Icons.style_outlined, '流派'),
    (LibraryCategory.playlists, Icons.queue_music_rounded, '播放列表'),
    (LibraryCategory.files, Icons.folder_outlined, '文件'),
  ];
  static const _habits = <(LibraryCategory, IconData, String)>[
    (LibraryCategory.favorites, Icons.favorite_rounded, '我喜欢的'),
    (LibraryCategory.recentlyPlayed, Icons.history_rounded, '最近播放'),
    (LibraryCategory.mostPlayed, Icons.trending_up_rounded, '最多播放'),
    (LibraryCategory.rated, Icons.star_rounded, '高分评分'),
    (LibraryCategory.unplayed, Icons.do_not_disturb_on_outlined, '从未播放'),
  ];
  static const _hifi = <(LibraryCategory, IconData, String)>[
    (LibraryCategory.hiRes, Icons.high_quality_rounded, 'Hi-Res / 无损'),
    (LibraryCategory.formats, Icons.audiotrack_rounded, '音频格式'),
    (LibraryCategory.sampleRates, Icons.graphic_eq_rounded, '采样率'),
    (LibraryCategory.years, Icons.calendar_today_outlined, '年份'),
    (LibraryCategory.decades, Icons.date_range_outlined, '年代'),
    (LibraryCategory.compilations, Icons.library_music_outlined, '合辑'),
    (LibraryCategory.sources, Icons.devices_outlined, '媒体来源'),
  ];

  static String _unitOf(LibraryCategory cat) => switch (cat) {
        LibraryCategory.albums || LibraryCategory.compilations => '张',
        LibraryCategory.albumArtists || LibraryCategory.allArtists => '位',
        LibraryCategory.playlists ||
        LibraryCategory.files ||
        LibraryCategory.years =>
          '个',
        LibraryCategory.genres ||
        LibraryCategory.formats ||
        LibraryCategory.sampleRates ||
        LibraryCategory.decades ||
        LibraryCategory.sources =>
          '类',
        _ => '首',
      };

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final cardMaxWidth =
        UiProfileController.instance.profile.libraryCardMaxWidth;

    Widget card((LibraryCategory, IconData, String) entry) {
      final (cat, icon, label) = entry;
      final count = counts[cat];
      return Material(
        color: p.surfaceHigh.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onSelectCategory(cat),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: p.accent, size: 30),
              const SizedBox(height: 8),
              Text(label,
                  style: TextStyle(
                      color: p.onBg,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500)),
              if (count != null) ...[
                const SizedBox(height: 3),
                Text('$count ${_unitOf(cat)}',
                    style: TextStyle(color: p.muted, fontSize: 11)),
              ],
            ],
          ),
        ),
      );
    }

    Widget sectionTitle(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 0, 10),
        child: Text(text,
            style: TextStyle(
                color: p.accent, fontSize: 13, fontWeight: FontWeight.w600)));

    // 精选 / HiFi 分区用 Wrap：分类总量一屏放不下时也全部构建，
    // 搜索定位与测试都能直接命中，不受懒加载视口裁剪影响。
    Widget wrapSection(List<(LibraryCategory, IconData, String)> entries) =>
        LayoutBuilder(builder: (context, box) {
          final columns = max(1, (box.maxWidth / cardMaxWidth).ceil());
          final width = (box.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final e in entries)
              SizedBox(width: width, height: 108, child: card(e)),
          ]);
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SymfoniumSubHeader(
            palette: p, title: '媒体库', icon: Icons.library_music_outlined),
        if (onOpenTags != null)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextButton.icon(
                  onPressed: onOpenTags,
                  icon: const Icon(Icons.sell_outlined),
                  label: const Text('标签编辑'))),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 20 + bottomInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                sectionTitle('核心曲库'),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: cardMaxWidth,
                    mainAxisExtent: 108,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: _core.length,
                  itemBuilder: (context, index) => card(_core[index]),
                ),
                sectionTitle('精选与习惯'),
                wrapSection(_habits),
                sectionTitle('HiFi 与维度'),
                wrapSection(_hifi),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class AlbumsGridPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<AlbumGroup> albums;
  final String title;
  final bool preserveOrder;
  final VoidCallback onBack;
  final ValueChanged<AlbumGroup> onOpenAlbum;
  final ValueChanged<AlbumGroup> onPlayAlbum;
  final ValueChanged<List<TrackItem>> onPlayTracks;

  const AlbumsGridPage({
    super.key,
    required this.palette,
    required this.client,
    required this.albums,
    this.title = '专辑',
    this.preserveOrder = false,
    required this.onBack,
    required this.onOpenAlbum,
    required this.onPlayAlbum,
    required this.onPlayTracks,
  });

  @override
  State<AlbumsGridPage> createState() => _AlbumsGridPageState();
}

class _AlbumsGridPageState extends State<AlbumsGridPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  String _filter = '';
  String? _sortField;
  bool _asc = true;

  @override
  void initState() {
    super.initState();
    final controller = UiProfileController.instance;
    final preference = controller.getSort('albums', 'name');
    if (widget.preserveOrder) {
      _sortField = null;
      _asc = true;
    } else {
      _sortField = validSortField(_albumSortOptions, preference.field, 'name');
      _asc = preference.asc;
    }
    AlbumViewState.instance.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _applySort(String field, bool asc) {
    setState(() {
      _sortField = field;
      _asc = asc;
    });
    UiProfileController.instance.setSort('albums', field, asc);
  }

  void _toggleSort() {
    if (_sortField == null) {
      setState(() => _asc = !_asc);
    } else {
      _applySort(_sortField!, !_asc);
    }
  }

  @override
  void dispose() {
    AlbumViewState.instance.removeListener(_changed);
    _searchCtrl.dispose();
    super.dispose();
  }

  List<AlbumGroup> get _sorted {
    final q = _filter.trim().toLowerCase();
    final list = q.isEmpty
        ? List<AlbumGroup>.from(widget.albums)
        : widget.albums
            .where((a) =>
                a.name.toLowerCase().contains(q) ||
                a.artist.toLowerCase().contains(q))
            .toList();
    if (_sortField == null) return _asc ? list : list.reversed.toList();
    return sortAlbumsByField(list, _sortField!, _asc);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final list = AlbumViewState.instance.visible(_sorted);

    return Column(
      children: [
        SymfoniumSubHeader(
            palette: p,
            title: widget.title,
            icon: Icons.album_outlined,
            onBack: widget.onBack),
        SymfoniumActionBar(
          palette: p,
          onPlay: () {
            final all = list.expand((a) => a.tracks).take(300).toList();
            if (all.isNotEmpty) widget.onPlayTracks(all);
          },
          onShuffle: () {
            final all = list.expand((a) => a.tracks).toList()
              ..shuffle(Random());
            if (all.isNotEmpty) widget.onPlayTracks(all.take(200).toList());
          },
        ),
        SymfoniumSortBar(
          palette: p,
          sortLabel: sortLabelFor(_albumSortOptions, _sortField, widget.title),
          ascending: _asc,
          onToggleSort: _toggleSort,
          sortOptions: _albumSortOptions,
          activeSortId: _sortField,
          onSelectSort: (field) => _applySort(field, _asc),
          rightCountText: UiProfileController.instance.profile.showItemCounts
              ? '${list.length} 张专辑'
              : '',
          searchController: _searchCtrl,
          showSearch: _showSearch,
          onToggleSearch: () => setState(() {
            _showSearch = !_showSearch;
            if (!_showSearch) {
              _searchCtrl.clear();
              _filter = '';
            }
          }),
          onSearchChanged: (v) => setState(() => _filter = v),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(20, 2, 20, 20 + bottomInset),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:
                  UiProfileController.instance.profile.libraryCardMaxWidth,
              mainAxisSpacing: _profileSpacing,
              crossAxisSpacing: _profileSpacing,
              childAspectRatio: 0.79,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final album = list[index];
              return AlbumCoverTile(
                album: album,
                onSecondaryTapDown: (d) => showAlbumContextMenu(context,
                    position: d.globalPosition,
                    album: album,
                    client: widget.client,
                    palette: p,
                    onPlay: widget.onPlayAlbum),
                client: widget.client,
                palette: p,
                centerText: true,
                onOpen: () => widget.onOpenAlbum(album),
                onPlay: () => widget.onPlayAlbum(album),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 严格还原 Symfonium 专辑详情 Hero 页（图 3）。
class AlbumDetailPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final AlbumGroup album;
  final List<AlbumGroup> moreByArtist;
  final String currentTrackId;
  final VoidCallback onBack;
  final ValueChanged<AlbumGroup> onOpenAlbum;
  final ValueChanged<String> onOpenArtistName;
  final ValueChanged<TrackItem> onPlayTrack;
  final ValueChanged<List<TrackItem>> onPlayTracks;

  const AlbumDetailPage({
    super.key,
    required this.palette,
    required this.client,
    required this.album,
    required this.moreByArtist,
    required this.currentTrackId,
    required this.onBack,
    required this.onOpenAlbum,
    required this.onOpenArtistName,
    required this.onPlayTrack,
    required this.onPlayTracks,
  });

  @override
  State<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends State<AlbumDetailPage> {
  String _sortField = 'trackNumber';
  bool _asc = true;

  @override
  void initState() {
    super.initState();
    final preference =
        UiProfileController.instance.getSort('albumDetail', 'trackNumber');
    _sortField = validSortField(
        _albumDetailSortOptions, preference.field, 'trackNumber');
    _asc = preference.asc;
  }

  void _applySort(String field, bool asc) {
    setState(() {
      _sortField = field;
      _asc = asc;
    });
    UiProfileController.instance.setSort('albumDetail', field, asc);
  }

  void _toggleSort() => _applySort(_sortField, !_asc);

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final client = widget.client;
    final album = widget.album;
    final moreByArtist = widget.moreByArtist;
    final currentTrackId = widget.currentTrackId;
    final onBack = widget.onBack;
    final onOpenAlbum = widget.onOpenAlbum;
    final onOpenArtistName = widget.onOpenArtistName;
    final onPlayTrack = widget.onPlayTrack;
    final onPlayTracks = widget.onPlayTracks;
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final genre = album.primaryGenre;
    final tracks = sortTracksByField(album.tracks, _sortField, _asc);
    final sortLabel = sortLabelFor(_albumDetailSortOptions, _sortField, '曲目号');

    final profile = UiProfileController.instance.profile;
    final slivers = <Widget>[
      // 顶部通栏宽幅封面 Hero 头图 + 底部渐变 + 居中专辑名
      SliverToBoxAdapter(
        child: SizedBox(
          height: _profileHeaderHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              DetailArtworkBackdrop(
                  client: client,
                  trackId: album.coverTrackId,
                  child: CoverImage(
                    client: client,
                    trackId: album.coverTrackId,
                    artworkId: 'album:${album.name}',
                    radius: 0,
                    decodeSize: 480,
                    palette: p,
                  )),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.35, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.black.withValues(alpha: 0.18),
                      p.bg,
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 6,
                left: 10,
                child: IconButton(
                  tooltip: '返回',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: Colors.white, size: 22),
                ),
              ),
              Positioned(
                left: 28,
                right: 28,
                bottom: 12,
                child: Text(
                  album.name,
                  textAlign: UiProfileController.instance.profile.centerGridText
                      ? TextAlign.center
                      : TextAlign.start,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: p.onBg, fontSize: 26, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),

      // 居中元信息（总时长 · 年份 · 格式 · 位深/采样率）+ 可点击蓝色艺术家名
      SliverToBoxAdapter(
        child: Column(
          children: [
            Text(album.metaSummary,
                style: TextStyle(color: p.muted, fontSize: 12.5)),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => onOpenArtistName(album.artist),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                child: Text(
                  album.artist,
                  style: TextStyle(
                      color: p.accent,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SymfoniumActionBar(
              palette: p,
              compactLeft: true,
              onPlay: () => onPlayTracks(album.tracks),
              onShuffle: () {
                final copy = List<TrackItem>.from(album.tracks)
                  ..shuffle(Random());
                onPlayTracks(copy);
              },
              rightActions: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AlbumFavoriteButton(album: album, client: client),
                  Builder(
                      builder: (c) => IconButton(
                          tooltip: '专辑菜单',
                          icon: const Icon(Icons.more_vert_rounded),
                          onPressed: () {
                            final box = c.findRenderObject()! as RenderBox;
                            showAlbumContextMenu(context,
                                position: box
                                    .localToGlobal(Offset(0, box.size.height)),
                                album: album,
                                client: client,
                                palette: p,
                                onPlay: (a) => onPlayTracks(a.tracks),
                                onOpenArtist: onOpenArtistName);
                          })),
                ],
              ),
            ),
            SymfoniumSortBar(
              palette: p,
              sortLabel: sortLabel,
              ascending: _asc,
              onToggleSort: _toggleSort,
              sortOptions: _albumDetailSortOptions,
              activeSortId: _sortField,
              onSelectSort: (field) => _applySort(field, _asc),
              rightCountText:
                  profile.showItemCounts ? '${tracks.length} 首曲目' : '',
            ),
          ],
        ),
      ),

      // 曲目列表
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) {
            final t = tracks[i];
            final active = t.id == currentTrackId;
            return TrackMenuRegion(
                track: t,
                client: client,
                palette: p,
                child: ListTile(
                  dense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 1),
                  leading: !profile.detailShowTrackNumber
                      ? null
                      : SizedBox(
                          width: 28,
                          child: Text(
                            t.trackNumber > 0 ? '${t.trackNumber}' : '${i + 1}',
                            textAlign: UiProfileController
                                    .instance.profile.centerGridText
                                ? TextAlign.center
                                : TextAlign.start,
                            style: TextStyle(
                              color: active ? p.accent : p.muted,
                              fontSize: 13,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w400,
                            ),
                          ),
                        ),
                  title: Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? p.accent : p.onBg,
                      fontSize: 13.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  subtitle:
                      profile.detailShowComposer && t.qualityBadge.isNotEmpty
                          ? Text(t.qualityBadge,
                              style: TextStyle(color: p.muted, fontSize: 11))
                          : null,
                  trailing: Text(fmtDuration(t.duration),
                      style: TextStyle(color: p.muted, fontSize: 12)),
                  onTap: () => onPlayTrack(t),
                ));
          },
          childCount: tracks.length,
        ),
      ),

      // 来自同艺术家的更多作品
      if (moreByArtist.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 16, 10),
            child: Row(
              children: [
                Text('来自 ${album.artist} 的更多作品',
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 15,
                        fontWeight: FontWeight.w600)),
                const Spacer(),
                IconButton(
                  onPressed: () => onOpenArtistName(album.artist),
                  icon: Icon(Icons.chevron_right_rounded,
                      color: p.accent, size: 22),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 184,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              scrollDirection: Axis.horizontal,
              itemCount: moreByArtist.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final other = moreByArtist[i];
                return SizedBox(
                  width: 132,
                  child: AlbumCoverTile(
                    album: other,
                    client: client,
                    palette: p,
                    centerText: true,
                    showYear: true,
                    onOpen: () => onOpenAlbum(other),
                    onPlay: () => onPlayTracks(other.tracks),
                  ),
                );
              },
            ),
          ),
        ),
      ],

      // 关于区（流派 / 年份 / 媒体源）
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('关于',
                  style: TextStyle(
                      color: p.onBg,
                      fontSize: 15,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              if (genre.isNotEmpty) ...[
                Text('流派', style: TextStyle(color: p.muted, fontSize: 12)),
                const SizedBox(height: 3),
                Text(genre, style: TextStyle(color: p.accent, fontSize: 13)),
                const SizedBox(height: 12),
              ],
              if (album.year > 0) ...[
                Text('年份', style: TextStyle(color: p.muted, fontSize: 12)),
                const SizedBox(height: 3),
                Text('${album.year}',
                    style: TextStyle(color: p.accent, fontSize: 13)),
                const SizedBox(height: 12),
              ],
              Text('媒体源', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 3),
              Text('本地设备', style: TextStyle(color: p.onBg, fontSize: 13)),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        key: const ValueKey('album-detail-bottom-spacer'),
        child: SizedBox(height: 16 + bottomInset),
      ),
    ];
    return CustomScrollView(
      key: const ValueKey('album-detail-scroll'),
      slivers: slivers,
    );
  }
}

/// 严格还原 Symfonium 艺术家 5 列超大圆形头像网格页（图 2）。
class ArtistsGridPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<ArtistGroup> artists;
  final String title;
  final bool preserveOrder;
  final VoidCallback onBack;
  final ValueChanged<ArtistGroup> onOpenArtist;
  final ValueChanged<List<TrackItem>> onPlayTracks;

  const ArtistsGridPage({
    super.key,
    required this.palette,
    required this.client,
    required this.artists,
    this.title = '专辑艺术家',
    this.preserveOrder = false,
    required this.onBack,
    required this.onOpenArtist,
    required this.onPlayTracks,
  });

  @override
  State<ArtistsGridPage> createState() => _ArtistsGridPageState();
}

class _ArtistsGridPageState extends State<ArtistsGridPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  String _filter = '';
  String? _sortField;
  bool _asc = true;
  bool _selecting = false;
  final Set<String> _selected = {};
  void _toggle(ArtistGroup a) => setState(() {
        if (!_selected.remove(a.name)) _selected.add(a.name);
      });

  @override
  void initState() {
    super.initState();
    final controller = UiProfileController.instance;
    final preference = controller.getSort('artists', 'name');
    if (widget.preserveOrder) {
      _sortField = null;
      _asc = true;
    } else {
      _sortField = validSortField(_artistSortOptions, preference.field, 'name');
      _asc = preference.asc;
    }
  }

  void _applySort(String field, bool asc) {
    setState(() {
      _sortField = field;
      _asc = asc;
    });
    UiProfileController.instance.setSort('artists', field, asc);
  }

  void _toggleSort() {
    if (_sortField == null) {
      setState(() => _asc = !_asc);
    } else {
      _applySort(_sortField!, !_asc);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final q = _filter.trim().toLowerCase();
    var list = q.isEmpty
        ? List<ArtistGroup>.from(widget.artists)
        : widget.artists
            .where((a) => a.name.toLowerCase().contains(q))
            .toList();
    if (_sortField == null) {
      if (!_asc) list = list.reversed.toList();
    } else {
      list = sortArtistsByField(list, _sortField!, _asc);
    }
    return Column(
      children: [
        SymfoniumSubHeader(
            palette: p,
            title: widget.title,
            icon: Icons.groups_outlined,
            onBack: widget.onBack),
        Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
                onPressed: () => setState(() {
                      _selecting = !_selecting;
                      _selected.clear();
                    }),
                icon: const Icon(Icons.checklist),
                label: Text(_selecting ? '退出多选' : '多选'))),
        SymfoniumActionBar(
          palette: p,
          onPlay: () {
            final all = list.expand((a) => a.tracks).take(200).toList();
            if (all.isNotEmpty) widget.onPlayTracks(all);
          },
          onShuffle: () {
            final all = list.expand((a) => a.tracks).toList()
              ..shuffle(Random());
            if (all.isNotEmpty) widget.onPlayTracks(all.take(200).toList());
          },
        ),
        SymfoniumSortBar(
          palette: p,
          sortLabel: sortLabelFor(_artistSortOptions, _sortField, widget.title),
          ascending: _asc,
          onToggleSort: _toggleSort,
          sortOptions: _artistSortOptions,
          activeSortId: _sortField,
          onSelectSort: (field) => _applySort(field, _asc),
          rightCountText: UiProfileController.instance.profile.showItemCounts
              ? '${list.length} 位艺术家'
              : '',
          searchController: _searchCtrl,
          showSearch: _showSearch,
          onToggleSearch: () => setState(() {
            _showSearch = !_showSearch;
            if (!_showSearch) {
              _searchCtrl.clear();
              _filter = '';
            }
          }),
          onSearchChanged: (v) => setState(() => _filter = v),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:
                  UiProfileController.instance.profile.libraryCardMaxWidth,
              mainAxisSpacing: _profileSpacing,
              crossAxisSpacing: _profileSpacing,
              childAspectRatio: 0.85,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final artist = list[index];
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onSecondaryTapDown: (d) => showArtistContextMenu(context,
                      position: d.globalPosition,
                      artist: artist,
                      client: widget.client,
                      palette: p,
                      onSelect: () => setState(() {
                            _selecting = true;
                            _selected.add(artist.name);
                          })),
                  onTap: () => _selecting
                      ? _toggle(artist)
                      : widget.onOpenArtist(artist),
                  child: Column(
                    children: [
                      if (_selecting)
                        Align(
                            alignment: Alignment.topLeft,
                            child: Icon(
                                _selected.contains(artist.name)
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: p.accent)),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ProfileArtwork(
                              artworkId: 'artist:${artist.name}',
                              title: artist.name,
                              trackIds: artistArtworkTrackIds(artist),
                              client: widget.client,
                              palette: p,
                              circle: true),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        artist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign:
                            UiProfileController.instance.profile.centerGridText
                                ? TextAlign.center
                                : TextAlign.start,
                        style: TextStyle(
                            color: p.onBg,
                            fontSize: 13,
                            fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (_selecting)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Material(
                  elevation: 6,
                  color: p.surfaceHigh.withValues(alpha: .94),
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(
                                onPressed: () => setState(() =>
                                    _selected.addAll(list.map((a) => a.name))),
                                child: const Text('全选')),
                            TextButton(
                                onPressed: () => setState(() {
                                      for (final a in list) {
                                        if (!_selected.remove(a.name))
                                          _selected.add(a.name);
                                      }
                                    }),
                                child: const Text('反选')),
                            Text(
                                '已选 ${_selected.length} / ${widget.artists.length}'),
                            for (final entry in {
                              'play': '播放',
                              'next': '下一首播放',
                              'queue': '加入队列',
                              'favorite': '喜欢',
                              'playlist': '加入歌单',
                              'mix': '即兴混播'
                            }.entries)
                              TextButton(
                                  onPressed: _selected.isEmpty
                                      ? null
                                      : () async {
                                          final tracks = uniqueArtistTracks(
                                              widget.artists.where((a) =>
                                                  _selected.contains(a.name)));
                                          if (entry.key == 'playlist') {
                                            try {
                                              final names =
                                                  await loadPlaylistNames(
                                                      widget.client);
                                              if (!context.mounted) return;
                                              final action =
                                                  await showCascadingContextMenu<
                                                          String>(context,
                                                      position: const Offset(
                                                          300, 300),
                                                      palette: p,
                                                      items:
                                                          playlistMenuEntries(
                                                              names));
                                              if (action != null &&
                                                  context.mounted)
                                                await runArtistAction(
                                                    context,
                                                    widget.client,
                                                    tracks,
                                                    action);
                                            } catch (e) {
                                              if (context.mounted)
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(SnackBar(
                                                        content: Text('$e')));
                                            }
                                          } else {
                                            await runArtistAction(
                                                context,
                                                widget.client,
                                                tracks,
                                                entry.key);
                                          }
                                        },
                                  child: Text(entry.value)),
                            IconButton(
                                tooltip: '关闭退出多选',
                                onPressed: () => setState(() {
                                      _selecting = false;
                                      _selected.clear();
                                    }),
                                icon: const Icon(Icons.close)),
                          ])))),
      ],
    );
  }
}

class _CompactSortSelector extends StatelessWidget {
  final SymfoniumPalette palette;
  final List<SortOption> options;
  final String activeId;
  final bool ascending;
  final ValueChanged<String> onSelected;
  final VoidCallback onToggle;

  const _CompactSortSelector({
    required this.palette,
    required this.options,
    required this.activeId,
    required this.ascending,
    required this.onSelected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<String>(
          tooltip: '选择排序字段',
          padding: EdgeInsets.zero,
          color: palette.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: palette.border),
          ),
          onSelected: onSelected,
          itemBuilder: (context) => [
            for (final option in options)
              PopupMenuItem<String>(
                value: option.id,
                height: 36,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      child: option.id == activeId
                          ? Icon(Icons.check_rounded,
                              size: 17, color: palette.accent)
                          : option.icon == null
                              ? null
                              : Icon(option.icon!,
                                  size: 17, color: palette.muted),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      option.label,
                      style: TextStyle(
                        color: option.id == activeId
                            ? palette.accent
                            : palette.onBg,
                        fontSize: 13,
                        fontWeight: option.id == activeId
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  sortLabelFor(options, activeId, ''),
                  style: TextStyle(color: palette.muted, fontSize: 12.5),
                ),
                const SizedBox(width: 3),
                Icon(Icons.expand_more_rounded, size: 16, color: palette.muted),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: '切换升序/降序',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          padding: EdgeInsets.zero,
          onPressed: onToggle,
          icon: AnimatedRotation(
            turns: ascending ? 0.0 : 0.5,
            duration: CelesteMotion.fast,
            curve: CelesteMotion.standardCurve,
            child: Icon(Icons.arrow_upward_rounded,
                size: 16, color: palette.muted),
          ),
        ),
      ],
    );
  }
}

/// 严格还原 Symfonium 艺术家详情 Hero 页（图 9）。
class ArtistDetailPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final ArtistGroup artist;
  final String currentTrackId;
  final VoidCallback onBack;
  final ValueChanged<AlbumGroup> onOpenAlbum;
  final ValueChanged<TrackItem> onPlayTrack;
  final ValueChanged<List<TrackItem>> onPlayTracks;

  const ArtistDetailPage({
    super.key,
    required this.palette,
    required this.client,
    required this.artist,
    required this.currentTrackId,
    required this.onBack,
    required this.onOpenAlbum,
    required this.onPlayTrack,
    required this.onPlayTracks,
  });

  @override
  State<ArtistDetailPage> createState() => _ArtistDetailPageState();
}

class _ArtistDetailPageState extends State<ArtistDetailPage> {
  String _albumSort = 'year';
  bool _albumAsc = true;
  String _trackSort = 'default';
  bool _trackAsc = true;

  @override
  void initState() {
    super.initState();
    final controller = UiProfileController.instance;
    final albumPreference = controller.getSort('artistDetailAlbums', 'year');
    _albumSort =
        validSortField(_artistAlbumSortOptions, albumPreference.field, 'year');
    _albumAsc = albumPreference.asc;
    final trackPreference = controller.getSort('artistDetailTracks', 'default');
    _trackSort = validSortField(
        _artistTrackSortOptions, trackPreference.field, 'default');
    _trackAsc = trackPreference.asc;
  }

  void _applyAlbumSort(String field, bool asc) {
    setState(() {
      _albumSort = field;
      _albumAsc = asc;
    });
    UiProfileController.instance.setSort('artistDetailAlbums', field, asc);
  }

  void _toggleAlbumSort() => _applyAlbumSort(_albumSort, !_albumAsc);

  void _applyTrackSort(String field, bool asc) {
    setState(() {
      _trackSort = field;
      _trackAsc = asc;
    });
    UiProfileController.instance.setSort('artistDetailTracks', field, asc);
  }

  void _toggleTrackSort() => _applyTrackSort(_trackSort, !_trackAsc);

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final client = widget.client;
    final artist = widget.artist;
    final currentTrackId = widget.currentTrackId;
    final onBack = widget.onBack;
    final onOpenAlbum = widget.onOpenAlbum;
    final onPlayTrack = widget.onPlayTrack;
    final onPlayTracks = widget.onPlayTracks;
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final albums = sortAlbumsByField(artist.albums, _albumSort, _albumAsc);
    final topTracks = sortTracksByField(artist.tracks, _trackSort, _trackAsc)
        .take(15)
        .toList();
    final genres = artist.genres;
    final trackSortLabel =
        sortLabelFor(_artistTrackSortOptions, _trackSort, '专辑 + 曲目号');

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: _profileHeaderHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DetailArtworkBackdrop(
                    client: client,
                    trackId: artist.coverTrackId,
                    child: ProfileArtwork(
                        artworkId: 'artist:${artist.name}',
                        title: artist.name,
                        trackIds: artistArtworkTrackIds(artist),
                        client: client,
                        palette: p,
                        circle: true)),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.35, 1.0],
                      colors: [
                        Colors.black.withValues(alpha: 0.35),
                        Colors.black.withValues(alpha: 0.2),
                        p.bg,
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  left: 10,
                  child: IconButton(
                    tooltip: '返回',
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white, size: 22),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 12,
                  child: Column(
                    children: [
                      Text(
                        artist.name,
                        textAlign:
                            UiProfileController.instance.profile.centerGridText
                                ? TextAlign.center
                                : TextAlign.start,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: p.onBg,
                            fontSize: 26,
                            fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        UiProfileController.instance.profile.showItemCounts
                            ? '${artist.albums.length} 张专辑 · ${artist.tracks.length} 首曲目 · ${fmtDuration(artist.totalDuration)}'
                            : '',
                        style: TextStyle(color: p.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SymfoniumActionBar(
            palette: p,
            compactLeft: true,
            onPlay: () => onPlayTracks(artist.tracks),
            onShuffle: () {
              final copy = List<TrackItem>.from(artist.tracks)
                ..shuffle(Random());
              onPlayTracks(copy);
            },
            rightActions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ArtistFavoriteButton(artist: artist, client: client),
                Builder(
                    builder: (c) => IconButton(
                        tooltip: '艺术家菜单',
                        onPressed: () {
                          final box = c.findRenderObject()! as RenderBox;
                          showArtistContextMenu(context,
                              position:
                                  box.localToGlobal(Offset(0, box.size.height)),
                              artist: artist,
                              client: client,
                              palette: p);
                        },
                        icon: const Icon(Icons.more_vert_rounded))),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 16, 4),
            child: Row(
              children: [
                Text('专辑',
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 15,
                        fontWeight: FontWeight.w600)),
                const Spacer(),
                _CompactSortSelector(
                  palette: p,
                  options: _artistAlbumSortOptions,
                  activeId: _albumSort,
                  ascending: _albumAsc,
                  onSelected: (field) => _applyAlbumSort(field, _albumAsc),
                  onToggle: _toggleAlbumSort,
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:
                  UiProfileController.instance.profile.libraryCardMaxWidth,
              mainAxisSpacing: _profileSpacing,
              crossAxisSpacing: _profileSpacing,
              childAspectRatio: 0.78,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final al = albums[i];
                return GestureDetector(
                    onSecondaryTapDown: (d) => showAlbumContextMenu(context,
                        position: d.globalPosition,
                        album: al,
                        client: client,
                        palette: p,
                        onPlay: (album) => onPlayTracks(album.tracks)),
                    child: AlbumCoverTile(
                      album: al,
                      client: client,
                      palette: p,
                      centerText: true,
                      showYear: true,
                      onOpen: () => onOpenAlbum(al),
                      onPlay: () => onPlayTracks(al.tracks),
                    ));
              },
              childCount: albums.length,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
            child: Text('热门曲目',
                style: TextStyle(
                    color: p.onBg, fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ),
        SliverToBoxAdapter(
          child: SymfoniumSortBar(
            palette: p,
            sortLabel: trackSortLabel,
            ascending: _trackAsc,
            onToggleSort: _toggleTrackSort,
            sortOptions: _artistTrackSortOptions,
            activeSortId: _trackSort,
            onSelectSort: (field) => _applyTrackSort(field, _trackAsc),
            rightCountText: UiProfileController.instance.profile.showItemCounts
                ? '${topTracks.length} 首曲目'
                : '',
          ),
        ),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              final t = topTracks[i];
              final active = t.id == currentTrackId;
              return TrackMenuRegion(
                  track: t,
                  client: client,
                  palette: p,
                  child: ListTile(
                    dense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 22, vertical: 1),
                    leading: CoverImage(
                        client: client,
                        trackId: t.id,
                        size: 42,
                        radius: 6,
                        palette: p),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: active ? p.accent : p.onBg, fontSize: 13.5),
                    ),
                    subtitle: Text(
                      t.year > 0 ? '${t.album} · ${t.year}' : t.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                    trailing: Text(fmtDuration(t.duration),
                        style: TextStyle(color: p.muted, fontSize: 12)),
                    onTap: () => onPlayTrack(t),
                  ));
            },
            childCount: topTracks.length,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('关于',
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 15,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                if (genres.isNotEmpty) ...[
                  Text('流派', style: TextStyle(color: p.muted, fontSize: 12)),
                  const SizedBox(height: 3),
                  Text(genres.join(' · '),
                      style: TextStyle(color: p.accent, fontSize: 13)),
                  const SizedBox(height: 12),
                ],
                Text('媒体源', style: TextStyle(color: p.muted, fontSize: 12)),
                const SizedBox(height: 3),
                Text('本地设备', style: TextStyle(color: p.onBg, fontSize: 13)),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          key: const ValueKey('artist-detail-bottom-spacer'),
          child: SizedBox(height: 16 + bottomInset),
        ),
      ],
    );
  }
}

/// 严格还原 Symfonium 流派 4 列 2x2 拼贴横幅卡片网格（图 8）。
class GenresGridPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<GenreGroup> genres;
  final VoidCallback onBack;
  final ValueChanged<GenreGroup> onOpenGenre;
  final ValueChanged<List<TrackItem>> onPlayTracks;

  const GenresGridPage({
    super.key,
    required this.palette,
    required this.client,
    required this.genres,
    required this.onBack,
    required this.onOpenGenre,
    required this.onPlayTracks,
  });

  @override
  State<GenresGridPage> createState() => _GenresGridPageState();
}

class _GenresGridPageState extends State<GenresGridPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  String _filter = '';
  String _sortField = 'name';
  bool _asc = true;

  @override
  void initState() {
    super.initState();
    final preference = UiProfileController.instance.getSort('genres', 'name');
    _sortField = validSortField(_genreSortOptions, preference.field, 'name');
    _asc = preference.asc;
  }

  void _applySort(String field, bool asc) {
    setState(() {
      _sortField = field;
      _asc = asc;
    });
    UiProfileController.instance.setSort('genres', field, asc);
  }

  void _toggleSort() => _applySort(_sortField, !_asc);

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final q = _filter.trim().toLowerCase();
    final list = q.isEmpty
        ? List<GenreGroup>.from(widget.genres)
        : widget.genres.where((g) => g.name.toLowerCase().contains(q)).toList();
    final sorted = sortGenresByField(list, _sortField, _asc);

    return Column(
      children: [
        SymfoniumSubHeader(
            palette: p,
            title: '流派',
            icon: Icons.style_outlined,
            onBack: widget.onBack),
        SymfoniumActionBar(
          palette: p,
          onPlay: () {
            final all = sorted.expand((g) => g.tracks).take(200).toList();
            if (all.isNotEmpty) widget.onPlayTracks(all);
          },
          onShuffle: () {
            final all = sorted.expand((g) => g.tracks).toList()
              ..shuffle(Random());
            if (all.isNotEmpty) widget.onPlayTracks(all.take(200).toList());
          },
        ),
        SymfoniumSortBar(
          palette: p,
          sortLabel: sortLabelFor(_genreSortOptions, _sortField, '流派名称'),
          ascending: _asc,
          onToggleSort: _toggleSort,
          sortOptions: _genreSortOptions,
          activeSortId: _sortField,
          onSelectSort: (field) => _applySort(field, _asc),
          rightCountText: UiProfileController.instance.profile.showItemCounts
              ? '${sorted.length} 个流派'
              : '',
          searchController: _searchCtrl,
          showSearch: _showSearch,
          onToggleSearch: () => setState(() {
            _showSearch = !_showSearch;
            if (!_showSearch) {
              _searchCtrl.clear();
              _filter = '';
            }
          }),
          onSearchChanged: (v) => setState(() => _filter = v),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:
                  UiProfileController.instance.profile.libraryCardMaxWidth,
              mainAxisSpacing: _profileSpacing,
              crossAxisSpacing: _profileSpacing,
              mainAxisExtent: 64,
            ),
            itemCount: sorted.length,
            itemBuilder: (context, index) {
              final g = sorted[index];
              final ids = g.coverTrackIds;
              return MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => widget.onOpenGenre(g),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (ids.isNotEmpty)
                          CoverImage(
                              client: widget.client,
                              trackId: ids.first,
                              radius: 8,
                              palette: p),
                        Container(color: Colors.black.withValues(alpha: 0.66)),
                        Row(
                          children: [
                            // 左侧 2x2 四格迷你封面拼贴
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: ids.length >= 4
                                  ? Column(
                                      children: [
                                        Expanded(
                                          child: Row(
                                            children: [
                                              Expanded(
                                                  child: CoverImage(
                                                      client: widget.client,
                                                      trackId: ids[0],
                                                      radius: 0,
                                                      palette: p)),
                                              Expanded(
                                                  child: CoverImage(
                                                      client: widget.client,
                                                      trackId: ids[1],
                                                      radius: 0,
                                                      palette: p)),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: Row(
                                            children: [
                                              Expanded(
                                                  child: CoverImage(
                                                      client: widget.client,
                                                      trackId: ids[2],
                                                      radius: 0,
                                                      palette: p)),
                                              Expanded(
                                                  child: CoverImage(
                                                      client: widget.client,
                                                      trackId: ids[3],
                                                      radius: 0,
                                                      palette: p)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    )
                                  : CoverImage(
                                      client: widget.client,
                                      trackId: ids.isNotEmpty ? ids.first : '',
                                      size: 64,
                                      radius: 0,
                                      palette: p,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: Text(
                                  g.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 严格还原 Symfonium 高密度曲目列表页（图 1）。
class TracksListPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<TrackItem> tracks;
  final String title;
  final IconData icon;
  final bool preserveOrder;
  final bool showPlayCount;
  final String currentTrackId;
  final VoidCallback onBack;
  final ValueChanged<TrackItem> onPlayTrack;
  final ValueChanged<List<TrackItem>> onPlayTracks;

  const TracksListPage({
    super.key,
    required this.palette,
    required this.client,
    required this.tracks,
    this.title = '曲目',
    this.icon = Icons.music_note_rounded,
    required this.currentTrackId,
    this.preserveOrder = false,
    this.showPlayCount = false,
    required this.onBack,
    required this.onPlayTrack,
    required this.onPlayTracks,
  });

  @override
  State<TracksListPage> createState() => _TracksListPageState();
}

class _TracksListPageState extends State<TracksListPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  String _filter = '';
  String? _sortField;
  bool _asc = true;

  @override
  void initState() {
    super.initState();
    final controller = UiProfileController.instance;
    final preference = controller.getSort('tracks', 'title');
    if (widget.preserveOrder) {
      _sortField = null;
      _asc = true;
    } else {
      _sortField = validSortField(_trackSortOptions, preference.field, 'title');
      _asc = preference.asc;
    }
  }

  void _applySort(String field, bool asc) {
    setState(() {
      _sortField = field;
      _asc = asc;
    });
    UiProfileController.instance.setSort('tracks', field, asc);
  }

  void _toggleSort() {
    if (_sortField == null) {
      setState(() => _asc = !_asc);
    } else {
      _applySort(_sortField!, !_asc);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final q = _filter.trim().toLowerCase();
    var list = q.isEmpty
        ? List<TrackItem>.from(widget.tracks)
        : widget.tracks
            .where((t) =>
                t.title.toLowerCase().contains(q) ||
                t.artist.toLowerCase().contains(q) ||
                t.album.toLowerCase().contains(q))
            .toList();
    if (_sortField == null) {
      if (!_asc) list = list.reversed.toList();
    } else {
      list = sortTracksByField(list, _sortField!, _asc);
    }

    return Column(
      children: [
        SymfoniumSubHeader(
            palette: p,
            title: widget.title,
            icon: widget.icon,
            onBack: widget.onBack),
        SymfoniumActionBar(
          palette: p,
          onPlay: () {
            if (list.isNotEmpty) widget.onPlayTracks(list.take(300).toList());
          },
          onShuffle: () {
            final copy = List<TrackItem>.from(list)..shuffle(Random());
            if (copy.isNotEmpty) widget.onPlayTracks(copy.take(200).toList());
          },
        ),
        SymfoniumSortBar(
          palette: p,
          sortLabel: sortLabelFor(_trackSortOptions, _sortField, widget.title),
          ascending: _asc,
          onToggleSort: _toggleSort,
          sortOptions: _trackSortOptions,
          activeSortId: _sortField,
          onSelectSort: (field) => _applySort(field, _asc),
          rightCountText: UiProfileController.instance.profile.showItemCounts
              ? '${list.length} 首曲目'
              : '',
          searchController: _searchCtrl,
          showSearch: _showSearch,
          onToggleSearch: () => setState(() {
            _showSearch = !_showSearch;
            if (!_showSearch) {
              _searchCtrl.clear();
              _filter = '';
            }
          }),
          onSearchChanged: (v) => setState(() => _filter = v),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.only(bottom: bottomInset),
            itemExtent: 58,
            cacheExtent: 600,
            itemCount: list.length,
            itemBuilder: (context, i) {
              final t = list[i];
              final active = t.id == widget.currentTrackId;
              final sub = t.year > 0 ? '${t.artist} · ${t.year}' : t.artist;
              return TrackMenuRegion(
                  track: t,
                  client: widget.client,
                  palette: p,
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18),
                    leading: CoverImage(
                        client: widget.client,
                        trackId: t.id,
                        size: 42,
                        radius: 6,
                        palette: p),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? p.accent : p.onBg,
                        fontSize: 13.5,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    subtitle: Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                    trailing: widget.showPlayCount
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: p.accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${t.playCount} 次播放',
                                  style: TextStyle(
                                    color: p.accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(fmtDuration(t.duration),
                                  style: TextStyle(color: p.muted, fontSize: 12)),
                            ],
                          )
                        : Text(fmtDuration(t.duration),
                            style: TextStyle(color: p.muted, fontSize: 12)),
                    onTap: () => widget.onPlayTrack(t),
                  ));
            },
          ),
        ),
      ],
    );
  }
}

/// 年份 / 本地文件夹等辅助媒体库分组页。
class SimpleGroupGridPage<T> extends StatelessWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final String title;
  final IconData icon;
  final List<T> items;
  final String Function(T) labelOf;
  final String Function(T) subLabelOf;
  final String Function(T) coverIdOf;
  final VoidCallback onBack;
  final ValueChanged<T> onOpenItem;

  const SimpleGroupGridPage({
    super.key,
    required this.palette,
    required this.client,
    required this.title,
    required this.icon,
    required this.items,
    required this.labelOf,
    required this.subLabelOf,
    required this.coverIdOf,
    required this.onBack,
    required this.onOpenItem,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Column(
      children: [
        SymfoniumSubHeader(
            palette: p, title: title, icon: icon, onBack: onBack),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text('暂无数据',
                      style: TextStyle(color: p.muted, fontSize: 14)))
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 4 + bottomInset),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final item = items[i];
                    return ListTile(
                      leading: CoverImage(
                        client: client,
                        trackId: coverIdOf(item),
                        size: 44,
                        radius: 8,
                        palette: p,
                        fallbackIcon: icon,
                      ),
                      title: Text(labelOf(item),
                          style: TextStyle(color: p.onBg, fontSize: 14)),
                      subtitle: Text(subLabelOf(item),
                          style: TextStyle(color: p.muted, fontSize: 12)),
                      trailing: Icon(Icons.chevron_right_rounded,
                          color: p.muted, size: 20),
                      onTap: () => onOpenItem(item),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

double get _profileSpacing =>
    switch (UiProfileController.instance.profile.librarySpacing) {
      'compact' => 8,
      'loose' => 24,
      _ => 14
    };
double get _profileHeaderHeight =>
    switch (UiProfileController.instance.profile.detailHeaderStyle) {
      'compact' => 210,
      'immersive' => 380,
      _ => 268
    };
