import 'package:flutter/material.dart';

final RegExp _kTag = RegExp(r'\[(\d{1,2}):(\d{1,2}(?:\.\d{1,3})?)\]');
final RegExp _kLead = RegExp(r'^(?:\[\d{1,2}:\d{1,2}(?:\.\d{1,3})?\])+');
final RegExp _kWord = RegExp(r'<\d+:\d+(?:\.\d+)?>');

double? _lineSeconds(String line) {
  final lead = _kLead.firstMatch(line);
  if (lead == null) return null;
  final m = _kTag.firstMatch(lead.group(0)!)!;
  final sec = double.parse(m.group(2)!.trim());
  return sec >= 60 ? null : int.parse(m.group(1)!) * 60 + sec;
}

String _formatTag(double seconds) {
  final cs = seconds <= 0 ? 0 : (seconds * 100).round();
  final sec = (cs % 6000) / 100.0;
  return '[${(cs ~/ 6000).toString().padLeft(2, '0')}:${sec.toStringAsFixed(2).padLeft(5, '0')}]';
}

String retimeDesktopLine(String lrc, int lineIndex, double seconds) {
  if (!seconds.isFinite) return lrc;
  final lines = lrc.split('\n');
  if (lineIndex < 0 || lineIndex >= lines.length) return lrc;
  final lead = _kTag.firstMatch(lines[lineIndex]);
  if (lead == null || lead.start != 0) return lrc;
  lines[lineIndex] = _formatTag(seconds) + lines[lineIndex].substring(lead.end);
  return lines.join('\n');
}

String? _validateLrc(String text) {
  final leadAny = RegExp(r'^(?:\[[^\]\n]*\])+');
  final tagAny = RegExp(r'\[[^\]\n]*\]');
  final meta = RegExp(r'^\[[A-Za-z#]+:');
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final lead = leadAny.firstMatch(lines[i]);
    if (lead == null) continue;
    for (final tag in tagAny.allMatches(lead.group(0)!)) {
      final s = tag.group(0)!;
      if (meta.hasMatch(s)) continue;
      final m = _kTag.firstMatch(s);
      if (m == null ||
          m.group(0) != s ||
          double.parse(m.group(2)!.trim()) >= 60) {
        return '第 ${i + 1} 行时间标签无效：$s';
      }
    }
  }
  return null;
}

Future<String?> editDesktopLrc(
  BuildContext context, {
  required String initialText,
  required Future<double> Function() readPosition,
  required Future<void> Function(double) seek,
  required Future<void> Function() togglePlay,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _LrcEditor(
        initialText: initialText,
        readPosition: readPosition,
        seek: seek,
        togglePlay: togglePlay),
  );
}

class _LrcEditor extends StatefulWidget {
  const _LrcEditor(
      {required this.initialText,
      required this.readPosition,
      required this.seek,
      required this.togglePlay});
  final String initialText;
  final Future<double> Function() readPosition;
  final Future<void> Function(double) seek;
  final Future<void> Function() togglePlay;
  @override
  State<_LrcEditor> createState() => _LrcEditorState();
}

class _LrcEditorState extends State<_LrcEditor> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialText);
  final _scroll = ScrollController();
  List<int> _entries = const [];
  int _selected = 0;
  bool _busy = false;
  String? _undoText;
  int _undoSel = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _refresh() {
    final lines = _ctrl.text.split('\n');
    final times = <double>{};
    _entries = [];
    for (var i = 0; i < lines.length; i++) {
      final at = _lineSeconds(lines[i]);
      if (at != null && times.add(at)) _entries.add(i);
    }
    _selected = _entries.isEmpty ? -1 : _selected.clamp(0, _entries.length - 1);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  Future<void> _guard(Future<void> Function() action, String fail) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      _snack(fail);
    }
    if (mounted) setState(() => _busy = false);
  }

  void _setText(String text) {
    final offset = _ctrl.selection.baseOffset.clamp(0, text.length);
    _ctrl.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: offset));
    setState(_refresh);
  }

  Future<void> _stamp() async {
    if (_busy || _selected < 0) return;
    setState(() => _busy = true);
    try {
      final pos = await widget.readPosition();
      if (!mounted) return;
      if (!pos.isFinite || pos < 0 || pos >= 6000) {
        _snack('当前播放位置无效，无法打点');
        return;
      }
      final lines = _ctrl.text.split('\n');
      final oldTime = _lineSeconds(lines[_entries[_selected]]);
      if (oldTime == null) {
        _snack('该句缺少有效时间标签');
        return;
      }
      final times = lines.map(_lineSeconds).toList();
      var text = _ctrl.text;
      for (var i = 0; i < lines.length; i++) {
        final t = times[i];
        if (t != null && t == oldTime) text = retimeDesktopLine(text, i, pos);
      }
      _undoText = _ctrl.text;
      _undoSel = _selected;
      _setText(text);
      setState(() => _selected = (_selected + 1).clamp(0, _entries.length - 1));
      if (_scroll.hasClients) {
        _scroll.jumpTo((_selected * 64.0 - 70)
            .clamp(0.0, _scroll.position.maxScrollExtent));
      }
    } catch (_) {
      _snack('读取播放位置失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _undo() {
    final text = _undoText;
    if (text == null) return;
    _undoText = null;
    _setText(text);
    setState(() => _selected =
        _entries.isEmpty ? -1 : _undoSel.clamp(0, _entries.length - 1));
  }

  void _apply() {
    final error = _validateLrc(_ctrl.text) ??
        (_entries.isEmpty ? '请先输入有效的 LRC 歌词' : null);
    if (error != null) {
      _snack(error);
      return;
    }
    Navigator.of(context).pop(_ctrl.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.of(context).size;
    final wide = size.width >= 760;
    final panelH = (size.height * 0.42).clamp(160.0, 340.0);
    final lines = _ctrl.text.split('\n');
    final editor = TextField(
      controller: _ctrl,
      readOnly: _busy,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: const TextStyle(fontFamily: 'Consolas', fontSize: 13, height: 1.4),
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
        hintText: '粘贴或编辑 LRC 文本…',
        contentPadding: EdgeInsets.all(10),
      ),
      onChanged: (_) {
        _undoText = null;
        setState(_refresh);
      },
    );
    final list = Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: _entries.isEmpty
          ? const Center(
              child: Padding(
                  padding: EdgeInsets.all(12), child: Text('未找到带时间戳的歌词行')))
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 4),
              controller: _scroll,
              itemExtent: 64,
              itemCount: _entries.length,
              itemBuilder: (context, index) {
                final line = lines[_entries[index]];
                final time = _lineSeconds(line) ?? 0;
                final text =
                    line.replaceAll(_kLead, '').replaceAll(_kWord, '').trim();
                return ListTile(
                  dense: true,
                  selected: index == _selected,
                  selectedTileColor: theme.colorScheme.primaryContainer,
                  title: Text(text.isEmpty ? '间奏' : text,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle:
                      Text(_formatTag(time), style: theme.textTheme.bodySmall),
                  onTap: () {
                    setState(() => _selected = index);
                    _guard(() => widget.seek(time), '跳转播放失败');
                  },
                );
              },
            ),
    );
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('桌面歌词逐句校准', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text('点选句子跳播，打点时同步调整原文与同时间译文。应用后可另存 LRC。',
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                if (wide)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        flex: 5,
                        child: SizedBox(height: panelH, child: editor)),
                    const SizedBox(width: 12),
                    Expanded(
                        flex: 4, child: SizedBox(height: panelH, child: list)),
                  ])
                else ...[
                  SizedBox(height: panelH * 0.7, child: editor),
                  const SizedBox(height: 8),
                  SizedBox(height: panelH, child: list),
                ],
                const SizedBox(height: 12),
                Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _busy
                            ? null
                            : () => _guard(widget.togglePlay, '播放/暂停失败'),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('播放/暂停'),
                      ),
                      FilledButton.icon(
                        onPressed: _busy || _selected < 0 ? null : _stamp,
                        icon: const Icon(Icons.timer),
                        label: const Text('打点并下一句'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || _undoText == null ? null : _undo,
                        icon: const Icon(Icons.undo),
                        label: const Text('撤销'),
                      ),
                      if (_entries.isNotEmpty)
                        Text('第 ${_selected + 1}/${_entries.length} 句',
                            style: theme.textTheme.bodySmall),
                    ]),
                const SizedBox(height: 8),
                Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: _busy ? null : _apply,
                          child: const Text('应用')),
                    ]),
              ]),
        ),
      ),
    );
  }
}
