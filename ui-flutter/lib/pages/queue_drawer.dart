import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../models/ui_profile.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/profile_material.dart';
import '../widgets/symfonium_widgets.dart';

class _QueueTrackRow {
  final String id;
  final int index;
  final String title;
  final String artist;
  final String album;
  final double duration;
  final String format;

  const _QueueTrackRow({
    required this.id,
    required this.index,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.format,
  });
}

/// 右侧滑出式真实「播放队列」抽屉：
/// - 接入 C# 后台 `queue` 命令（get / play / move）
/// - 支持点击切歌与拖拽排序（无缝同步后台不打断播放）
class QueueDrawerPanel extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final String currentTrackId;
  final VoidCallback onClose;

  const QueueDrawerPanel({
    super.key,
    required this.palette,
    required this.client,
    required this.currentTrackId,
    required this.onClose,
  });

  @override
  State<QueueDrawerPanel> createState() => _QueueDrawerPanelState();
}

class _QueueDrawerPanelState extends State<QueueDrawerPanel> {
  bool _loading = true;
  int _revision = 0;
  int _total = 0;
  int _currentIndex = -1;
  double _totalSeconds = 0;
  double _remainingSeconds = 0;
  String _order = '';
  List<_QueueTrackRow> _tracks = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  @override
  void didUpdateWidget(covariant QueueDrawerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentTrackId != widget.currentTrackId) {
      _loadQueue(silent: true);
    }
  }

  Future<void> _loadQueue({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final res = await widget.client.sendCommand('queue', {
      'operation': 'get',
      'offset': 0,
    });
    if (!mounted) return;
    if (res['ok'] == true && res['data'] is Map) {
      _applyQueueSnapshot(Map<String, dynamic>.from(res['data'] as Map));
    } else {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? '无法读取播放队列').toString();
      });
    }
  }

  void _applyQueueSnapshot(Map<String, dynamic> data) {
    final rawTracks = (data['tracks'] as List?) ?? const [];
    final summary = data['summary'] is Map ? Map<String, dynamic>.from(data['summary'] as Map) : const <String, dynamic>{};
    final rows = rawTracks.whereType<Map>().map((m) {
      return _QueueTrackRow(
        id: (m['id'] ?? '').toString(),
        index: (m['index'] as num?)?.toInt() ?? 0,
        title: (m['title'] ?? '未知曲目').toString(),
        artist: (m['artist'] ?? '').toString(),
        album: (m['album'] ?? '').toString(),
        duration: (m['duration'] as num?)?.toDouble() ?? 0.0,
        format: (m['format'] ?? '').toString(),
      );
    }).toList();

    setState(() {
      _loading = false;
      _error = null;
      _revision = (data['revision'] as num?)?.toInt() ?? 0;
      _total = (data['total'] as num?)?.toInt() ?? rows.length;
      _currentIndex = (data['currentIndex'] as num?)?.toInt() ?? -1;
      _order = (data['order'] ?? '').toString();
      _totalSeconds = (summary['totalSeconds'] as num?)?.toDouble() ?? 0;
      _remainingSeconds = (summary['remainingSeconds'] as num?)?.toDouble() ?? 0;
      _tracks = rows;
    });
  }

  Future<void> _playRow(_QueueTrackRow row) async {
    final res = await widget.client.sendCommand('queue', {
      'operation': 'play',
      'index': row.index,
      'revision': _revision,
      'trackId': row.id,
    });
    if (!mounted) return;
    if (res['ok'] == true && res['data'] is Map) {
      _applyQueueSnapshot(Map<String, dynamic>.from(res['data'] as Map));
    } else {
      _loadQueue(silent: true);
    }
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _tracks.length || oldIndex == newIndex) return;

    final moved = _tracks[oldIndex];
    final optimistic = List<_QueueTrackRow>.from(_tracks);
    final item = optimistic.removeAt(oldIndex);
    optimistic.insert(newIndex, item);
    setState(() => _tracks = optimistic);

    final res = await widget.client.sendCommand('queue', {
      'operation': 'move',
      'from': moved.index,
      'to': newIndex,
      'revision': _revision,
      'trackId': moved.id,
    });
    if (!mounted) return;
    if (res['ok'] == true && res['data'] is Map) {
      _applyQueueSnapshot(Map<String, dynamic>.from(res['data'] as Map));
    } else {
      _loadQueue(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final material = UiProfileController.instance.profile.surfaceMaterial;
    final body = SizedBox(
      width: 390,
      child: Column(
          children: [
            // 顶部标题栏
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
              child: Row(
                children: [
                  Icon(Icons.queue_music_rounded, color: p.accent, size: 21),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('播放队列', style: TextStyle(color: p.onBg, fontSize: 16, fontWeight: FontWeight.w600)),
                        Text(
                          _total > 0
                              ? '共 $_total 首 · 剩余 ${fmtDuration(_remainingSeconds)} / 总计 ${fmtDuration(_totalSeconds)}${_order.isNotEmpty ? ' · $_order' : ''}'
                              : '当前队列为空',
                          style: TextStyle(color: p.muted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新队列',
                    onPressed: () => _loadQueue(),
                    icon: Icon(Icons.refresh_rounded, color: p.muted, size: 19),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: widget.onClose,
                    icon: Icon(Icons.close_rounded, color: p.onBg, size: 20),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.onBg.withValues(alpha: 0.08)),
            // 内容区
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(strokeWidth: 2.5, color: p.accent))
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, style: TextStyle(color: p.muted, fontSize: 13)),
                              const SizedBox(height: 10),
                              FilledButton.tonal(onPressed: () => _loadQueue(), child: const Text('重试')),
                            ],
                          ),
                        )
                      : _tracks.isEmpty
                          ? Center(
                              child: Text('点击任意歌曲或专辑开始构建队列',
                                  style: TextStyle(color: p.muted, fontSize: 13)),
                            )
                          : ReorderableListView.builder(
                              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                              buildDefaultDragHandles: false,
                              itemCount: _tracks.length,
                              onReorderItem: _reorder,
                              itemBuilder: (context, i) {
                                final row = _tracks[i];
                                final isCurrent = row.index == _currentIndex;
                                return AnimatedContainer(
                                  key: ValueKey<String>('${row.index}_${row.id}'),
                                  duration: CelesteMotion.micro,
                                  margin: const EdgeInsets.symmetric(vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isCurrent ? p.tonal.withValues(alpha: 0.42) : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
                                    leading: CoverImage(
                                      client: widget.client,
                                      trackId: row.id,
                                      size: 38,
                                      radius: 6,
                                      palette: p,
                                    ),
                                    title: Text(
                                      row.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isCurrent ? p.accent : p.onBg,
                                        fontSize: 13,
                                        fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${row.artist}${row.format.isNotEmpty ? ' · ${row.format}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: p.muted, fontSize: 11.5),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(fmtDuration(row.duration), style: TextStyle(color: p.muted, fontSize: 11.5)),
                                        const SizedBox(width: 4),
                                        ReorderableDragStartListener(
                                          index: i,
                                          child: Padding(
                                            padding: const EdgeInsets.all(4),
                                            child: Icon(Icons.drag_handle_rounded, color: p.muted, size: 18),
                                          ),
                                        ),
                                      ],
                                    ),
                                    onTap: () => _playRow(row),
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
    );
    if (material != 'solid') {
      return ProfileMaterial(
        color: p.rail,
        borderRadius: BorderRadius.circular(18),
        elevated: true,
        child: body,
      );
    }
    return Material(
      color: p.rail,
      elevation: 18,
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}
