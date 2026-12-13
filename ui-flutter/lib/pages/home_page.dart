import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/symfonium_widgets.dart';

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

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return CustomScrollView(
      slivers: [
        if (config.showHero)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 12),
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
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '媒体库筛选',
                        onPressed: onOpenLibrary,
                        icon: Icon(Icons.filter_alt_outlined, color: p.accent, size: 21),
                      ),
                      const SizedBox(width: 112),
                      IconButton(
                        tooltip: '播放队列与音频链路',
                        onPressed: onOpenAudioSettings,
                        icon: Icon(Icons.playlist_play_rounded, color: p.accent, size: 23),
                      ),
                      const SizedBox(width: 112),
                      IconButton(
                        tooltip: '自定义主页区块',
                        onPressed: onOpenInterfaceSettings,
                        icon: Icon(Icons.cast_connected_rounded, color: p.accent, size: 20),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        if (config.showMixes)
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: _tonalMixButton(p, Icons.wine_bar_outlined, '曲目混播', onShuffleTracks)),
                      const SizedBox(width: 10),
                      Expanded(child: _tonalMixButton(p, Icons.album_outlined, '专辑混播', onShuffleAlbum)),
                      const SizedBox(width: 10),
                      Expanded(child: _tonalMixButton(p, Icons.calendar_today_outlined, '年代混播', onYearMix)),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // 1. 最近添加的专辑（8 列高密度无外框封面墙）
        if (config.showRecentAlbums && recentAlbums.isNotEmpty) ...[
          _sectionHeader(p, '最近添加的专辑', onMore: onOpenAllAlbums),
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
                  return AlbumCoverTile(
                    album: album,
                    client: client,
                    palette: p,
                    onOpen: () => onOpenAlbum(album),
                    onPlay: () => onPlayAlbum(album),
                  );
                },
                childCount: recentAlbums.length,
              ),
            ),
          ),
        ],

        // 2. 重新发现专辑（横向滚动超大沉浸式封面大卡）
        if (config.showRediscoverAlbums && rediscoverAlbums.isNotEmpty) ...[
          _sectionHeader(p, '重新发现专辑', onMore: onOpenAllAlbums),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 270,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: rediscoverAlbums.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final album = rediscoverAlbums[index];
                  return _RediscoverBigCard(
                    album: album,
                    client: client,
                    palette: p,
                    onOpen: () => onOpenAlbum(album),
                    onPlay: () => onPlayAlbum(album),
                  );
                },
              ),
            ),
          ),
        ],

        // 3. 最后播放的专辑（宽幅沉浸横幅卡片）
        if (config.showLastPlayed && lastPlayedAlbums.isNotEmpty) ...[
          _sectionHeader(p, '最后播放的专辑', onMore: onOpenAllAlbums),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 112,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: lastPlayedAlbums.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final album = lastPlayedAlbums[index];
                  return _LastPlayedBannerCard(
                    album: album,
                    client: client,
                    palette: p,
                    onOpen: () => onOpenAlbum(album),
                  );
                },
              ),
            ),
          ),
        ],

        // 4. 随机艺术家（横向滚动大圆形头像）
        if (config.showRandomArtists && randomArtists.isNotEmpty) ...[
          _sectionHeader(p, '随机艺术家', onMore: onOpenAllArtists),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 164,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: randomArtists.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final artist = randomArtists[index];
                  return GestureDetector(
                    onTap: () => onOpenArtist(artist),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: SizedBox(
                        width: 126,
                        child: Column(
                          children: [
                            CoverImage(
                              client: client,
                              trackId: artist.coverTrackId,
                              size: 124,
                              circle: true,
                              palette: p,
                              fallbackIcon: Icons.person_outline_rounded,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              artist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.onBg, fontSize: 12.5, fontWeight: FontWeight.w500),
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
        ],

        // 5. 随机专辑（扁平宽条卡片：左封面 + 右暗化延展封面底）
        if (config.showRandomAlbums && randomAlbums.isNotEmpty) ...[
          _sectionHeader(p, '随机专辑', onMore: onOpenAllAlbums),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 62,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: randomAlbums.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final album = randomAlbums[index];
                  return _WideStripAlbumCard(
                    album: album,
                    client: client,
                    palette: p,
                    onOpen: () => onOpenAlbum(album),
                  );
                },
              ),
            ),
          ),
        ],

        // 6. 继续播放专辑（小方封面 + 左下角半透明播放圆标）
        if (config.showContinuePlaying && lastPlayedAlbums.isNotEmpty) ...[
          _sectionHeader(p, '继续播放专辑', onMore: onOpenAllAlbums),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 92,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: lastPlayedAlbums.take(6).length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final album = lastPlayedAlbums[index];
                  return GestureDetector(
                    onTap: () => onPlayAlbum(album),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: SizedBox(
                        width: 88,
                        height: 88,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CoverImage(client: client, trackId: album.coverTrackId, radius: 8, palette: p),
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
                                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 16),
                              ),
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
        ],

        // 7. 最常播放的歌曲（高密度列表行）
        if (config.showMostPlayedTracks && mostPlayedTracks.isNotEmpty) ...[
          _sectionHeader(p, '最常播放的歌曲', onMore: onOpenAllTracks),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final t = mostPlayedTracks[index];
                  final active = t.id == currentTrackId;
                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    leading: CoverImage(client: client, trackId: t.id, size: 42, radius: 6, palette: p),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: active ? p.accent : p.onBg, fontSize: 13.5, fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      t.year > 0 ? '${t.artist} · ${t.year}' : t.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                    trailing: Text(fmtDuration(t.duration), style: TextStyle(color: p.muted, fontSize: 12)),
                    onTap: () => onPlayTrack(t),
                  );
                },
                childCount: mostPlayedTracks.length,
              ),
            ),
          ),
        ],

        const SliverToBoxAdapter(child: SizedBox(height: 18)),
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
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: p.tonalText, size: 19),
              const SizedBox(height: 5),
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
        padding: const EdgeInsets.fromLTRB(20, 20, 14, 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: TextStyle(color: p.onBg, fontSize: 15, fontWeight: FontWeight.w600)),
            if (onMore != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onMore,
                icon: Icon(Icons.chevron_right_rounded, color: p.accent, size: 22),
              ),
          ],
        ),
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
                CoverImage(client: client, trackId: album.coverTrackId, radius: 10, decodeSize: 480, palette: palette),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.45, 1.0],
                        colors: [Colors.transparent, Colors.black.withValues(alpha: 0.84)],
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
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 11.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        album.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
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
                CoverImage(client: client, trackId: album.coverTrackId, radius: 10, decodeSize: 480, palette: palette),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black.withValues(alpha: 0.25), Colors.black.withValues(alpha: 0.80)],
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
                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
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
                CoverImage(client: client, trackId: album.coverTrackId, radius: 8, palette: palette),
                Container(color: Colors.black.withValues(alpha: 0.68)),
                Row(
                  children: [
                    CoverImage(client: client, trackId: album.coverTrackId, size: 58, radius: 6, palette: palette),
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
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              album.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11),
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
