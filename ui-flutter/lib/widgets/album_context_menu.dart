import 'track_context_menu.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';

/// View-only hiding is shared by home and every album grid for this session.
class AlbumViewState extends ChangeNotifier {
  static final instance = AlbumViewState();
  final Set<String> _hidden = {};
  String keyOf(AlbumGroup a) => '${a.artist}\u0000${a.name}';
  List<AlbumGroup> visible(List<AlbumGroup> albums) =>
      albums.where((a) => !_hidden.contains(keyOf(a))).toList();
  void hide(AlbumGroup a) {
    _hidden.add(keyOf(a));
    notifyListeners();
  }

  void restore(AlbumGroup a) {
    _hidden.remove(keyOf(a));
    notifyListeners();
  }
}

Future<void> showAlbumContextMenu(
  BuildContext context, {
  required Offset position,
  required AlbumGroup album,
  required CelestePipeClient client,
  required SymfoniumPalette palette,
  required ValueChanged<AlbumGroup> onPlay,
  ValueChanged<String>? onOpenArtist,
}) async {
  final p = palette;
  final ids = album.tracks.map((t) => t.id).toList();
  final messenger = ScaffoldMessenger.of(context);
  void toast(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  Future<bool> command(String name, Map<String, dynamic> args) async {
    final res = await client.sendCommand(name, args);
    if (res['ok'] != true) {
      toast((res['error'] ?? '操作失败').toString());
      return false;
    }
    return true;
  }

  Future<void> copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    toast('已复制');
  }

  Future<void> info(String title, String text) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
              backgroundColor: p.surfaceHigh,
              title: Text(title),
              content: SingleChildScrollView(child: SelectableText(text)),
              actions: [
                TextButton(
                    onPressed: () => copy(text), child: const Text('复制')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('关闭'))
              ]));
  final favoriteReply = await client
      .sendCommand('trackAction', {'operation': 'get', 'trackIds': ids});
  if (!context.mounted) return;
  final liked = (favoriteReply['data'] as Map?)?['favorite'] == true;
  PopupMenuItem<String> item(String value, IconData icon, String text) =>
      PopupMenuItem(
          value: value,
          child: Row(children: [
            Icon(icon, size: 19, color: p.accent),
            const SizedBox(width: 12),
            Flexible(child: Text(text, style: TextStyle(color: p.onBg)))
          ]));
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final action = await showMenu<String>(
      context: context,
      color: p.surfaceHigh,
      constraints: const BoxConstraints(minWidth: 250, maxWidth: 360),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      position: RelativeRect.fromSize(
          Rect.fromPoints(position, position), overlay.size),
      items: [
        item('play', Icons.play_arrow_rounded, '播放'),
        item('shuffle', Icons.shuffle_rounded, '随机播放'),
        item('next', Icons.playlist_play_rounded, '下一首播放'),
        item('playlist', Icons.playlist_add_rounded, '整张加入歌单...'),
        item('queue', Icons.queue_music_rounded,
            '加入队列 · ≈ ${fmtDuration(album.totalDuration)}'),
        const PopupMenuDivider(),
        item(
            'favorite',
            liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            liked ? '取消喜欢专辑' : '喜欢专辑'),
        item('artist', Icons.person_outline, '前往 ${album.artist}'),
        item('rating', Icons.star_outline, '更改用户评分...'),
        item('reveal', Icons.folder_open_rounded, '在文件夹中显示'),
        item('tags', Icons.edit_outlined, '编辑专辑标签'),
        item('loudness', Icons.graphic_eq_rounded, '分析响度'),
        item('copy', Icons.copy_rounded, '复制专辑信息'),
        item('cover', Icons.image_outlined, '复制专辑封面'),
        const PopupMenuDivider(),
        item('genius', Icons.search, 'Genius 搜索'),
        item('refreshCover', Icons.refresh, '刷新/移除已缓存封面'),
        item('hide', Icons.visibility_off_outlined, '隐藏专辑'),
        item('merge', Icons.merge_rounded, '合并专辑'),
      ]);
  if (action == null || !context.mounted) return;
  try {
    switch (action) {
      case 'artist':
        (onOpenArtist ?? TrackMenuScope.of(context)?.onArtist)
            ?.call(album.artist);
      case 'rating':
        final rating = await showUserRatingDialog(context);
        if (rating != null &&
            await command('trackAction', {
              'operation': 'rating',
              'trackIds': ids,
              'value': rating
            })) toast('已更新专辑评分');
      case 'genius':
        await openMusicSearch('${album.artist} ${album.name}', genius: true);
      case 'refreshCover':
        client.clearCoverCache(ids);
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        toast('已清除封面内存缓存并刷新');
      case 'play':
        onPlay(album);
      case 'shuffle':
        final tracks = List<TrackItem>.of(album.tracks)..shuffle();
        await command(
            'playAll', {'trackIds': tracks.map((t) => t.id).toList()});
      case 'next':
      case 'queue':
        if (await command('trackAction', {
          'operation': action == 'next' ? 'next' : 'addQueue',
          'trackIds': ids
        })) toast(action == 'next' ? '已插入下一首位置' : '已加入队列');
      case 'favorite':
        if (await command('trackAction', {
          'operation': 'favorite',
          'trackIds': ids,
          'value': !liked
        })) toast(liked ? '已取消喜欢专辑' : '已喜欢专辑');
      case 'playlist':
        final res = await client.sendCommand('browse', {'operation': 'get'});
        if (res['ok'] != true) {
          toast((res['error'] ?? '读取歌单失败').toString());
          return;
        }
        if (!context.mounted) return;
        final names = (((res['data'] as Map?)?['playlists'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => e['name'].toString())
            .toList();
        final choice = await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
                    backgroundColor: p.surfaceHigh,
                    title: const Text('整张加入歌单'),
                    children: [
                      for (final name in names)
                        SimpleDialogOption(
                            onPressed: () => Navigator.pop(ctx, name),
                            child: Text(name)),
                      SimpleDialogOption(
                          onPressed: () => Navigator.pop(ctx, ''),
                          child: const Text('新建歌单...'))
                    ]));
        if (choice == null || !context.mounted) return;
        var target = choice;
        if (target.isEmpty) {
          target = await showDialog<String>(
                  context: context,
                  builder: (_) => const _PlaylistNameDialog()) ??
              '';
          if (target.isEmpty) return;
          if (!await command(
              'browse', {'operation': 'createPlaylist', 'name': target}))
            return;
        }
        if (await command('albumPlaylist', {'name': target, 'trackIds': ids}))
          toast('已将整张专辑加入歌单');
      case 'reveal':
        final path = album.tracks.firstOrNull?.filePath ?? '';
        if (path.isEmpty) {
          toast('专辑没有本地文件');
          return;
        }
        await Process.start('explorer.exe', ['/select,$path']);
      case 'tags':
        await info('编辑专辑标签',
            '专辑：${album.name}\n艺术家：${album.artist}\n年份：${album.year > 0 ? album.year : "未知"}\n流派：${album.primaryGenre}\n曲目数：${album.tracks.length}\n\n当前管道尚未开放标签写回；可选择并复制以上信息。');
      case 'loudness':
        await info('专辑响度 / 音质概要',
            '曲目数：${album.tracks.length}\n总时长：${fmtDuration(album.totalDuration)}\n${album.tracks.map((t) => '${t.title} · ${t.qualityBadge}').join('\n')}\n\n当前管道未开放响度扫描，未测量 LUFS / ReplayGain。');
      case 'copy':
        final full = await showDialog<bool>(
            context: context,
            builder: (ctx) =>
                SimpleDialog(title: const Text('复制专辑信息'), children: [
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('艺术家 - 专辑名')),
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('完整曲目清单'))
                ]));
        if (full != null)
          await copy(full
              ? '${album.artist} - ${album.name}\n${album.tracks.map((t) => '${t.trackNumber}. ${t.title} - ${t.artist} (${fmtDuration(t.duration)})').join('\n')}'
              : '${album.artist} - ${album.name}');
      case 'cover':
        final path =
            await client.resolveCoverPath(album.coverTrackId, size: 1024);
        if (path == null) {
          toast('此专辑没有可复制的封面');
          return;
        }
        if (Platform.isWindows) {
          // Pass the path as base64 data, never interpolate a path into shell code.
          final encodedPath = base64Encode(utf8.encode(path));
          final script =
              "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; "
              "\$p=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$encodedPath')); "
              "\$i=[Drawing.Image]::FromFile(\$p); try { [Windows.Forms.Clipboard]::SetImage(\$i) } finally { \$i.Dispose() }";
          final bytes = <int>[];
          for (final c in script.codeUnits) {
            bytes.addAll([c & 255, c >> 8]);
          }
          try {
            final result = await Process.run('powershell.exe', [
              '-NoProfile',
              '-NonInteractive',
              '-STA',
              '-WindowStyle',
              'Hidden',
              '-EncodedCommand',
              base64Encode(bytes)
            ]);
            if (result.exitCode == 0) {
              toast('已复制专辑封面');
              return;
            }
          } catch (_) {/* Fall back to the local path below. */}
        }
        await Clipboard.setData(ClipboardData(text: path));
        toast('图片复制失败，已复制封面文件路径');
      case 'hide':
        AlbumViewState.instance.hide(album);
        messenger.showSnackBar(SnackBar(
            content: const Text('已隐藏专辑（本次会话）'),
            action: SnackBarAction(
                label: '撤销',
                onPressed: () => AlbumViewState.instance.restore(album))));
      case 'merge':
        await info('合并专辑', '当前管道未开放专辑合并。为保留原始标签与曲库分组，本次未修改任何专辑。');
    }
  } catch (e) {
    toast('操作失败：$e');
  }
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog();
  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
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
              controller: controller,
              autofocus: true,
              maxLength: 120,
              decoration: const InputDecoration(labelText: '歌单名称')),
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

class AlbumFavoriteButton extends StatefulWidget {
  final AlbumGroup album;
  final CelestePipeClient client;
  const AlbumFavoriteButton(
      {super.key, required this.album, required this.client});
  @override
  State<AlbumFavoriteButton> createState() => _AlbumFavoriteButtonState();
}

class _AlbumFavoriteButtonState extends State<AlbumFavoriteButton> {
  bool _liked = false, _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AlbumFavoriteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.album != widget.album) _load();
  }

  Future<void> _load() async {
    final album = widget.album;
    final r = await widget.client.sendCommand('trackAction', {
      'operation': 'get',
      'trackIds': album.tracks.map((t) => t.id).toList()
    });
    if (mounted && identical(album, widget.album))
      setState(() => _liked = (r['data'] as Map?)?['favorite'] == true);
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      await _load();
      final r = await widget.client.sendCommand('trackAction', {
        'operation': 'favorite',
        'value': !_liked,
        'trackIds': widget.album.tracks.map((t) => t.id).toList()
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
      tooltip: _liked ? '取消喜欢专辑' : '喜欢专辑',
      onPressed: _busy ? null : _toggle,
      icon: Icon(
          _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded));
}
