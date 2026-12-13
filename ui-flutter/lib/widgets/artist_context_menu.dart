import 'artwork_generator.dart';
import 'symfonium_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import 'track_context_menu.dart';
import 'cascading_context_menu.dart';

List<TrackItem> uniqueArtistTracks(Iterable<ArtistGroup> artists) => {
      for (final a in artists)
        for (final t in a.tracks) t.id: t
    }.values.toList();

Future<void> runArtistAction(BuildContext context, CelestePipeClient client,
    List<TrackItem> tracks, String action,
    {bool liked = false}) async {
  final ids = tracks.map((t) => t.id).toList();
  if (ids.isEmpty) return;
  try {
    if (action.startsWith('playlist:')) {
      await addTracksToPlaylist(context, client, ids,
          playlistName: action.substring(9));
      return;
    }
    Map<String, dynamic> reply;
    if (action == 'play' || action == 'shuffle' || action == 'mix') {
      final pool = action == 'mix'
          ? (TrackMenuScope.of(context)?.tracks ?? tracks)
              .where((t) => tracks.any((seed) =>
                  seed.artist == t.artist ||
                  (seed.genre.isNotEmpty && seed.genre == t.genre)))
              .toList()
          : tracks;
      final copy = pool
          .where((t) => action != 'mix' || TrackViewState.instance.canMix(t))
          .toList();
      if (action != 'play') copy.shuffle();
      reply = await client
          .sendCommand('playAll', {'trackIds': copy.map((t) => t.id).toList()});
    } else {
      reply = await client.sendCommand('trackAction', {
        'operation': action.startsWith('rating:')
            ? 'rating'
            : action == 'queue'
                ? 'addQueue'
                : action,
        'trackIds': ids,
        if (action == 'favorite') 'value': !liked,
        if (action.startsWith('rating:'))
          'value': int.parse(action.substring(7)),
      });
    }
    if (reply['ok'] != true) throw StateError('${reply['error']}');
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('操作失败：$e')));
  }
}

Future<void> showArtistContextMenu(
  BuildContext context, {
  required Offset position,
  required ArtistGroup artist,
  required CelestePipeClient client,
  required SymfoniumPalette palette,
  VoidCallback? onSelect,
}) async {
  try {
    final ids = artist.tracks.map((t) => t.id).toList();
    final result = await client
        .sendCommand('trackAction', {'operation': 'get', 'trackIds': ids});
    if (result['ok'] != true) throw StateError('${result['error']}');
    final names = await loadPlaylistNames(client);
    if (!context.mounted) return;
    final liked = (result['data'] as Map?)?['favorite'] == true;
    ContextMenuAction<String> item(String value, IconData icon, String label) =>
        ContextMenuAction(value: value, icon: icon, label: label);
    final action = await showCascadingContextMenu<String>(context,
        position: position,
        palette: palette,
        items: [
          item('play', Icons.play_arrow, '播放'),
          item('shuffle', Icons.shuffle, '随机播放'),
          item('next', Icons.playlist_play, '下一首播放'),
          item('queue', Icons.queue_music,
              '加入队列 · ≈ ${fmtDuration(artist.totalDuration)}'),
          item('mix', Icons.auto_awesome, '即兴混播'),
          const ContextMenuDivider(),
          item('favorite', liked ? Icons.favorite : Icons.favorite_border,
              liked ? '取消喜欢' : '喜欢'),
          ContextMenuSubmenu(
              label: '更改用户评分',
              icon: Icons.star_outline,
              items: userRatingMenuEntries()),
          ContextMenuSubmenu(
              label: '加入歌单',
              icon: Icons.playlist_add,
              items: playlistMenuEntries(names)),
          const ContextMenuDivider(),
          item('editArtwork', Icons.add_photo_alternate_outlined, '更改本地头像/缩略图'),
          item('copy', Icons.copy, '复制艺术家信息'),
          item('refresh', Icons.refresh, '刷新/移除已缓存图像'),
          if (onSelect != null)
            item('select', Icons.check_circle_outline, '进入多选'),
        ]);
    if (action == null || !context.mounted) return;
    if (action == 'editArtwork') {
      await showArtworkEditorDialog(context,
          artworkId: 'artist:${artist.name}',
          title: artist.name,
          images: artist.tracks
              .map((t) => t.id)
              .toSet()
              .take(4)
              .map((id) =>
                  CoverImage(client: client, trackId: id, palette: palette))
              .toList());
      return;
    }
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(
          text:
              '${artist.name}\n${artist.albums.length} 张专辑 · ${artist.tracks.length} 首曲目'));
    } else if (action == 'refresh') {
      client.clearCoverCache(ids);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } else if (action == 'select') {
      onSelect?.call();
    } else {
      await runArtistAction(context, client, artist.tracks, action,
          liked: liked);
    }
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('操作失败：$e')));
  }
}

class ArtistFavoriteButton extends StatefulWidget {
  final ArtistGroup artist;
  final CelestePipeClient client;
  const ArtistFavoriteButton(
      {super.key, required this.artist, required this.client});
  @override
  State<ArtistFavoriteButton> createState() => _ArtistFavoriteButtonState();
}

class _ArtistFavoriteButtonState extends State<ArtistFavoriteButton> {
  bool _liked = false, _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ArtistFavoriteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artist != widget.artist) _load();
  }

  Future<void> _load() async {
    final artist = widget.artist;
    final r = await widget.client.sendCommand('trackAction', {
      'operation': 'get',
      'trackIds': artist.tracks.map((t) => t.id).toList()
    });
    if (mounted && identical(artist, widget.artist))
      setState(() => _liked = (r['data'] as Map?)?['favorite'] == true);
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      await _load();
      final r = await widget.client.sendCommand('trackAction', {
        'operation': 'favorite',
        'value': !_liked,
        'trackIds': widget.artist.tracks.map((t) => t.id).toList()
      });
      if (mounted) {
        if (r['ok'] == true) {
          setState(() => _liked = !_liked);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text((r['error'] ?? '操作失败').toString())));
        }
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: _liked ? '取消喜欢艺术家' : '喜欢艺术家',
      onPressed: _busy ? null : _toggle,
      icon: Icon(
          _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded));
}
