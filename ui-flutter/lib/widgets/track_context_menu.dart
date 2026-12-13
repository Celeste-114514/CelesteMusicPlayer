import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import 'symfonium_widgets.dart';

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
  const TrackMenuScope(
      {super.key,
      required this.tracks,
      required this.onArtist,
      required this.onAlbum,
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

Future<int?> showUserRatingDialog(BuildContext context) => showDialog<int>(
    context: context,
    builder: (c) => SimpleDialog(title: const Text('更改用户评分'), children: [
          for (var n = 1; n <= 5; n++)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(c, n),
                child: Row(children: [
                  for (var i = 0; i < 5; i++)
                    Icon(
                        i < n ? Icons.star_rounded : Icons.star_border_rounded),
                  Text('  $n 星')
                ])),
        ]));

Future<void> addTracksToPlaylist(
    BuildContext context, CelestePipeClient client, List<String> ids) async {
  final res = await client.sendCommand('browse', {'operation': 'get'});
  if (!context.mounted) return;
  if (res['ok'] != true) throw StateError(res['error'].toString());
  final playlists = ((res['data'] as Map?)?['playlists'] as List? ?? [])
      .whereType<Map>()
      .toList();
  final choice = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('加入歌单'), children: [
            for (final list in playlists)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, list['name'].toString()),
                  child: Text(list['name'].toString())),
            SimpleDialogOption(
                onPressed: () => Navigator.pop(c, ''),
                child: const Text('新建歌单...')),
          ]));
  if (choice == null || !context.mounted) return;
  var name = choice;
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
  Future<String?> choose(String title, Map<String, String> options) =>
      showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(title: Text(title), children: [
                for (final e in options.entries)
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, e.key),
                      child: Text(e.value,
                          style: e.key == 'delete'
                              ? const TextStyle(color: Colors.red)
                              : null))
              ]));
  try {
    final state = await command('get');
    if (!context.mounted) return;
    final liked = state['favorite'] == true;
    final view = TrackViewState.instance;
    PopupMenuItem<String> item(String id, IconData icon, String title) =>
        PopupMenuItem(
            value: id,
            child: Row(children: [
              Icon(icon, size: 19, color: palette.accent),
              const SizedBox(width: 12),
              Flexible(child: Text(title))
            ]));
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
        context: context,
        color: palette.surfaceHigh,
        position: RelativeRect.fromSize(
            Rect.fromPoints(position, position), overlay.size),
        items: [
          item('play', Icons.play_arrow, '播放'),
          item('next', Icons.playlist_play, '下一首播放'),
          item('addQueue', Icons.queue_music,
              '加入队列 · ≈ ${fmtDuration(track.duration)}'),
          item('mix', Icons.shuffle, '即兴混播（找相似歌曲）'),
          const PopupMenuDivider(),
          item('favorite', liked ? Icons.favorite : Icons.favorite_border,
              liked ? '取消喜欢' : '喜欢'),
          item('rating', Icons.star_outline, '更改用户评分...'),
          item('playlist', Icons.playlist_add, '加入歌单...'),
          const PopupMenuDivider(),
          item('artist', Icons.person_outline, '前往艺术家'),
          item('album', Icons.album_outlined, '定位到专辑'),
          item('view', Icons.search, '查看与查找...'),
          const PopupMenuDivider(),
          item('tags', Icons.edit_outlined, '编辑标签'),
          item('reveal', Icons.folder_open, '在文件夹中显示'),
          item('copy', Icons.copy, '复制歌名与艺术家'),
          item('manage', Icons.settings_outlined, '管理歌曲...'),
        ]);
    if (action == null || !context.mounted) return;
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
      case 'rating':
        final n = await showUserRatingDialog(context);
        if (n != null) {
          await command('rating', {'value': n});
          toast('已评分：$n 星');
        }
      case 'playlist':
        await addTracksToPlaylist(context, client, [track.id]);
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
        await info('单曲标签（可复制）',
            '歌名：${track.title}\n艺术家：${track.artist}\n专辑：${track.album}\n专辑艺术家：${track.albumArtist}\n年份：${track.year}\n流派：${track.genre}\n曲目号：${track.trackNumber}\n文件：${track.filePath}');
      case 'view':
        final sub = await choose('查看与查找', {
          'cover': '查看封面大图',
          'audio': '详细信息 / 音频体检',
          'lists': '收在哪些歌单',
          'web': '网络搜索',
          'genius': 'Genius 搜索'
        });
        if (!context.mounted) return;
        switch (sub) {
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
                genius: sub == 'genius');
        }
      case 'manage':
        final sub = await choose('管理歌曲', {
          'exclude': view.excluded.contains(track.id)
              ? '允许加入个人混播（本次会话）'
              : '从个人混播中排除（本次会话）',
          'block':
              view.blocked.contains(track.id) ? '解除禁播（本次会话）' : '禁播这首歌（本次会话）',
          'played': '标记为已播放',
          'rescan': '重扫内嵌标签',
          'hide': '在曲库中隐藏（支持撤销）',
          if (state['canDelete'] == true) 'delete': '删除文件（移入回收站）'
        });
        if (!context.mounted) return;
        switch (sub) {
          case 'exclude':
          case 'block':
            view.toggleMix(track, block: sub == 'block');
            toast('已更新本次会话偏好');
          case 'played':
            await command('markPlayed');
            toast('已标记为已播放');
          case 'rescan':
            final data = await command('rescan');
            if (context.mounted)
              await info('重新读取的内嵌标签', data['tags'].toString());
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
                        title: const Text('删除文件',
                            style: TextStyle(color: Colors.red)),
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
