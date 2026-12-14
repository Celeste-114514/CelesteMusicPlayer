import '../models/ui_profile.dart';
import '../widgets/artwork_generator.dart';
import '../widgets/artist_context_menu.dart';
import '../widgets/cascading_context_menu.dart';
import '../widgets/track_context_menu.dart';
import 'dart:math';

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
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

  const LibraryHubPage({
    super.key,
    required this.palette,
    required this.onSelectCategory,
    this.onOpenTags,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    const entries = <(LibraryCategory, IconData, String)>[
      (LibraryCategory.albums, Icons.album_outlined, '专辑'),
      (LibraryCategory.albumArtists, Icons.groups_outlined, '专辑艺术家'),
      (LibraryCategory.genres, Icons.style_outlined, '流派'),
      (LibraryCategory.tracks, Icons.music_note_rounded, '曲目'),
      (LibraryCategory.playlists, Icons.queue_music_rounded, '播放列表'),
      (LibraryCategory.files, Icons.folder_outlined, '文件'),
      (LibraryCategory.internetRadio, Icons.radio_outlined, '网络收音机'),
      (LibraryCategory.composers, Icons.person_search_outlined, '作曲家'),
      (LibraryCategory.allArtists, Icons.people_outline_rounded, '所有艺术家'),
      (LibraryCategory.compilations, Icons.library_music_outlined, '合辑'),
      (LibraryCategory.years, Icons.calendar_today_outlined, '年份'),
      (LibraryCategory.labels, Icons.label_outline_rounded, '音乐厂牌'),
    ];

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
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(18, 6, 18, 20 + bottomInset),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:
                  UiProfileController.instance.profile.libraryCardMaxWidth,
              mainAxisExtent: 108,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final (cat, icon, label) = entries[index];
              return Material(
                color: p.surfaceHigh.withValues(alpha: 0.58),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onSelectCategory(cat),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, color: p.accent, size: 33),
                      const SizedBox(height: 12),
                      Text(label,
                          style: TextStyle(
                              color: p.onBg,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500)),
                    ],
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
  @override
  void initState() {
    super.initState();
    AlbumViewState.instance.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  String _filter = '';
  int _sortMode = -1; // 0=短标题, 1=艺术家, 2=年份
  bool _asc = true;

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
    if (widget.preserveOrder && _sortMode == -1)
      return _asc ? list : list.reversed.toList();
    list.sort((a, b) {
      int cmp;
      if (_sortMode == 1) {
        cmp = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
      } else if (_sortMode == 2) {
        cmp = a.year.compareTo(b.year);
      } else {
        cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      return _asc ? cmp : -cmp;
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final list = AlbumViewState.instance.visible(_sorted);
    const labels = ['短标题', '艺术家', '年份'];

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
          sortLabel: _sortMode == -1
              ? (widget.preserveOrder ? widget.title : labels[0])
              : labels[_sortMode],
          ascending: _asc,
          onToggleSort: () => setState(() => _asc = !_asc),
          onSwitchSortField: () =>
              setState(() => _sortMode = (_sortMode + 1) % labels.length),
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
class AlbumDetailPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final genre = album.primaryGenre;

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
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 6),
              child: Row(
                children: [
                  Text('曲目号 ↑', style: TextStyle(color: p.muted, fontSize: 12)),
                  const Spacer(),
                  if (UiProfileController.instance.profile.showItemCounts)
                    Text('${album.tracks.length} 首曲目',
                        style: TextStyle(color: p.muted, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),

      // 曲目列表
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) {
            final t = album.tracks[i];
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
          childCount: album.tracks.length,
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
  bool _asc = true;
  bool _selecting = false;
  final Set<String> _selected = {};
  void _toggle(ArtistGroup a) => setState(() {
        if (!_selected.remove(a.name)) _selected.add(a.name);
      });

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
        ? List<ArtistGroup>.from(widget.artists)
        : widget.artists
            .where((a) => a.name.toLowerCase().contains(q))
            .toList();
    if (!widget.preserveOrder)
      list.sort((a, b) {
        final cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return _asc ? cmp : -cmp;
      });

    if (widget.preserveOrder && !_asc) list.setAll(0, list.reversed.toList());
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
          sortLabel: '排序名',
          ascending: _asc,
          onToggleSort: () => setState(() => _asc = !_asc),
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

/// 严格还原 Symfonium 艺术家详情 Hero 页（图 9）。
class ArtistDetailPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final topTracks = artist.tracks.take(15).toList();
    final genres = artist.genres;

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
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 10),
            child: Text('专辑',
                style: TextStyle(
                    color: p.onBg, fontSize: 15, fontWeight: FontWeight.w600)),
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
                final al = artist.albums[i];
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
              childCount: artist.albums.length,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
            child: Text('热门曲目',
                style: TextStyle(
                    color: p.onBg, fontSize: 15, fontWeight: FontWeight.w600)),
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
  bool _asc = true;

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
    list.sort((a, b) {
      final cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return _asc ? cmp : -cmp;
    });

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
            final all = list.expand((g) => g.tracks).take(200).toList();
            if (all.isNotEmpty) widget.onPlayTracks(all);
          },
          onShuffle: () {
            final all = list.expand((g) => g.tracks).toList()
              ..shuffle(Random());
            if (all.isNotEmpty) widget.onPlayTracks(all.take(200).toList());
          },
        ),
        SymfoniumSortBar(
          palette: p,
          sortLabel: '名称',
          ascending: _asc,
          onToggleSort: () => setState(() => _asc = !_asc),
          rightCountText: UiProfileController.instance.profile.showItemCounts
              ? '${list.length} 个流派'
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
            itemCount: list.length,
            itemBuilder: (context, index) {
              final g = list[index];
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
  final bool preserveOrder;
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
    required this.currentTrackId,
    this.preserveOrder = false,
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
  int _sortMode = -1; // 0=短标题, 1=艺术家, 2=年份, 3=时长
  bool _asc = true;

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
        ? List<TrackItem>.from(widget.tracks)
        : widget.tracks
            .where((t) =>
                t.title.toLowerCase().contains(q) ||
                t.artist.toLowerCase().contains(q) ||
                t.album.toLowerCase().contains(q))
            .toList();
    if (!widget.preserveOrder || _sortMode != -1)
      list.sort((a, b) {
        int cmp;
        if (_sortMode == 1) {
          cmp = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        } else if (_sortMode == 2) {
          cmp = a.year.compareTo(b.year);
        } else if (_sortMode == 3) {
          cmp = a.duration.compareTo(b.duration);
        } else {
          cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        }
        return _asc ? cmp : -cmp;
      });
    if (widget.preserveOrder && _sortMode == -1 && !_asc)
      list.setAll(0, list.reversed.toList());
    const labels = ['短标题', '艺术家', '年份', '时长'];

    return Column(
      children: [
        SymfoniumSubHeader(
            palette: p,
            title: widget.title,
            icon: Icons.music_note_rounded,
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
          sortLabel: _sortMode == -1
              ? (widget.preserveOrder ? widget.title : labels[0])
              : labels[_sortMode],
          ascending: _asc,
          onToggleSort: () => setState(() => _asc = !_asc),
          onSwitchSortField: () =>
              setState(() => _sortMode = (_sortMode + 1) % labels.length),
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
                    trailing: Text(fmtDuration(t.duration),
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
                  padding:
                      EdgeInsets.fromLTRB(16, 4, 16, 4 + bottomInset),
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
