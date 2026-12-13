import '../widgets/celeste_dialog.dart';
import '../window/native_file_picker.dart';
import '../widgets/artwork_generator.dart';
import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import '../theme/motion_system.dart';
import '../widgets/symfonium_widgets.dart';
import '../widgets/track_context_menu.dart';
import '../widgets/cascading_context_menu.dart';

class PlaylistView {
  final String name;
  final List<TrackItem> tracks;
  final bool smart;
  final int missingCount;
  const PlaylistView(this.name, this.tracks,
      {this.smart = false, this.missingCount = 0});
  String get summary =>
      '${tracks.length} 首曲目 · ${fmtDuration(tracks.fold(0.0, (s, t) => s + t.duration))}';
}

class PlaylistCollage extends StatelessWidget {
  final PlaylistView playlist;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  const PlaylistCollage(
      {super.key,
      required this.playlist,
      required this.client,
      required this.palette});
  @override
  Widget build(BuildContext context) {
    final seen = <String>{};
    final covers = playlist.tracks
        .where((t) => seen
            .add(t.album.isEmpty ? t.id : '${t.displayArtist}\u0000${t.album}'))
        .take(4)
        .toList();
    return ProfileArtwork(
        artworkId: 'playlist:${playlist.name}',
        title: playlist.name,
        trackIds: covers.map((t) => t.id).toList(),
        client: client,
        palette: palette);
  }
}

class PlaylistsHubPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<TrackItem> tracks;
  final VoidCallback onBack;
  const PlaylistsHubPage(
      {super.key,
      required this.palette,
      required this.client,
      required this.tracks,
      required this.onBack});
  @override
  State<PlaylistsHubPage> createState() => _PlaylistsHubPageState();
}

class _PlaylistsHubPageState extends State<PlaylistsHubPage> {
  List<PlaylistView> _lists = [];
  String? _selected;
  String _error = '';
  bool _loading = true;
  int _revision = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map> _command(String op,
      [Map<String, dynamic> args = const {}]) async {
    final r =
        await widget.client.sendCommand('browse', {'operation': op, ...args});
    if (r['ok'] != true) throw StateError('${r['error'] ?? '歌单操作失败'}');
    return r['data'] as Map? ?? {};
  }

  Future<void> _load() async {
    final revision = ++_revision;
    try {
      final data = await _command('get');
      final stats = {
        for (final j in (data['tracks'] as List? ?? []).whereType<Map>())
          '${j['id']}': j
      };
      final favorites = widget.tracks
          .where((t) => stats.containsKey(t.id)
              ? stats[t.id]!['favorite'] == true
              : t.isFavorite)
          .toList();
      final index = {for (final t in widget.tracks) t.id: t};
      final lists = [
        PlaylistView('我喜欢的音乐', favorites, smart: true),
        for (final j in (data['playlists'] as List? ?? []).whereType<Map>())
          if (j['name'] != '我喜欢的音乐')
            PlaylistView(
                '${j['name']}',
                [
                  for (final id in j['trackIds'] as List? ?? [])
                    if (index[id] != null) index[id]!
                ],
                missingCount: (j['missingCount'] as num?)?.toInt() ?? 0)
      ];
      if (mounted && revision == _revision)
        setState(() {
          _lists = lists;
          _loading = false;
          _error = '';
        });
    } catch (e) {
      if (mounted && revision == _revision)
        setState(() {
          _loading = false;
          _error = '$e';
        });
    }
  }

  Future<String?> _name(String title, {String value = ''}) {
    return showCelesteInputDialog(context,
        title: title, initialValue: value, label: '歌单名称', maxLength: 120);
  }

  Future<void> _safe(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _create() => _safe(() async {
        final name = await _name('新建歌单');
        if (name == null) return;
        await _command('createPlaylist', {'name': name});
        await _load();
      });
  Future<void> _importPlaylist() => _safe(() async {
        final path =
            await NativeFilePicker.open('导入播放列表', ['m3u', 'm3u8', 'json']);
        if (path == null || !mounted) return;
        final suggested = path
            .split(RegExp(r'[/\\]'))
            .last
            .replaceFirst(RegExp(r'\.[^.]+$'), '');
        final name = await _name('导入到歌单（可输入新名称）', value: suggested);
        if (name == null || !mounted) return;
        await _command('importM3u', {'path': path, 'name': name});
        await _load();
      });

  Future<void> _act(PlaylistView list, String action, {TrackItem? track}) =>
      _safe(() async {
        if (action == 'export') {
          final format =
              await _command('playlistExportFormat', {'name': list.name});
          if (!mounted) return;
          final name = list.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
          final path = await NativeFilePicker.save(
              '导出播放列表', format['extension'] as String, name);
          if (path != null && mounted)
            await _command('exportPlaylist', {'name': list.name, 'path': path});
          return;
        }
        if (action == 'artwork') {
          await showArtworkEditorDialog(context,
              artworkId: 'playlist:${list.name}',
              title: list.name,
              images: [
                for (final t in list.tracks.take(4))
                  CoverImage(
                      client: widget.client,
                      trackId: t.id,
                      palette: widget.palette)
              ]);
          return;
        }
        if (action == 'rename') {
          final name = await _name('重命名歌单', value: list.name);
          if (name == null || name == list.name) return;
          await _command(
              'renamePlaylist', {'name': list.name, 'newName': name});
          if (mounted && _selected == list.name)
            setState(() => _selected = name);
          await _load();
          return;
        }
        if (action == 'delete') {
          final confirmed = await showCelesteConfirmDialog(context,
              title: '删除歌单？',
              message: '删除“${list.name}”？音乐文件会保留。',
              destructive: true,
              confirmLabel: '删除');
          if (confirmed != true) return;
          await _command('deletePlaylist', {'name': list.name});
          if (mounted && _selected == list.name)
            setState(() => _selected = null);
          await _load();
          return;
        }
        if (action == 'remove') {
          await _command(
              'removeFromPlaylist', {'name': list.name, 'trackId': track!.id});
          await _load();
          return;
        }
        if (!list.smart && action != 'shuffle') {
          await _command(action == 'queue' ? 'queuePlaylist' : 'playPlaylist',
              {'name': list.name});
          return;
        }
        final tracks = List<TrackItem>.of(list.tracks);
        if (action == 'shuffle') tracks.shuffle();
        if (tracks.isEmpty) return;
        final r = await widget.client
            .sendCommand(action == 'queue' ? 'trackAction' : 'playAll', {
          if (action == 'queue') 'operation': 'addQueue',
          'trackIds': tracks.map((t) => t.id).toList()
        });
        if (r['ok'] != true) throw StateError('${r['error']}');
      });
  Future<void> _menu(PlaylistView list, Offset position) async {
    final action = await showCascadingContextMenu<String>(context,
        position: position,
        palette: widget.palette,
        items: [
          const ContextMenuAction(
              label: '播放', value: 'play', icon: Icons.play_arrow),
          const ContextMenuAction(
              label: '随机播放', value: 'shuffle', icon: Icons.shuffle),
          const ContextMenuAction(
              label: '加入队列', value: 'queue', icon: Icons.queue_music),
          if (!list.smart)
            const ContextMenuSubmenu(
                label: '管理歌单',
                icon: Icons.edit_outlined,
                items: [
                  ContextMenuAction(
                      label: '编辑封面',
                      value: 'artwork',
                      icon: Icons.image_outlined),
                  ContextMenuAction(
                      label: '导出播放列表', value: 'export', icon: Icons.save_alt),
                  ContextMenuAction(
                      label: '重命名歌单', value: 'rename', icon: Icons.edit),
                  ContextMenuAction(
                      label: '删除歌单',
                      value: 'delete',
                      icon: Icons.delete_outline,
                      destructive: true)
                ])
        ]);
    if (action != null && mounted) await _act(list, action);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final selected = _lists.where((l) => l.name == _selected).firstOrNull;
    if (selected != null)
      return PlaylistDetailPage(
          palette: p,
          client: widget.client,
          playlist: selected,
          onBack: () => setState(() => _selected = null),
          onAction: (a) => _act(selected, a),
          onRemove: (t) => _act(selected, 'remove', track: t));
    return Column(children: [
      SymfoniumSubHeader(
          palette: p,
          title: '播放列表',
          onBack: widget.onBack,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            OutlinedButton.icon(
                onPressed: _importPlaylist,
                icon: const Icon(Icons.file_open),
                label: const Text('导入歌单')),
            const SizedBox(width: 8),
            FilledButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.add),
                label: const Text('新建歌单')),
          ])),
      if (_error.isNotEmpty)
        TextButton(onPressed: _load, child: Text('$_error · 点击重试')),
      Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : GridView.builder(
                  padding: const EdgeInsets.all(22),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      childAspectRatio: 0.73,
                      crossAxisSpacing: 20,
                      mainAxisSpacing: 16),
                  itemCount: _lists.length,
                  itemBuilder: (context, i) {
                    final list = _lists[i];
                    return _PlaylistCard(
                        playlist: list,
                        client: widget.client,
                        palette: p,
                        onOpen: () => setState(() => _selected = list.name),
                        onPlay: () => _act(list, 'play'),
                        onMenu: (pos) => _menu(list, pos));
                  }))
    ]);
  }
}

class _PlaylistCard extends StatefulWidget {
  final PlaylistView playlist;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpen, onPlay;
  final ValueChanged<Offset> onMenu;
  const _PlaylistCard(
      {required this.playlist,
      required this.client,
      required this.palette,
      required this.onOpen,
      required this.onPlay,
      required this.onMenu});
  @override
  State<_PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<_PlaylistCard> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
      onSecondaryTapDown: (d) => widget.onMenu(d.globalPosition),
      child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: TactilePress(
              onTap: widget.onOpen,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                        aspectRatio: 1,
                        child: Stack(fit: StackFit.expand, children: [
                          PlaylistCollage(
                              playlist: widget.playlist,
                              client: widget.client,
                              palette: widget.palette),
                          Positioned(
                              bottom: 8,
                              right: 8,
                              child: IgnorePointer(
                                  ignoring: !_hover,
                                  child: AnimatedOpacity(
                                      opacity: _hover ? 1 : 0,
                                      duration: CelesteMotion.fast,
                                      child: IconButton.filled(
                                          tooltip: '播放歌单',
                                          onPressed: widget.onPlay,
                                          icon: const Icon(Icons.play_arrow)))))
                        ])),
                    const SizedBox(height: 8),
                    Text(widget.playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: widget.palette.onBg)),
                    Text(widget.playlist.summary,
                        style: TextStyle(
                            color: widget.palette.muted, fontSize: 12)),
                  ]))));
}

class PlaylistDetailPage extends StatelessWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final PlaylistView playlist;
  final VoidCallback onBack;
  final ValueChanged<String> onAction;
  final ValueChanged<TrackItem> onRemove;
  const PlaylistDetailPage(
      {super.key,
      required this.palette,
      required this.client,
      required this.playlist,
      required this.onBack,
      required this.onAction,
      required this.onRemove});
  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Column(children: [
      SymfoniumSubHeader(palette: p, title: '播放列表', onBack: onBack),
      Expanded(
          child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
            child: Padding(
                padding: const EdgeInsets.all(22),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                          width: 150,
                          height: 150,
                          child: PlaylistCollage(
                              playlist: playlist, client: client, palette: p)),
                      const SizedBox(width: 24),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(playlist.name,
                                style: TextStyle(
                                    color: p.onBg,
                                    fontSize: 25,
                                    fontWeight: FontWeight.bold)),
                            Text(playlist.summary,
                                style: TextStyle(color: p.muted)),
                            if (playlist.missingCount > 0)
                              Text('${playlist.missingCount} 首曲目暂不可用',
                                  style: TextStyle(color: p.muted)),
                            Wrap(spacing: 6, children: [
                              for (final action in [
                                'play',
                                'shuffle',
                                'queue',
                                if (!playlist.smart) ...[
                                  'artwork',
                                  'export',
                                  'rename',
                                  'delete'
                                ]
                              ])
                                IconButton(
                                    tooltip: const {
                                      'play': '播放',
                                      'shuffle': '随机播放',
                                      'queue': '加入队列',
                                      'artwork': '编辑封面',
                                      'export': '导出播放列表',
                                      'rename': '重命名歌单',
                                      'delete': '删除歌单'
                                    }[action],
                                    onPressed: () => onAction(action),
                                    icon: Icon(
                                        const {
                                          'play': Icons.play_arrow,
                                          'shuffle': Icons.shuffle,
                                          'queue': Icons.queue_music,
                                          'artwork': Icons.image_outlined,
                                          'export': Icons.save_alt,
                                          'rename': Icons.edit,
                                          'delete': Icons.delete_outline
                                        }[action],
                                        color: p.onBg))
                            ])
                          ]))
                    ]))),
        if (playlist.tracks.isEmpty)
          const SliverToBoxAdapter(
              child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('歌单暂无曲目')))),
        SliverList.builder(
            itemCount: playlist.tracks.length,
            itemBuilder: (context, i) {
              final t = playlist.tracks[i];
              return TrackMenuRegion(
                  track: t,
                  client: client,
                  palette: p,
                  child: ListTile(
                      leading: CoverImage(
                          client: client, trackId: t.id, size: 42, palette: p),
                      title: Text(t.title, style: TextStyle(color: p.onBg)),
                      subtitle: Text('${t.artist} · ${fmtDuration(t.duration)}',
                          style: TextStyle(color: p.muted)),
                      trailing: playlist.smart
                          ? null
                          : IconButton(
                              tooltip: '从本歌单移出',
                              icon: const Icon(Icons.playlist_remove),
                              onPressed: () => onRemove(t)),
                      onTap: () async {
                        final r = await client
                            .sendCommand('playTrack', {'trackId': t.id});
                        if (r['ok'] != true && context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('${r['error']}')));
                      }));
            })
      ]))
    ]);
  }
}
