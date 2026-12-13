import '../pages/tag_editor_page.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import 'symfonium_widgets.dart';
import 'cascading_context_menu.dart';

class TrackViewState extends ChangeNotifier {
  static final instance = TrackViewState();
  final hidden = <String>{};
  final excluded = <String>{};
  final blocked = <String>{};
  bool canMix(TrackItem t) =>
      !hidden.contains(t.id) &&
      !excluded.contains(t.id) &&
      !blocked.contains(t.id);
  void hide(TrackItem t) {
    hidden.add(t.id);
    notifyListeners();
  }

  void restore(TrackItem t) {
    hidden.remove(t.id);
    notifyListeners();
  }

  void toggleMix(TrackItem t, {bool block = false}) {
    final set = block ? blocked : excluded;
    if (!set.remove(t.id)) set.add(t.id);
    notifyListeners();
  }
}

class TrackMenuScope extends InheritedWidget {
  final List<TrackItem> tracks;
  final ValueChanged<String> onArtist;
  final ValueChanged<AlbumGroup> onAlbum;
  final ValueChanged<List<TrackItem>>? onTags;
  const TrackMenuScope(
      {super.key,
      required this.tracks,
      required this.onArtist,
      required this.onAlbum,
      this.onTags,
      required super.child});
  static TrackMenuScope? of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<TrackMenuScope>();
  @override
  bool updateShouldNotify(TrackMenuScope oldWidget) =>
      tracks != oldWidget.tracks;
}

/// Shared row wrapper keeps hiding, secondary click and the overflow entry consistent.
class TrackMenuRegion extends StatelessWidget {
  final TrackItem track;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final ListTile child;
  const TrackMenuRegion(
      {super.key,
      required this.track,
      required this.client,
      required this.palette,
      required this.child});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: TrackViewState.instance,
      builder: (context, _) {
        if (TrackViewState.instance.hidden.contains(track.id))
          return const SizedBox.shrink();
        void open(Offset position) => showTrackContextMenu(context,
            position: position, track: track, client: client, palette: palette);
        return GestureDetector(
            onSecondaryTapDown: (d) => open(d.globalPosition),
            child: ListTile(
                dense: child.dense,
                contentPadding: child.contentPadding,
                leading: child.leading,
                title: child.title,
                subtitle: child.subtitle,
                onTap: () {
                  if (TrackViewState.instance.blocked.contains(track.id)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('本次会话已禁播，请在管理歌曲中解除')));
                    return;
                  }
                  child.onTap?.call();
                },
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (child.trailing != null) child.trailing!,
                  Builder(
                      builder: (c) => IconButton(
                          tooltip: '歌曲菜单',
                          icon: const Icon(Icons.more_vert_rounded, size: 20),
                          onPressed: () {
                            final box = c.findRenderObject()! as RenderBox;
                            open(box.localToGlobal(Offset(0, box.size.height)));
                          })),
                ])));
      });
}

List<ContextMenuEntry<String>> userRatingMenuEntries() => [
      for (var n = 1; n <= 5; n++)
        ContextMenuAction(
            label: '$n 星', icon: Icons.star_rounded, value: 'rating:$n'),
    ];

Future<List<String>> loadPlaylistNames(CelestePipeClient client) async {
  final res = await client.sendCommand('browse', {'operation': 'get'});
  if (res['ok'] != true)
    throw StateError((res['error'] ?? '读取歌单失败').toString());
  return ((res['data'] as Map?)?['playlists'] as List? ?? [])
      .whereType<Map>()
      .map((e) => e['name'].toString())
      .toList();
}

List<ContextMenuEntry<String>> playlistMenuEntries(List<String> names) => [
      for (final name in names)
        ContextMenuAction(
            label: name, icon: Icons.playlist_play, value: 'playlist:$name'),
      const ContextMenuDivider(),
      const ContextMenuAction(
          label: '新建歌单...', icon: Icons.add, value: 'playlist:'),
    ];

Future<void> addTracksToPlaylist(
    BuildContext context, CelestePipeClient client, List<String> ids,
    {required String playlistName}) async {
  var name = playlistName;
  if (name.isEmpty) {
    name = await showDialog<String>(
            context: context, builder: (_) => const _NameDialog()) ??
        '';
    if (name.isEmpty) return;
    final created = await client
        .sendCommand('browse', {'operation': 'createPlaylist', 'name': name});
    if (created['ok'] != true) throw StateError(created['error'].toString());
  }
  final added = await client
      .sendCommand('albumPlaylist', {'name': name, 'trackIds': ids});
  if (added['ok'] != true) throw StateError(added['error'].toString());
  if (context.mounted)
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已加入歌单')));
}

Future<void> openMusicSearch(String query, {bool genius = false}) async {
  final url = genius
      ? Uri.https('genius.com', '/search', {'q': query})
      : Uri.https('www.google.com', '/search', {'q': query});
  await Process.start('explorer.exe', [url.toString()]);
}

Future<void> showTrackContextMenu(BuildContext context,
    {required Offset position,
    required TrackItem track,
    required CelestePipeClient client,
    required SymfoniumPalette palette}) async {
  final scope = TrackMenuScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void toast(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  Future<Map<String, dynamic>> command(String operation,
      [Map<String, dynamic> args = const {}]) async {
    final r = await client.sendCommand('trackAction', {
      'operation': operation,
      'trackIds': [track.id],
      ...args
    });
    if (r['ok'] != true) throw StateError((r['error'] ?? '操作失败').toString());
    return Map<String, dynamic>.from(r['data'] as Map? ?? {});
  }

  Future<void> info(String title, String text) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(child: SelectableText(text)),
              actions: [
                TextButton(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      toast('已复制');
                    },
                    child: const Text('复制')),
                TextButton(
                    onPressed: () => Navigator.pop(c), child: const Text('关闭'))
              ]));
  try {
    final loaded =
        await Future.wait<Object>([command('get'), loadPlaylistNames(client)]);
    if (!context.mounted) return;
    final state = loaded[0] as Map<String, dynamic>;
    final names = loaded[1] as List<String>;
    final liked = state['favorite'] == true;
    final view = TrackViewState.instance;
    ContextMenuAction<String> item(String id, IconData icon, String title,
            {bool destructive = false}) =>
        ContextMenuAction(
            value: id, icon: icon, label: title, destructive: destructive);
    final action = await showCascadingContextMenu<
        String>(context, position: position, palette: palette, items: [
      item('play', Icons.play_arrow, '播放'),
      item('next', Icons.playlist_play, '下一首播放'),
      item('addQueue', Icons.queue_music,
          '加入队列 · ≈ ${fmtDuration(track.duration)}'),
      item('mix', Icons.shuffle, '即兴混播（找相似歌曲）'),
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
      item('artist', Icons.person_outline, '前往艺术家'),
      ContextMenuSubmenu(label: '查看与查找', icon: Icons.search, items: [
        item('album', Icons.album_outlined, '定位到专辑'),
        item('cover', Icons.image_outlined, '查看封面'),
        item('audio', Icons.info_outline, '详细信息 / 音频体检'),
        item('lists', Icons.playlist_play, '收在哪些歌单'),
        item('web', Icons.search, '网络搜索'),
        item('genius', Icons.search, 'Genius 搜索'),
      ]),
      const ContextMenuDivider(),
      item('tags', Icons.edit_outlined, '编辑标签'),
      item('reveal', Icons.folder_open, '在文件夹中显示'),
      item('copy', Icons.copy, '复制歌名与艺术家'),
      ContextMenuSubmenu(label: '管理歌曲', icon: Icons.settings_outlined, items: [
        item('block', Icons.block,
            view.blocked.contains(track.id) ? '解除禁播（本次会话）' : '禁播这首歌（本次会话）'),
        item(
            'exclude',
            Icons.shuffle,
            view.excluded.contains(track.id)
                ? '恢复个人混播（本次会话）'
                : '从个人混播中排除（本次会话）'),
        item('played', Icons.check, '标记为已播放'),
        item('rescan', Icons.refresh, '重扫内嵌标签'),
        const ContextMenuDivider(),
        item('hide', Icons.visibility_off_outlined, '在曲库中隐藏（支持撤销）'),
        if (state['canDelete'] == true)
          item('delete', Icons.delete_outline, '删除文件（移入回收站）',
              destructive: true),
      ]),
    ]);
    if (action == null || !context.mounted) return;
    if (action.startsWith('rating:')) {
      final n = int.parse(action.substring(7));
      await command('rating', {'value': n});
      toast('已评分：$n 星');
      return;
    }
    if (action.startsWith('playlist:')) {
      await addTracksToPlaylist(context, client, [track.id],
          playlistName: action.substring(9));
      return;
    }
    switch (action) {
      case 'play':
      case 'next':
      case 'addQueue':
        if (view.blocked.contains(track.id)) {
          toast('本次会话已禁播，请在管理歌曲中解除');
          return;
        }
        await command(action);
        toast('操作已完成');
      case 'mix':
        final pool = (scope?.tracks ?? [track])
            .where((t) =>
                view.canMix(t) &&
                (t.artist == track.artist ||
                    (t.genre.isNotEmpty && t.genre == track.genre) ||
                    (t.album == track.album &&
                        t.displayArtist == track.displayArtist)))
            .toList()
          ..shuffle();
        final r = await client.sendCommand(
            'playAll', {'trackIds': pool.take(200).map((t) => t.id).toList()});
        if (r['ok'] != true)
          throw StateError((r['error'] ?? '没有可混播的曲目').toString());
      case 'favorite':
        await command('favorite', {'value': !liked});
        toast(liked ? '已取消喜欢' : '已喜欢');
      case 'artist':
        scope?.onArtist(track.artist);
      case 'album':
        final tracks = (scope?.tracks ?? [track])
            .where((t) =>
                t.album == track.album &&
                t.displayArtist == track.displayArtist)
            .toList();
        scope?.onAlbum(AlbumGroup(
            name: track.album,
            artist: track.displayArtist,
            year: track.year,
            coverTrackId: track.id,
            tracks: tracks));
      case 'copy':
        await Clipboard.setData(
            ClipboardData(text: '${track.title} - ${track.artist}'));
        toast('已复制');
      case 'reveal':
        await command('reveal');
      case 'tags':
        openTagEditor(context, client, [track]);
      case 'cover':
        await showDialog<void>(
            context: context,
            builder: (_) => Dialog(
                child: SizedBox(
                    width: 600,
                    height: 600,
                    child: CoverImage(
                        client: client,
                        trackId: track.id,
                        palette: palette,
                        decodeSize: 1024))));
      case 'audio':
        await info('详细信息 / 音频体检',
            '${track.title}\n${track.qualityBadge}\n时长：${fmtDuration(track.duration)}\n文件：${track.filePath}\n\n以上为文件元数据，未进行响度测量。');
      case 'lists':
        final data = await command('playlists');
        if (context.mounted)
          await info(
              '收在哪些歌单',
              (data['names'] as List? ?? []).join('\n').isEmpty
                  ? '尚未加入歌单'
                  : (data['names'] as List).join('\n'));
      case 'web':
      case 'genius':
        await openMusicSearch('${track.title} ${track.artist}',
            genius: action == 'genius');
      case 'exclude':
      case 'block':
        view.toggleMix(track, block: action == 'block');
        toast('已更新本次会话偏好');
      case 'played':
        await command('markPlayed');
        toast('已标记为已播放');
      case 'rescan':
        final rescanned = await command('rescan');
        if (context.mounted)
          await info('重新读取的内嵌标签', rescanned['tags'].toString());
      case 'hide':
        view.hide(track);
        messenger.showSnackBar(SnackBar(
            content: const Text('已隐藏歌曲（本次会话）'),
            action: SnackBarAction(
                label: '撤销', onPressed: () => view.restore(track))));
      case 'delete':
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
                    title:
                        const Text('删除文件', style: TextStyle(color: Colors.red)),
                    content: Text(
                        '确定将以下文件移入回收站？同一文件的其他 CUE 曲目也会受到影响。\n${track.filePath}'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('取消')),
                      TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('移入回收站',
                              style: TextStyle(color: Colors.red)))
                    ]));
        if (confirmed == true) {
          await command('recycle');
          for (final sibling in scope?.tracks ?? [track]) {
            if (sibling.filePath == track.filePath) view.hide(sibling);
          }
          toast('已移入回收站');
        }
    }
  } catch (e) {
    toast('操作失败：$e');
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('新建歌单'),
          content: TextField(
              controller: controller, autofocus: true, maxLength: 120),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            TextButton(
                onPressed: () {
                  if (controller.text.trim().isNotEmpty)
                    Navigator.pop(context, controller.text.trim());
                },
                child: const Text('创建并加入'))
          ]);
}

void openTagEditor(
    BuildContext context, CelestePipeClient client, List<TrackItem> tracks) {
  final callback = TrackMenuScope.of(context)?.onTags;
  if (callback != null) {
    callback(tracks);
    return;
  }
  Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (c) => Scaffold(
          body: TagEditorPage(
              client: client,
              initialTracks: tracks,
              onBack: () => Navigator.of(c).pop()))));
}
