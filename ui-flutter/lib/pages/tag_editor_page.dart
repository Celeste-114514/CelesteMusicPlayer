import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../models/tag_editor_model.dart';

part 'tag_tools.dart';

class TagEditorPage extends StatefulWidget {
  const TagEditorPage(
      {super.key,
      required this.client,
      this.initialTracks = const [],
      this.onBack});
  final CelestePipeClient client;
  final List<TrackItem> initialTracks;
  final VoidCallback? onBack;
  @override
  State<TagEditorPage> createState() => _TagEditorPageState();
}

class _TagEditorPageState extends State<TagEditorPage> {
  late final model = TagEditorModel(widget.client);
  final fields = {
    for (final key in tagFields.keys) key: TextEditingController()
  };
  final paths = TextEditingController(), coverPath = TextEditingController();
  final titleFocus = FocusNode();
  bool showPaths = false, showCoverPath = false, lyrics = false, extras = false;
  String? error;
  int revision = -1;
  final tools = _Tools();
  bool compare = false;
  void redraw(VoidCallback fn) => setState(fn);
  Future<void> execute(Future<void> Function() action) async {
    if (model.busy) return;
    model.busy = true;
    model.changed();
    try {
      await run(action);
    } finally {
      model.busy = false;
      model.syncFields();
    }
  }

  @override
  void initState() {
    super.initState();
    model.addListener(update);
    unawaited(
        run(() => model.load(widget.initialTracks.map((t) => t.id).toList())));
  }

  void update() {
    if (!mounted) return;
    if (!model.busy &&
        (tools.tab == '在线匹配' || tools.tab == '歌词搜索') &&
        !listEquals(tools.selection, model.selected.toList())) fill();
    if (revision != model.revision) {
      revision = model.revision;
      for (final k in fields.keys) {
        fields[k]!.text = model.common(k) ?? '';
      }
    }
    setState(() {});
  }

  Future<void> run(Future<void> Function() action) async {
    if (mounted) setState(() => error = null);
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  void dispose() {
    tools.dispose();
    model.removeListener(update);
    model.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    paths.dispose();
    coverPath.dispose();
    titleFocus.dispose();
    super.dispose();
  }

  Widget field(String key, {int lines = 1}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
          key: ValueKey('tag-$key'),
          controller: fields[key],
          focusNode: key == 'title' ? titleFocus : null,
          enabled: model.editable,
          readOnly: key == 'syncedLyrics',
          maxLines: lines,
          decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              labelText: tagFields[key],
              hintText: model.common(key) == null ? '<保留>' : null,
              suffixIcon: model.dirtyField(key)
                  ? const Tooltip(
                      message: '已修改', child: Icon(Icons.edit, size: 14))
                  : null),
          onChanged: (v) => model.edit(key, v)));
  @override
  Widget build(BuildContext context) {
    final ids = model.visible;
    final cover = model.selected.isEmpty
        ? ''
        : (model.tags[model.selected.first]?['cover'] ?? '').toString();
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
              run(model.save)
        },
        child: Focus(
            autofocus: true,
            child: Material(
                child: Column(children: [
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          if (widget.onBack != null)
                            IconButton(
                                onPressed: model.drafts.isEmpty && !model.busy
                                    ? widget.onBack
                                    : null,
                                tooltip:
                                    model.drafts.isEmpty ? '返回' : '请保存或撤销后返回',
                                icon: const Icon(Icons.arrow_back)),
                          const Text('标签编辑',
                              style: TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.bold)),
                          const Spacer(),
                          Text(
                              '已选 ${model.selected.length} / 共 ${model.rows.length} 首')
                        ]),
                        Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                  onPressed: model.busy
                                      ? null
                                      : () => setState(
                                          () => showPaths = !showPaths),
                                  icon: const Icon(Icons.folder_open),
                                  label: const Text('添加文件夹/文件')),
                              FilledButton.icon(
                                  onPressed: model.busy || model.drafts.isEmpty
                                      ? null
                                      : () => run(model.save),
                                  icon: const Icon(Icons.save),
                                  label: Text(
                                      '保存 (Ctrl+S) · ${model.drafts.length}')),
                              TextButton(
                                  onPressed: model.busy ? null : model.undo,
                                  child: const Text('撤销未保存更改')),
                              TextButton(
                                  onPressed: model.busy
                                      ? null
                                      : () => run(model.refresh),
                                  child: const Text('刷新')),
                              SizedBox(
                                  width: 220,
                                  child: TextField(
                                      key: const ValueKey('tag-search'),
                                      decoration: const InputDecoration(
                                          isDense: true,
                                          hintText: '搜索标题 / 艺术家 / 专辑 / 文件名',
                                          prefixIcon: Icon(Icons.search)),
                                      onChanged: model.filter)),
                            ]),
                        if (showPaths)
                          Row(children: [
                            Expanded(
                                child: TextField(
                                    key: const ValueKey('tag-paths'),
                                    controller: paths,
                                    decoration: const InputDecoration(
                                        labelText: '绝对路径，每行一个文件或文件夹'),
                                    maxLines: 2)),
                            TextButton(
                                onPressed: model.busy
                                    ? null
                                    : () => run(() => model.addPaths(paths.text
                                        .split(RegExp(r'[\r\n]+'))
                                        .map((p) => p.trim())
                                        .where((p) => p.isNotEmpty)
                                        .toList())),
                                child: const Text('载入路径'))
                          ]),
                        if (error != null)
                          SelectableText(error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        if (model.busy) const LinearProgressIndicator(),
                      ])),
              toolbar(),
              if (tools.tab != null)
                Flexible(
                    flex: 3,
                    child: SingleChildScrollView(
                        key: ValueKey((tools.tab, tools.selectionVersion)),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: panel())),
              Expanded(
                  flex: 5,
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                            width: 320,
                            child: Card(
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(children: [
                                      for (final key in [
                                        'title',
                                        'artist',
                                        'album',
                                        'albumArtist'
                                      ])
                                        field(key),
                                      Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            for (final key in [
                                              'year',
                                              'track',
                                              'disc'
                                            ])
                                              Expanded(
                                                  child: Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                              right: 4),
                                                      child: field(key)))
                                          ]),
                                      for (final key in [
                                        'genre',
                                        'composer',
                                        'comment'
                                      ])
                                        field(key,
                                            lines: key == 'comment' ? 2 : 1),
                                      TextButton(
                                          onPressed: () =>
                                              setState(() => lyrics = !lyrics),
                                          child:
                                              Text(lyrics ? '收起歌词' : '展开歌词')),
                                      if (lyrics) field('lyrics', lines: 6),
                                      TextButton(
                                          onPressed: () =>
                                              setState(() => extras = !extras),
                                          child: const Text('更多真实标签字段')),
                                      if (extras)
                                        for (final key in [
                                          'trackCount',
                                          'discCount',
                                          'bpm',
                                          'syncedLyrics'
                                        ])
                                          field(key,
                                              lines: key == 'syncedLyrics'
                                                  ? 4
                                                  : 1),
                                      _EmbeddedCover(data: cover),
                                      if (model.selected.length > 1)
                                        const Text('显示首个选中曲目的内嵌封面'),
                                      Wrap(children: [
                                        TextButton(
                                            onPressed: model.editable
                                                ? () => setState(() =>
                                                    showCoverPath =
                                                        !showCoverPath)
                                                : null,
                                            child: const Text('替换本地封面')),
                                        TextButton(
                                            onPressed: model.editable
                                                ? () => run(() =>
                                                    model.cover('coverDelete'))
                                                : null,
                                            child: const Text('移除封面')),
                                        TextButton(
                                            onPressed: model.busy
                                                ? null
                                                : () => run(model.refresh),
                                            child: const Text('刷新封面'))
                                      ]),
                                      if (showCoverPath)
                                        Column(children: [
                                          TextField(
                                              controller: coverPath,
                                              decoration: const InputDecoration(
                                                  labelText: '本地图片绝对路径')),
                                          TextButton(
                                              onPressed: model.editable
                                                  ? () => run(() => model.cover(
                                                      'coverSet',
                                                      path: coverPath.text
                                                          .trim()))
                                                  : null,
                                              child: const Text('写入封面'))
                                        ]),
                                    ])))),
                        Expanded(
                            child: Card(
                                child: Column(children: [
                          Row(children: [
                            TextButton(
                                onPressed: model.busy
                                    ? null
                                    : () => run(() => model.selectAll()),
                                child: const Text('全选')),
                            TextButton(
                                onPressed: model.busy
                                    ? null
                                    : () => run(
                                        () => model.selectAll(invert: true)),
                                child: const Text('反选')),
                            if (model.rows.isEmpty) const Text('添加独立文件夹或文件开始编辑')
                          ]),
                          Expanded(
                              child: LayoutBuilder(
                                  builder: (context, box) =>
                                      SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: SizedBox(
                                              width: 1510,
                                              child: Column(children: [
                                                SizedBox(
                                                    height: 38,
                                                    child: Row(children: [
                                                      SizedBox(
                                                          width: 44,
                                                          child: Checkbox(
                                                              value: ids
                                                                      .isNotEmpty &&
                                                                  ids.every(model
                                                                      .selected
                                                                      .contains),
                                                              onChanged: model
                                                                      .busy
                                                                  ? null
                                                                  : (_) => run(() =>
                                                                      model.selectAll(
                                                                          invert: ids.every(model
                                                                              .selected
                                                                              .contains))))),
                                                      header('状态', 'dirty', 44),
                                                      header(
                                                          '文件名', 'file', 210),
                                                      header(
                                                          '标题', 'title', 220),
                                                      header(
                                                          '艺术家', 'artist', 180),
                                                      header(
                                                          '专辑', 'album', 220),
                                                      header('轨道', 'track', 70),
                                                      header('年份', 'year', 80),
                                                      header(
                                                          '流派', 'genre', 130),
                                                      header(
                                                          '格式', 'format', 100),
                                                      header(
                                                          '时长', 'duration', 110)
                                                    ])),
                                                Expanded(
                                                    child: ListView.builder(
                                                        itemExtent: 36,
                                                        itemCount: ids.length,
                                                        itemBuilder:
                                                            (context, i) {
                                                          final id = ids[i];
                                                          return GestureDetector(
                                                              key: ValueKey(
                                                                  'tag-row-$id'),
                                                              behavior: HitTestBehavior
                                                                  .opaque,
                                                              onTap: () => run(() => model.select(
                                                                  id,
                                                                  ctrl: HardwareKeyboard
                                                                      .instance
                                                                      .isControlPressed,
                                                                  shift: HardwareKeyboard
                                                                      .instance
                                                                      .isShiftPressed)),
                                                              onDoubleTap:
                                                                  () async {
                                                                await run(() =>
                                                                    model.select(
                                                                        id));
                                                                titleFocus
                                                                    .requestFocus();
                                                              },
                                                              child: ColoredBox(
                                                                  color: model
                                                                          .selected
                                                                          .contains(
                                                                              id)
                                                                      ? Theme.of(context)
                                                                          .colorScheme
                                                                          .secondaryContainer
                                                                      : Colors
                                                                          .transparent,
                                                                  child: Row(
                                                                      children: [
                                                                        SizedBox(
                                                                            width:
                                                                                44,
                                                                            child:
                                                                                Checkbox(value: model.selected.contains(id), onChanged: model.busy ? null : (_) => run(() => model.select(id, toggle: true)))),
                                                                        SizedBox(
                                                                            width:
                                                                                44,
                                                                            child: model.drafts.containsKey(id)
                                                                                ? const Icon(Icons.circle, size: 8)
                                                                                : null),
                                                                        cell(
                                                                            id,
                                                                            'file',
                                                                            210),
                                                                        cell(
                                                                            id,
                                                                            'title',
                                                                            220),
                                                                        cell(
                                                                            id,
                                                                            'artist',
                                                                            180),
                                                                        cell(
                                                                            id,
                                                                            'album',
                                                                            220),
                                                                        cell(
                                                                            id,
                                                                            'track',
                                                                            70),
                                                                        cell(
                                                                            id,
                                                                            'year',
                                                                            80),
                                                                        cell(
                                                                            id,
                                                                            'genre',
                                                                            130),
                                                                        cell(
                                                                            id,
                                                                            'format',
                                                                            100),
                                                                        cell(
                                                                            id,
                                                                            'duration',
                                                                            110),
                                                                      ])));
                                                        })),
                                              ]))))),
                        ]))),
                      ])),
              if (compare || model.drafts.isNotEmpty) comparison(),
              if (compare && model.drafts.isNotEmpty)
                Expanded(flex: 3, child: changes()),
            ]))));
  }

  Widget header(String label, String key, double width) => SizedBox(
      width: width,
      child: InkWell(
          onTap: () => model.sort(key),
          child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text(
                  '$label${model.sortField == key ? (model.ascending ? " ↑" : " ↓") : ""}',
                  maxLines: 1))));
  Widget cell(String id, String key, double width) => SizedBox(
      width: width,
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
              key == 'track' && model.value(id, 'trackCount').isNotEmpty
                  ? '${model.value(id, key)}/${model.value(id, "trackCount")}'
                  : model.value(id, key),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12))));
}

class _EmbeddedCover extends StatelessWidget {
  const _EmbeddedCover({required this.data});
  final String data;
  Future<String> dimensions(Uint8List bytes) async {
    final image = await decodeImageFromList(bytes);
    final text =
        '${image.width} × ${image.height} · ${(bytes.length / 1024).toStringAsFixed(1)} KB';
    image.dispose();
    return text;
  }

  @override
  Widget build(BuildContext context) {
    if (!data.startsWith('data:') || !data.contains(','))
      return const SizedBox(height: 200, child: Center(child: Text('无内嵌封面')));
    try {
      final bytes = base64Decode(data.split(',').last);
      return Column(children: [
        Image.memory(bytes,
            height: 250,
            width: 280,
            fit: BoxFit.contain,
            errorBuilder: (_, e, s) => const Text('封面无法解码')),
        FutureBuilder<String>(
            future: dimensions(bytes),
            builder: (c, s) => Text(s.data ?? '正在读取封面尺寸'))
      ]);
    } catch (_) {
      return const Text('封面无法解码');
    }
  }
}
