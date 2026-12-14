import '../window/native_file_picker.dart';
import '../widgets/compact_search_field.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/symfonium_theme.dart';
import '../theme/motion_system.dart';
import '../widgets/symfonium_widgets.dart';
import '../widgets/track_context_menu.dart';
import '../widgets/cascading_context_menu.dart';

class _FolderNode {
  final String id, name, path;
  final bool folder;
  const _FolderNode(this.id, this.name, this.path, this.folder);
  factory _FolderNode.json(Map j) => _FolderNode(
      '${j['id']}', '${j['name']}', '${j['path']}', j['folder'] == true);
}

/// Browses one backend directory at a time; synthetic roots only use indexed tracks.
class FoldersPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<TrackItem> tracks;
  final VoidCallback onBack;
  final ValueChanged<int>? onRootCount;
  final Future<void> Function()? onLibraryChanged;
  const FoldersPage(
      {super.key,
      required this.palette,
      required this.client,
      required this.tracks,
      required this.onBack,
      this.onRootCount,
      this.onLibraryChanged});
  @override
  State<FoldersPage> createState() => _FoldersPageState();
}

class _FoldersPageState extends State<FoldersPage> {
  List<_FolderNode> _trail = [], _nodes = [];
  bool _loading = true, _fallback = false;
  String _query = '', _error = '';
  int _revision = 0;
  final _search = TextEditingController();
  final _unindexed = <String, TrackItem>{};
  String _norm(String path) => path.replaceAll('/', r'\').toLowerCase();
  @override
  void initState() {
    super.initState();
    _load([]);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _addLocal({required bool folder}) async {
    try {
      if (folder) {
        final path = await NativeFilePicker.folder('添加音乐文件夹');
        if (path == null || !mounted) return;
        await _command('add', {'path': path});
      } else {
        final paths = await NativeFilePicker.openMultiple(
            '添加本地音乐文件', NativeFilePicker.audio);
        if (paths.isEmpty || !mounted) return;
        await _command('addFiles', {'paths': paths});
      }
      if (!mounted) return;
      await widget.onLibraryChanged?.call();
      if (mounted) await _load([]);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<Map> _command(String operation,
      [Map<String, dynamic> args = const {}]) async {
    final r = await widget.client
        .sendCommand('folders', {'operation': operation, ...args});
    if (r['ok'] != true) throw StateError('${r['error'] ?? '读取文件夹失败'}');
    return r['data'] as Map? ?? {};
  }

  List<_FolderNode> _indexedNodes(List<_FolderNode> trail) {
    final result = <String, _FolderNode>{};
    for (final t in widget.tracks
        .where((t) => RegExp(r'^[a-zA-Z]:[\\/]|^\\\\').hasMatch(t.filePath))) {
      final path = t.filePath.replaceAll('/', r'\');
      if (trail.isEmpty) {
        final root = path.startsWith(r'\\')
            ? path.split(r'\').take(4).join(r'\')
            : path.substring(0, 3);
        result[_norm(root)] = _FolderNode('', root, root, true);
      } else {
        final parent = trail.last.path.endsWith(r'\')
            ? trail.last.path
            : '${trail.last.path}\\';
        if (!_norm(path).startsWith(_norm(parent))) continue;
        final rest = path.substring(parent.length);
        final split = rest.indexOf(r'\');
        final folder = split >= 0;
        final name = folder ? rest.substring(0, split) : rest;
        final full = '$parent$name';
        result[_norm(full)] =
            _FolderNode(folder ? '' : t.id, name, full, folder);
      }
    }
    return result.values.toList();
  }

  Future<void> _load(List<_FolderNode> trail) async {
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      List<_FolderNode> nodes;
      if (trail.isEmpty) {
        final data = await _command('roots');
        nodes = (data['nodes'] as List? ?? [])
            .whereType<Map>()
            .map(_FolderNode.json)
            .where((n) => n.folder)
            .toList();
        _fallback = nodes.isEmpty;
        if (_fallback) nodes = _indexedNodes(trail);
      } else if (_fallback) {
        nodes = _indexedNodes(trail);
      } else {
        final data = await _command('children', {'nodeId': trail.last.id});
        nodes = (data['nodes'] as List? ?? [])
            .whereType<Map>()
            .map(_FolderNode.json)
            .toList();
      }
      final unindexed = <String, TrackItem>{};
      if (!_fallback) {
        for (final node in nodes.where((n) => !n.folder && _known(n).isEmpty)) {
          final data = await _command('songs', {'nodeId': node.id});
          final songs = (data['tracks'] as List? ?? []).whereType<Map>();
          if (songs.isNotEmpty) {
            final song = songs.first;
            unindexed[_norm(node.path)] =
                TrackItem.fromJson(Map<String, dynamic>.from(song)
                  ..['title'] = (song['songTitle'] ?? node.name)
                  ..['filePath'] = node.path);
          }
        }
      }
      if (!mounted || revision != _revision) return;
      _unindexed.addAll(unindexed);
      nodes.sort((a, b) => a.folder != b.folder
          ? (a.folder ? -1 : 1)
          : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() {
        _nodes = nodes;
        _trail = trail;
        _query = '';
        _search.clear();
        _loading = false;
      });
      if (trail.isEmpty) widget.onRootCount?.call(nodes.length);
    } catch (e) {
      if (mounted && revision == _revision)
        setState(() {
          _loading = false;
          _error = '$e';
        });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  List<TrackItem> _known(_FolderNode node) => widget.tracks
      .where((t) => node.folder
          ? _norm(t.filePath).startsWith(
              '${_norm(node.path).replaceAll(RegExp(r'\\+$'), '')}\\')
          : _norm(t.filePath) == _norm(node.path))
      .toList();
  Future<void> _act(_FolderNode node, String action) => _run(() async {
        if (action == 'reveal') {
          final winPath = node.path.replaceAll('/', '\\');
          await Process.start('explorer.exe', [winPath]);
          return;
        }
        if (!_fallback) {
          if (action == 'next') {
            final data = await _command('songs', {'nodeId': node.id});
            final ids = (data['tracks'] as List? ?? [])
                .whereType<Map>()
                .map((t) => t['id'])
                .toList();
            if (ids.isEmpty) return;
            final reply = await widget.client.sendCommand(
                'trackAction', {'operation': 'next', 'trackIds': ids});
            if (reply['ok'] != true) throw StateError('${reply['error']}');
            return;
          }
          await _command(action == 'queue' ? 'queue' : 'play',
              {'nodeId': node.id, 'shuffle': action == 'shuffle'});
        } else {
          final tracks = _known(node);
          if (action == 'shuffle') tracks.shuffle();
          if (tracks.isEmpty) return;
          final r = await widget.client.sendCommand(
              action == 'queue' || action == 'next' ? 'trackAction' : 'playAll',
              {
                if (action == 'queue' || action == 'next')
                  'operation': action == 'next' ? 'next' : 'addQueue',
                'trackIds': tracks.map((t) => t.id).toList()
              });
          if (r['ok'] != true) throw StateError('${r['error']}');
        }
      });
  Future<void> _menu(_FolderNode n, Offset position) async {
    final action = await showCascadingContextMenu<String>(context,
        position: position,
        palette: widget.palette,
        items: const [
          ContextMenuAction(label: '播放', value: 'play', icon: Icons.play_arrow),
          ContextMenuAction(
              label: '随机播放', value: 'shuffle', icon: Icons.shuffle),
          ContextMenuAction(
              label: '加入队列', value: 'queue', icon: Icons.queue_music),
          ContextMenuAction(
              label: '在资源管理器中打开', value: 'reveal', icon: Icons.folder_open),
        ]);
    if (action != null && mounted) await _act(n, action);
  }

  TrackItem _track(_FolderNode n) =>
      _known(n).firstOrNull ??
      _unindexed[_norm(n.path)] ??
      TrackItem.fromJson({'id': n.id, 'title': n.name, 'filePath': n.path});
  void _back() {
    if (_trail.isEmpty) {
      widget.onBack();
    } else {
      _load(_trail.sublist(0, _trail.length - 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final nodes = _nodes
        .where((n) =>
            '${n.name} ${n.path}'.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return Column(children: [
      SymfoniumSubHeader(
          palette: p, title: _trail.lastOrNull?.name ?? '文件', onBack: _back),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            TextButton(onPressed: () => _load([]), child: const Text('媒体源')),
            for (var i = 0; i < _trail.length; i++) ...[
              Icon(Icons.chevron_right, color: p.muted, size: 18),
              TextButton(
                  onPressed: () => _load(_trail.sublist(0, i + 1)),
                  child: Text(_trail[i].name)),
            ]
          ])),
      if (_trail.isNotEmpty)
        SymfoniumActionBar(
            palette: p,
            compactLeft: true,
            onPlay: () => _act(_trail.last, 'play'),
            onShuffle: () => _act(_trail.last, 'shuffle'),
            onAddQueue: () => _act(_trail.last, 'queue'),
            onQueueNext: () => _act(_trail.last, 'next'),
            rightActions: IconButton(
                tooltip: '刷新',
                onPressed: () => _load(List.of(_trail)),
                icon: const Icon(Icons.refresh))),
      if (_trail.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              OutlinedButton.icon(
                  onPressed: _loading ? null : () => _addLocal(folder: true),
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('添加文件夹')),
              OutlinedButton.icon(
                  onPressed: _loading ? null : () => _addLocal(folder: false),
                  icon: const Icon(Icons.audio_file_outlined),
                  label: const Text('添加音乐文件')),
              IconButton(
                  tooltip: '??',
                  onPressed: () => _load([]),
                  icon: const Icon(Icons.refresh)),
            ],
          ),
        ),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: CompactSearchField(
              controller: _search,
              hint: '过滤当前文件夹',
              onChanged: (v) => setState(() => _query = v))),
      if (_fallback)
        Padding(
            padding: const EdgeInsets.all(8),
            child:
                Text('未配置媒体源，正在显示曲库中的本地目录', style: TextStyle(color: p.muted))),
      if (_error.isNotEmpty)
        TextButton(
            onPressed: () => _load(List.of(_trail)),
            child: Text('$_error · 点击重试')),
      Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : nodes.isEmpty
                  ? Center(
                      child: Text('此目录没有可显示的音乐或子文件夹',
                          style: TextStyle(color: p.muted)))
                  : ListView.builder(
                      padding: EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(context).bottom),
                      itemCount: nodes.length,
                      itemBuilder: (context, i) {
                        final n = nodes[i];
                        if (n.folder)
                          return GestureDetector(
                              onSecondaryTapDown: (d) =>
                                  _menu(n, d.globalPosition),
                              child: TactilePress(
                                  onTap: () => _load([..._trail, n]),
                                  child: ListTile(
                                      hoverColor: p.surfaceHigh,
                                      leading: Icon(Icons.folder_rounded,
                                          color: p.accent),
                                      title: Text(n.name,
                                          style: TextStyle(color: p.onBg)),
                                      subtitle: Text(
                                          '${n.path}${_trail.isEmpty ? ' · ${_fallback ? '曲库目录' : '媒体源'}' : ''}',
                                          style: TextStyle(color: p.muted)),
                                      onTap: () => _load([..._trail, n]),
                                      trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                                tooltip: '播放此文件夹',
                                                onPressed: () =>
                                                    _act(n, 'play'),
                                                icon: const Icon(
                                                    Icons.play_arrow)),
                                            Builder(
                                                builder: (c) => IconButton(
                                                    tooltip: '文件夹菜单',
                                                    icon: const Icon(
                                                        Icons.more_vert),
                                                    onPressed: () {
                                                      final b =
                                                          c.findRenderObject()!
                                                              as RenderBox;
                                                      _menu(
                                                          n,
                                                          b.localToGlobal(Offset(
                                                              0,
                                                              b.size.height)));
                                                    }))
                                          ]))));
                        final t = _track(n);
                        return TrackMenuRegion(
                            track: t,
                            client: widget.client,
                            palette: p,
                            child: ListTile(
                                leading: CoverImage(
                                    client: widget.client,
                                    trackId: t.id,
                                    size: 42,
                                    palette: p),
                                title: Text(t.title,
                                    style: TextStyle(color: p.onBg)),
                                subtitle: Text(t.artist,
                                    style: TextStyle(color: p.muted)),
                                onTap: () => _act(n, 'play')));
                      }))
    ]);
  }
}
