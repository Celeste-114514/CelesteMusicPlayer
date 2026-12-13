import 'package:flutter/foundation.dart';
import '../bridge/pipe_client.dart';

const tagFields = <String, String>{
  'title': '标题 (Title)',
  'artist': '艺术家 (Artist)',
  'album': '专辑 (Album)',
  'albumArtist': '专辑艺术家 (AlbumArtist)',
  'year': '年份 (Year)',
  'track': '轨道号 (Track)',
  'disc': '碟号 (Disc)',
  'genre': '流派 (Genre)',
  'composer': '作曲家 (Composer)',
  'comment': '注释 (Comment)',
  'lyrics': '歌词 (Lyrics)',
  'trackCount': '总轨道数',
  'discCount': '总碟数',
  'bpm': 'BPM',
  'syncedLyrics': '同步歌词',
};

/// Null is the mixed-value sentinel. Only explicit edits enter drafts.
class TagEditorModel extends ChangeNotifier {
  TagEditorModel(this.client);
  final CelestePipeClient client;
  final rows = <String, Map<String, dynamic>>{};
  final tags = <String, Map<String, dynamic>>{};
  final drafts = <String, Map<String, String>>{};
  final selected = <String>{};
  String query = '', sortField = 'file';
  String? anchor;
  bool ascending = true, busy = false;
  int revision = 0;
  bool _disposed = false;
  void changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<Map<String, dynamic>> request(String operation,
      [Map<String, dynamic> args = const {}]) async {
    final reply =
        await client.sendCommand('tags', {'operation': operation, ...args});
    if (reply['ok'] != true)
      throw StateError((reply['error'] ?? '标签操作失败').toString());
    return Map<String, dynamic>.from(reply['data'] as Map? ?? {});
  }

  List<String> get visible {
    final q = query.toLowerCase();
    final ids = rows.keys
        .where((id) => ['title', 'artist', 'album', 'file']
            .any((k) => value(id, k).toLowerCase().contains(q)))
        .toList();
    ids.sort((a, b) {
      final va = value(a, sortField), vb = value(b, sortField);
      var n = ['year', 'track', 'disc'].contains(sortField)
          ? (int.tryParse(va) ?? 0).compareTo(int.tryParse(vb) ?? 0)
          : va.toLowerCase().compareTo(vb.toLowerCase());
      if (n == 0) n = a.compareTo(b);
      return ascending ? n : -n;
    });
    return ids;
  }

  String value(String id, String key) => key == 'dirty'
      ? (drafts.containsKey(id) ? '1' : '0')
      : (drafts[id]?[key] ?? tags[id]?[key] ?? rows[id]?[key] ?? '').toString();
  String? common(String key) {
    if (selected.isEmpty) return '';
    final first = value(selected.first, key);
    return selected.every((id) => value(id, key) == first) ? first : null;
  }

  bool get editable =>
      !busy &&
      selected.isNotEmpty &&
      selected.every((id) => tags[id]?['ok'] == true);
  bool dirtyField(String key) =>
      selected.any((id) => drafts[id]?.containsKey(key) ?? false);
  void edit(String key, String text) {
    if (!editable ||
        !tagFields.containsKey(key) ||
        key == 'syncedLyrics' ||
        text == '<保留>' ||
        text == '<keep>') return;
    for (final id in selected) {
      final original = (tags[id]?[key] ?? '').toString();
      if (text == original) {
        drafts[id]?.remove(key);
        if (drafts[id]?.isEmpty ?? false) drafts.remove(id);
      } else {
        (drafts[id] ??= {})[key] = text;
      }
    }
    changed();
  }

  void filter(String text) {
    query = text;
    changed();
  }

  void sort(String key) {
    if (sortField == key) {
      ascending = !ascending;
    } else {
      sortField = key;
      ascending = true;
    }
    changed();
  }

  Future<void> load(List<String> ids) async {
    busy = true;
    changed();
    try {
      final data = await request('list', {'scopeIds': ids, 'all': true});
      for (final raw in data['rows'] as List? ?? []) {
        final row = Map<String, dynamic>.from(raw);
        rows[row['id'].toString()] = row;
      }
      selected
        ..clear()
        ..addAll(ids.where(rows.containsKey));
      await readSelected();
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }

  Future<void> readSelected() async {
    final ids = selected.toList();
    for (var i = 0; i < ids.length; i += 60) {
      final data = await request(
          'read', {'ids': ids.skip(i).take(60).toList(), 'cover': i == 0});
      for (final raw in data['tracks'] as List? ?? []) {
        final row = Map<String, dynamic>.from(raw);
        tags[row['id'].toString()] = row;
        if (row['ok'] != true)
          throw StateError((row['error'] ?? '无法读取标签').toString());
      }
    }
  }

  Future<void> select(String id,
      {bool ctrl = false, bool shift = false, bool toggle = false}) async {
    if (busy) return;
    final ids = visible;
    if (shift && anchor != null && ids.contains(anchor) && ids.contains(id)) {
      final a = ids.indexOf(anchor!), b = ids.indexOf(id);
      if (!ctrl) selected.clear();
      selected.addAll(ids.sublist(a < b ? a : b, (a > b ? a : b) + 1));
    } else if (ctrl || toggle) {
      if (!selected.remove(id)) selected.add(id);
      anchor = id;
    } else {
      selected
        ..clear()
        ..add(id);
      anchor = id;
    }
    busy = true;
    revision++;
    changed();
    try {
      await readSelected();
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }

  Future<void> selectAll({bool invert = false}) async {
    if (busy) return;
    final ids = visible;
    if (invert) {
      for (final id in ids) {
        if (!selected.remove(id)) selected.add(id);
      }
    } else {
      selected
        ..clear()
        ..addAll(ids);
    }
    busy = true;
    changed();
    try {
      await readSelected();
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }

  void undo() {
    if (busy) return;
    drafts.clear();
    revision++;
    changed();
  }

  Future<void> refresh() async {
    if (busy) return;
    busy = true;
    changed();
    try {
      await readSelected();
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }

  Future<void> addPaths(List<String> paths) async {
    if (busy) return;
    busy = true;
    changed();
    try {
      final data = await request('addPaths', {'paths': paths});
      for (final raw in data['rows'] as List? ?? []) {
        final row = Map<String, dynamic>.from(raw);
        rows[row['id'].toString()] = row;
      }
      selected
        ..clear()
        ..addAll((data['ids'] as List? ?? []).map((id) => id.toString()));
      await readSelected();
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }

  Future<void> save() async {
    if (busy || drafts.isEmpty) return;
    busy = true;
    changed();
    try {
      final ids = drafts.keys.toList();
      for (var i = 0; i < ids.length; i += 2000) {
        final batch = ids.skip(i).take(2000).toList();
        final result = await request('write', {
          'rows': [
            for (final id in batch)
              {'id': id, 'fields': Map<String, String>.from(drafts[id]!)}
          ]
        });
        final successes = <String>{};
        final errors = <String>[];
        for (final raw in result['results'] as List? ?? []) {
          final r = Map<String, dynamic>.from(raw), id = raw['id'].toString();
          if (!batch.contains(id) || successes.contains(id)) continue;
          if (r['ok'] == true) {
            successes.add(id);
            tags[id]?.addAll(drafts[id]!);
            rows[id]?.addAll(drafts[id]!);
            drafts.remove(id);
          } else {
            errors.add((r['error'] ?? '保存失败').toString());
          }
        }
        if (successes.length != batch.length)
          throw StateError(errors.isEmpty ? '部分曲目未返回保存结果' : errors.join('；'));
      }
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }

  Future<void> cover(String operation, {String? path}) async {
    if (!editable) return;
    if (selected.length > 2000) throw StateError('每次最多处理 2000 个文件');
    busy = true;
    changed();
    try {
      await request(operation,
          {'ids': selected.toList(), if (path != null) 'path': path});
      client.clearCoverCache(selected);
      await readSelected();
    } finally {
      busy = false;
      revision++;
      changed();
    }
  }
}
