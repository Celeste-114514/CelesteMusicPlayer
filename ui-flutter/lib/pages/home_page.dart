import '../models/ui_profile.dart';
import '../widgets/artwork_generator.dart';
import '../widgets/artist_context_menu.dart';
import '../widgets/track_context_menu.dart';
import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import '../theme/motion_system.dart';
import '../widgets/symfonium_widgets.dart';
import '../widgets/album_context_menu.dart';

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

class HomeSectionConfig {
  bool showHero;
  bool showMixes;
  bool showRecentAlbums;
  bool showRediscoverAlbums;
  bool showLastPlayed;
  bool showRandomArtists;
  bool showRandomAlbums;
  bool showContinuePlaying;
  bool showMostPlayedTracks;

  HomeSectionConfig({
    this.showHero = true,
    this.showMixes = true,
    this.showRecentAlbums = true,
    this.showRediscoverAlbums = true,
    this.showLastPlayed = true,
    this.showRandomArtists = true,
    this.showRandomAlbums = true,
    this.showContinuePlaying = true,
    this.showMostPlayedTracks = true,
  });
}

/// 严格还原 Symfonium 平板端默认主页（7 大可自定义区块）。
class SymfoniumHomePage extends StatelessWidget {
  final UiProfile? profile;
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final HomeSectionConfig config;
  final List<AlbumGroup> recentAlbums;
  final List<AlbumGroup> rediscoverAlbums;
  final List<AlbumGroup> lastPlayedAlbums;
  final List<ArtistGroup> randomArtists;
  final List<AlbumGroup> randomAlbums;
  final List<TrackItem> mostPlayedTracks;
  final String currentTrackId;
  final LivePlaybackState playback;
  final TrackItem? heroTrack;
  final int artistCount, albumCount, trackCount, folderCount;
  final VoidCallback onOpenFolders, onOpenNowPlaying, onResume;
  final void Function(String, List<AlbumGroup>) onAlbumSubset;
  final void Function(String, List<ArtistGroup>) onArtistSubset;
  final void Function(String, List<TrackItem>) onTrackSubset;

  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenAudioSettings;
  final VoidCallback onOpenInterfaceSettings;
  final VoidCallback onShuffleTracks;
  final VoidCallback onShuffleAlbum;
  final VoidCallback onYearMix;
  final VoidCallback onOpenAllAlbums;
  final VoidCallback onOpenAllArtists;
  final VoidCallback onOpenAllTracks;
  final ValueChanged<AlbumGroup> onOpenAlbum;
  final ValueChanged<AlbumGroup> onPlayAlbum;
  final ValueChanged<ArtistGroup> onOpenArtist;
  final ValueChanged<TrackItem> onPlayTrack;

  const SymfoniumHomePage({
    super.key,
    this.profile,
    required this.palette,
    required this.client,
    required this.config,
    required this.recentAlbums,
    required this.rediscoverAlbums,
    required this.lastPlayedAlbums,
    required this.randomArtists,
    required this.randomAlbums,
    required this.mostPlayedTracks,
    required this.currentTrackId,
    required this.playback,
    required this.heroTrack,
    required this.artistCount,
    required this.albumCount,
    required this.trackCount,
    required this.folderCount,
    required this.onOpenFolders,
    required this.onOpenNowPlaying,
    required this.onResume,
    required this.onAlbumSubset,
    required this.onArtistSubset,
    required this.onTrackSubset,
    required this.onOpenLibrary,
    required this.onOpenAudioSettings,
    required this.onOpenInterfaceSettings,
    required this.onShuffleTracks,
    required this.onShuffleAlbum,
    required this.onYearMix,
    required this.onOpenAllAlbums,
    required this.onOpenAllArtists,
    required this.onOpenAllTracks,
    required this.onOpenAlbum,
    required this.onPlayAlbum,
    required this.onOpenArtist,
    required this.onPlayTrack,
  });

  Widget _profileHome(BuildContext context, UiProfile profile) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final albumMap = <String, List<AlbumGroup>>{
      'recent': recentAlbums,
      'rediscover': rediscoverAlbums,
      'lastPlayed': lastPlayedAlbums,
      'random': randomAlbums,
      'continue': lastPlayedAlbums,
    };

    List<Widget> buildAlbumSection(HomeSection section, List<AlbumGroup> list) {
      if (list.isEmpty) {
        return [
          _sectionHeader(p, section.title,
              onMore: () => onAlbumSubset(section.title, list)),
          SliverToBoxAdapter(
            key: ValueKey('home-section-${section.id}-${section.style}'),
            child: const SizedBox.shrink(),
          ),
        ];
      }

      final key = ValueKey('home-section-${section.id}-${section.style}');
      Widget sliver;
      if (section.id == 'continue' && section.style == 'strip') {
        sliver = SliverToBoxAdapter(
          key: key,
          child: SizedBox(
            height: 92,
            child: _HorizontalShelfScroller(
              palette: p,
              builder: (controller) => ListView.separated(
                controller: controller,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: list.take(8).length,
                separatorBuilder: (_, __) => SizedBox(
                    width: section.density == 'compact'
                        ? 4
                        : section.density == 'comfortable'
                            ? 26
                            : 10),
                itemBuilder: (context, index) {
                  final album = list[index];
                  return _albumMenu(
                    context,
                    album,
                    GestureDetector(
                      onTap: () => onPlayAlbum(album),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: SizedBox(
                          width: 88,
                          height: 88,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CoverImage(
                                client: client,
                                trackId: album.coverTrackId,
                                artworkId: 'album:${album.name}',
                                radius: 8,
                                palette: p,
                              ),
                              Positioned(
                                left: 6,
                                bottom: 6,
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.62),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.play_arrow_rounded,
                                      color: Colors.white, size: 16),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      } else {
        switch (section.style) {
          case 'bigCard':
            sliver = SliverToBoxAdapter(
              key: key,
              child: SizedBox(
                height: 270,
                child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    scrollDirection: Axis.horizontal,
                    itemCount: list.take(12).length,
                    separatorBuilder: (_, __) => SizedBox(
                        width: section.density == 'compact'
                            ? 4
                            : section.density == 'comfortable'
                                ? 26
                                : 12),
                    itemBuilder: (context, index) {
                      final album = list[index];
                      return _albumMenu(
                        context,
                        album,
                        _RediscoverBigCard(
                          album: album,
                          client: client,
                          palette: p,
                          onOpen: () => onOpenAlbum(album),
                          onPlay: () => onPlayAlbum(album),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          case 'banner':
            sliver = SliverToBoxAdapter(
              key: key,
              child: SizedBox(
                height: 112,
                child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    scrollDirection: Axis.horizontal,
                    itemCount: list.take(10).length,
                    separatorBuilder: (_, __) => SizedBox(
                        width: section.density == 'compact'
                            ? 4
                            : section.density == 'comfortable'
                                ? 26
                                : 12),
                    itemBuilder: (context, index) {
                      final album = list[index];
                      return _albumMenu(
                        context,
                        album,
                        _LastPlayedBannerCard(
                          album: album,
                          client: client,
                          palette: p,
                          onOpen: () => onOpenAlbum(album),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          case 'strip':
            sliver = SliverToBoxAdapter(
              key: key,
              child: SizedBox(
                height: 62,
                child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    scrollDirection: Axis.horizontal,
                    itemCount: list.take(12).length,
                    separatorBuilder: (_, __) => SizedBox(
                        width: section.density == 'compact'
                            ? 4
                            : section.density == 'comfortable'
                                ? 26
                                : 10),
                    itemBuilder: (context, index) {
                      final album = list[index];
                      return _albumMenu(
                        context,
                        album,
                        _WideStripAlbumCard(
                          album: album,
                          client: client,
                          palette: p,
                          onOpen: () => onOpenAlbum(album),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          case 'list':
            sliver = SliverPadding(
              key: key,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final album = list[index];
                    return _albumMenu(
                      context,
                      album,
                      ListTile(
                        dense: section.density != 'comfortable',
                        visualDensity: section.density == 'compact'
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 2),
                        leading: CoverImage(
                          client: client,
                          trackId: album.coverTrackId,
                          artworkId: 'album:${album.name}',
                          size: 44,
                          radius: 6,
                          palette: p,
                        ),
                        title: Text(album.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: p.onBg,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500)),
                        subtitle: Text(
                            album.year > 0
                                ? '${album.artist} · ${album.year}'
                                : album.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.muted, fontSize: 12)),
                        trailing: Text('${album.tracks.length} 首',
                            style: TextStyle(color: p.muted, fontSize: 12)),
                        onTap: () => onOpenAlbum(album),
                      ),
                    );
                  },
                  childCount: list.take(8).length,
                ),
              ),
            );
          default:
            sliver = SliverPadding(
              key: key,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: section.density == 'compact'
                      ? 144
                      : section.density == 'comfortable'
                          ? 200
                          : switch (profile.libraryColumns) {
                              <= 3 => 190,
                              4 => 168,
                              5 => 156,
                              _ => 144,
                            },
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.76,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final album = list[index];
                    return _albumMenu(
                      context,
                      album,
                      AlbumCoverTile(
                        album: album,
                        client: client,
                        palette: p,
                        centerText: profile.centerGridText,
                        onOpen: () => onOpenAlbum(album),
                        onPlay: () => onPlayAlbum(album),
                      ),
                    );
                  },
                  childCount: list.take(16).length,
                ),
              ),
            );
        }
      }

      return [
        _sectionHeader(p, section.title,
            onMore: () => onAlbumSubset(section.title, list)),
        sliver,
      ];
    }

    List<Widget> buildArtistSection(HomeSection section) {
      final key = ValueKey('home-section-${section.id}-${section.style}');
      return [
        _sectionHeader(p, section.title,
            onMore: () => onArtistSubset(section.title, randomArtists)),
        if (randomArtists.isEmpty)
          SliverToBoxAdapter(key: key, child: const SizedBox.shrink())
        else
          SliverToBoxAdapter(
            key: key,
            child: SizedBox(
              height: 164,
              child: _HorizontalShelfScroller(
                palette: p,
                builder: (controller) => ListView.separated(
                  controller: controller,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  scrollDirection: Axis.horizontal,
                  itemCount: randomArtists.take(12).length,
                  separatorBuilder: (_, __) => SizedBox(
                      width: section.density == 'compact'
                          ? 4
                          : section.density == 'comfortable'
                              ? 26
                              : 14),
                  itemBuilder: (context, index) {
                    final artist = randomArtists[index];
                    return GestureDetector(
                      onSecondaryTapDown: (d) => showArtistContextMenu(
                        context,
                        position: d.globalPosition,
                        artist: artist,
                        client: client,
                        palette: p,
                      ),
                      onTap: () => onOpenArtist(artist),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: SizedBox(
                          width: 126,
                          child: Column(
                            children: [
                              SizedBox(
                                width: 124,
                                height: 124,
                                child: ProfileArtwork(
                                    artworkId: 'artist:${artist.name}',
                                    title: artist.name,
                                    trackIds: artistArtworkTrackIds(artist),
                                    client: client,
                                    palette: p,
                                    circle: true),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                artist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: p.onBg,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ];
    }

    List<Widget> buildTrackSection(HomeSection section) {
      final key = ValueKey('home-section-${section.id}-${section.style}');
      return [
        _sectionHeader(p, section.title,
            onMore: () => onTrackSubset(section.title, mostPlayedTracks)),
        if (mostPlayedTracks.isEmpty)
          SliverToBoxAdapter(key: key, child: const SizedBox.shrink())
        else
          SliverPadding(
            key: key,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final t = mostPlayedTracks[index];
                  final active = t.id == currentTrackId;
                  return TrackMenuRegion(
                    track: t,
                    client: client,
                    palette: p,
                    child: ListTile(
                      dense: section.density != 'comfortable',
                      visualDensity: section.density == 'compact'
                          ? VisualDensity.compact
                          : VisualDensity.standard,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 2),
                      leading: CoverImage(
                        client: client,
                        trackId: t.id,
                        size: 42,
                        radius: 6,
                        palette: p,
                      ),
                      title: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: active ? p.accent : p.onBg,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        t.year > 0 ? '${t.artist} · ${t.year}' : t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                      trailing: Text(fmtDuration(t.duration),
                          style: TextStyle(color: p.muted, fontSize: 12)),
                      onTap: () => onPlayTrack(t),
                    ),
                  );
                },
                childCount: mostPlayedTracks.take(8).length,
              ),
            ),
          ),
      ];
    }

    return CustomScrollView(slivers: [
      if (profile.showHero) SliverToBoxAdapter(child: _hero(p)),
      if (profile.showStats)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(children: [
              _stat(p, Icons.people_outline_rounded, '艺术家', artistCount,
                  onOpenAllArtists),
              _stat(p, Icons.album_outlined, '专辑', albumCount, onOpenAllAlbums),
              _stat(p, Icons.music_note_outlined, '曲目', trackCount,
                  onOpenAllTracks),
              _stat(
                  p, Icons.folder_outlined, '文件夹', folderCount, onOpenFolders),
            ]),
          ),
        ),
      for (final section in profile.homeSections.where((s) => s.visible)) ...[
        if (section.id == 'artists')
          ...buildArtistSection(section)
        else if (section.id == 'tracks')
          ...buildTrackSection(section)
        else
          ...buildAlbumSection(section, albumMap[section.id] ?? const []),
      ],
      SliverToBoxAdapter(
        key: const ValueKey('home-profile-bottom-spacer'),
        child: SizedBox(height: 16 + bottomInset),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    if (profile != null) return _profileHome(context, profile!);
    return CustomScrollView(
      slivers: [
        if (config.showHero) SliverToBoxAdapter(child: _hero(p)),
        if (config.showMixes)
          SliverToBoxAdapter(
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  child: Row(children: [
                    _stat(p, Icons.people_outline_rounded, '艺术家', artistCount,
                        onOpenAllArtists),
                    _stat(p, Icons.album_outlined, '专辑', albumCount,
                        onOpenAllAlbums),
                    _stat(p, Icons.music_note_outlined, '曲目', trackCount,
                        onOpenAllTracks),
                    _stat(p, Icons.folder_outlined, '文件夹', folderCount,
                        onOpenFolders),
                  ]))),

        // 1. 最近添加的专辑（8 列高密度无外框封面墙）
        if (config.showRecentAlbums && recentAlbums.isNotEmpty) ...[
          _sectionHeader(p, '最近添加的专辑',
              onMore: () => onAlbumSubset('最近添加的专辑', recentAlbums)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 156,
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.76,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final album = recentAlbums[index];
                  return _albumMenu(
                      context,
                      album,
                      AlbumCoverTile(
                        album: album,
                        client: client,
                        palette: p,
                        onOpen: () => onOpenAlbum(album),
                        onPlay: () => onPlayAlbum(album),
                      ));
                },
                childCount: recentAlbums.take(16).length,
              ),
            ),
          ),
        ],

        // 2. 重新发现专辑（横向滚动超大沉浸式封面大卡）
        if (config.showRediscoverAlbums && rediscoverAlbums.isNotEmpty) ...[
          _sectionHeader(p, '重新发现专辑',
              onMore: () => onAlbumSubset('重新发现专辑', rediscoverAlbums)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 270,
              child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: rediscoverAlbums.take(10).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final album = rediscoverAlbums[index];
                          return _albumMenu(
                              context,
                              album,
                              _RediscoverBigCard(
                                album: album,
                                client: client,
                                palette: p,
                                onOpen: () => onOpenAlbum(album),
                                onPlay: () => onPlayAlbum(album),
                              ));
                        },
                      )),
            ),
          ),
        ],

        // 3. 最后播放的专辑（宽幅沉浸横幅卡片）
        if (config.showLastPlayed && lastPlayedAlbums.isNotEmpty) ...[
          _sectionHeader(p, '最后播放的专辑',
              onMore: () => onAlbumSubset('最后播放的专辑', lastPlayedAlbums)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 112,
              child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: lastPlayedAlbums.take(6).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final album = lastPlayedAlbums[index];
                          return _albumMenu(
                              context,
                              album,
                              _LastPlayedBannerCard(
                                album: album,
                                client: client,
                                palette: p,
                                onOpen: () => onOpenAlbum(album),
                              ));
                        },
                      )),
            ),
          ),
        ],

        // 4. 随机艺术家（横向滚动大圆形头像）
        if (config.showRandomArtists && randomArtists.isNotEmpty) ...[
          _sectionHeader(p, '随机艺术家',
              onMore: () => onArtistSubset('随机艺术家', randomArtists)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 164,
              child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: randomArtists.take(12).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final artist = randomArtists[index];
                          return GestureDetector(
                            onSecondaryTapDown: (d) => showArtistContextMenu(
                                context,
                                position: d.globalPosition,
                                artist: artist,
                                client: client,
                                palette: p),
                            onTap: () => onOpenArtist(artist),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: SizedBox(
                                width: 126,
                                child: Column(
                                  children: [
                                    ProfileArtwork(
                                        artworkId: 'artist:${artist.name}',
                                        title: artist.name,
                                        trackIds: artistArtworkTrackIds(artist),
                                        client: client,
                                        palette: p,
                                        circle: true),
                                    const SizedBox(height: 8),
                                    Text(
                                      artist.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: p.onBg,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      )),
            ),
          ),
        ],

        // 5. 随机专辑（扁平宽条卡片：左封面 + 右暗化延展封面底）
        if (config.showRandomAlbums && randomAlbums.isNotEmpty) ...[
          _sectionHeader(p, '随机专辑',
              onMore: () => onAlbumSubset('随机专辑', randomAlbums)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 62,
              child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: randomAlbums.take(12).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final album = randomAlbums[index];
                          return _albumMenu(
                              context,
                              album,
                              _WideStripAlbumCard(
                                album: album,
                                client: client,
                                palette: p,
                                onOpen: () => onOpenAlbum(album),
                              ));
                        },
                      )),
            ),
          ),
        ],

        // 6. 继续播放专辑（小方封面 + 左下角半透明播放圆标）
        if (config.showContinuePlaying && lastPlayedAlbums.isNotEmpty) ...[
          _sectionHeader(p, '继续播放专辑',
              onMore: () => onAlbumSubset('继续播放专辑', lastPlayedAlbums)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 92,
              child: _HorizontalShelfScroller(
                  palette: p,
                  builder: (controller) => ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        scrollDirection: Axis.horizontal,
                        itemCount: lastPlayedAlbums.take(6).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final album = lastPlayedAlbums[index];
                          return _albumMenu(
                              context,
                              album,
                              GestureDetector(
                                onTap: () => onPlayAlbum(album),
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: SizedBox(
                                    width: 88,
                                    height: 88,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        CoverImage(
                                            client: client,
                                            trackId: album.coverTrackId,
                                            artworkId: 'album:${album.name}',
                                            radius: 8,
                                            palette: p),
                                        Positioned(
                                          left: 6,
                                          bottom: 6,
                                          child: Container(
                                            width: 26,
                                            height: 26,
                                            decoration: BoxDecoration(
                                              color: Colors.black
                                                  .withValues(alpha: 0.62),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                                Icons.play_arrow_rounded,
                                                color: Colors.white,
                                                size: 16),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ));
                        },
                      )),
            ),
          ),
        ],

        // 7. 最常播放的歌曲（高密度列表行）
        if (config.showMostPlayedTracks && mostPlayedTracks.isNotEmpty) ...[
          _sectionHeader(p, '最常播放曲目',
              onMore: () => onTrackSubset('最常播放曲目', mostPlayedTracks)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final t = mostPlayedTracks[index];
                  final active = t.id == currentTrackId;
                  return TrackMenuRegion(
                      track: t,
                      client: client,
                      palette: p,
                      child: ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 2),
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
                              color: active ? p.accent : p.onBg,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          t.year > 0 ? '${t.artist} · ${t.year}' : t.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                        trailing: Text(fmtDuration(t.duration),
                            style: TextStyle(color: p.muted, fontSize: 12)),
                        onTap: () => onPlayTrack(t),
                      ));
                },
                childCount: mostPlayedTracks.take(8).length,
              ),
            ),
          ),
        ],

        SliverToBoxAdapter(
          key: const ValueKey('home-bottom-spacer'),
          child: SizedBox(height: 16 + bottomInset),
        ),
      ],
    );
  }

  Widget _albumMenu(BuildContext context, AlbumGroup album, Widget child) =>
      GestureDetector(
          onSecondaryTapDown: (d) => showAlbumContextMenu(context,
              position: d.globalPosition,
              album: album,
              client: client,
              palette: palette,
              onPlay: onPlayAlbum),
          child: child);

  Widget _hero(SymfoniumPalette p) {
    final t = heroTrack;
    final specs = <String>[
      if (t != null && t.codec.isNotEmpty) t.codec.toUpperCase(),
      if (t != null && t.bits > 0) '${t.bits} bit',
      if (t != null && t.sampleRate > 0) '${t.sampleRate / 1000} kHz',
      if (t != null && t.bitrate > 0)
        t.bitrate >= 1000
            ? '${(t.bitrate / 1000).toStringAsFixed(1)} Mbps'
            : '${t.bitrate} kbps',
    ];
    return Padding(
        padding: const EdgeInsets.all(20),
        child: Row(children: [
          TactilePress(
              onTap: playback.trackId.isNotEmpty ? onOpenNowPlaying : onResume,
              child: Container(
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: .15),
                            blurRadius: 14,
                            offset: const Offset(0, 4))
                      ]),
                  child: CoverImage(
                      client: client,
                      trackId: t?.id ?? '',
                      size: 156,
                      radius: 14,
                      palette: p))),
          const SizedBox(width: 24),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(t?.title ?? '开始聆听',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 27,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                    [t?.artist ?? '', t?.album ?? '']
                        .where((s) => s.isNotEmpty)
                        .join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.muted)),
                const SizedBox(height: 16),
                Wrap(spacing: 10, runSpacing: 8, children: [
                  FilledButton.icon(
                      onPressed: onResume,
                      icon: Icon(playback.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded),
                      label: Text(playback.isPlaying ? '暂停播放' : '继续播放')),
                  FilledButton.tonalIcon(
                      onPressed: onShuffleTracks,
                      icon: const Icon(Icons.shuffle_rounded),
                      label: const Text('生成随机队列')),
                ]),
                if (specs.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(specs.join(' · '),
                          style: TextStyle(color: p.muted, fontSize: 12))),
              ])),
        ]));
  }

  Widget _stat(SymfoniumPalette p, IconData icon, String title, int count,
          VoidCallback onTap) =>
      Expanded(
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TactilePress(
                  onTap: onTap,
                  child: Material(
                      color: p.surfaceHigh,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                          onTap: onTap,
                          borderRadius: BorderRadius.circular(14),
                          hoverColor: p.accent.withValues(alpha: .12),
                          child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Column(children: [
                                Icon(icon, color: p.accent),
                                const SizedBox(height: 8),
                                Text('$count',
                                    style: TextStyle(
                                        color: p.onBg,
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold)),
                                Text(title, style: TextStyle(color: p.muted)),
                              ])))))));

  SliverToBoxAdapter _sectionHeader(SymfoniumPalette p, String title,
      {VoidCallback? onMore}) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 14, 8),
        child: InkWell(
            onTap: onMore,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title,
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 15,
                        fontWeight: FontWeight.w600)),
                if (onMore != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: onMore,
                    icon: Icon(Icons.chevron_right_rounded,
                        color: p.accent, size: 22),
                  ),
              ],
            )),
      ),
    );
  }
}

class _RediscoverBigCard extends StatelessWidget {
  final AlbumGroup album;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  const _RediscoverBigCard({
    required this.album,
    required this.client,
    required this.palette,
    required this.onOpen,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onOpen,
        child: SizedBox(
          width: 266,
          height: 266,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                    client: client,
                    trackId: album.coverTrackId,
                    artworkId: 'album:${album.name}',
                    radius: 10,
                    decodeSize: 480,
                    palette: palette),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.45, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.84)
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        album.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.82),
                            fontSize: 11.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        album.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LastPlayedBannerCard extends StatelessWidget {
  final AlbumGroup album;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpen;

  const _LastPlayedBannerCard({
    required this.album,
    required this.client,
    required this.palette,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onOpen,
        child: SizedBox(
          width: 290,
          height: 110,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                    client: client,
                    trackId: album.coverTrackId,
                    artworkId: 'album:${album.name}',
                    radius: 10,
                    decodeSize: 480,
                    palette: palette),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.25),
                        Colors.black.withValues(alpha: 0.80)
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Text(
                      album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WideStripAlbumCard extends StatelessWidget {
  final AlbumGroup album;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpen;

  const _WideStripAlbumCard({
    required this.album,
    required this.client,
    required this.palette,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onOpen,
        child: SizedBox(
          width: 224,
          height: 58,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                    client: client,
                    trackId: album.coverTrackId,
                    artworkId: 'album:${album.name}',
                    radius: 8,
                    palette: palette),
                Container(color: Colors.black.withValues(alpha: 0.68)),
                Row(
                  children: [
                    CoverImage(
                        client: client,
                        trackId: album.coverTrackId,
                        artworkId: 'album:${album.name}',
                        size: 58,
                        radius: 6,
                        palette: palette),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              album.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              album.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HorizontalShelfScroller extends StatefulWidget {
  final SymfoniumPalette palette;
  final Widget Function(ScrollController) builder;
  const _HorizontalShelfScroller(
      {required this.palette, required this.builder});
  @override
  State<_HorizontalShelfScroller> createState() =>
      _HorizontalShelfScrollerState();
}

class _HorizontalShelfScrollerState extends State<_HorizontalShelfScroller> {
  final _controller = ScrollController();
  bool _left = false, _right = false;
  @override
  void initState() {
    super.initState();
    _controller.addListener(_update);
  }

  void _update() {
    if (!mounted || !_controller.hasClients) return;
    final p = _controller.position;
    final left = p.pixels > 2;
    final right = p.maxScrollExtent > 2 && p.pixels < p.maxScrollExtent - 2;
    if (left != _left || right != _right)
      setState(() {
        _left = left;
        _right = right;
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_controller.hasClients) return;
    final p = _controller.position;
    _controller.animateTo(
        (p.pixels + direction * p.viewportDimension * .72)
            .clamp(0.0, p.maxScrollExtent),
        duration: CelesteMotion.emphasized,
        curve: CelesteMotion.emphasizedDecel);
  }

  Widget _button(bool visible, int direction) => AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: CelesteMotion.fast,
      child: IgnorePointer(
          ignoring: !visible,
          child: IconButton.filled(
              tooltip: direction < 0 ? '向左翻页' : '向右翻页',
              style: IconButton.styleFrom(
                  backgroundColor:
                      widget.palette.surfaceHigh.withValues(alpha: .88),
                  foregroundColor: widget.palette.onBg,
                  hoverColor: widget.palette.accent.withValues(alpha: .3)),
              onPressed: () => _page(direction),
              icon: Icon(direction < 0
                  ? Icons.chevron_left_rounded
                  : Icons.chevron_right_rounded))));
  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _update());
            return false;
          },
          child: Stack(children: [
            Positioned.fill(child: widget.builder(_controller)),
            Positioned(
                left: 4,
                top: 0,
                bottom: 0,
                child: Center(child: _button(_left, -1))),
            Positioned(
                right: 4,
                top: 0,
                bottom: 0,
                child: Center(child: _button(_right, 1))),
          ]));
}
