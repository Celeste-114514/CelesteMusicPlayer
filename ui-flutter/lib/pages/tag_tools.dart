part of 'tag_editor_page.dart';

const templates = [
  '%track% - %title%',
  '%track% - %artist% - %title%',
  '%artist% - %album% - %track% - %title%'
];

class _Tools {
  String? tab;
  String start = '1',
      template = templates.first,
      field = 'title',
      find = '',
      replacement = '',
      source = 'MusicBrainz',
      provider = 'LRClib',
      title = '',
      artist = '',
      album = '',
      note = '';
  int templateVersion = 0, digits = 2;
  bool total = false, reset = false, overwrite = false;
  Map search = {}, detail = {}, batch = {};
  int pollVersion = 0, selectionVersion = 0;
  List<String> selection = [];
  Timer? timer;
  void dispose() => timer?.cancel();
}

extension _Workbench on _TagEditorPageState {
  Widget line(List<Widget> children) => Wrap(
      spacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children);
  Widget input(String label, String value, ValueChanged<String> change,
          [double width = 155]) =>
      SizedBox(
          width: width,
          child: TextFormField(
              key: ValueKey(label),
              initialValue: value,
              decoration: InputDecoration(labelText: label, isDense: true),
              onChanged: (v) => redraw(() => change(v))));
  Widget choice(Map<String, String> labels, String current,
          ValueChanged<String> change) =>
      DropdownButton<String>(
          value: current,
          items: [
            for (final e in labels.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value))
          ],
          onChanged: (v) => redraw(() => change(v!)));
  Widget toggle(String label, bool value, VoidCallback change) => FilterChip(
      label: Text(label),
      selected: value,
      onSelected: model.busy ? null : (_) => redraw(change));
  Widget action(String label, Future<void> Function() fn) => FilledButton.tonal(
      onPressed: model.editable ? () => execute(fn) : null, child: Text(label));

  void fill() {
    tools.selection = model.selected.toList();
    tools.selectionVersion++;
    final id = model.selected.firstOrNull;
    tools.title = id == null ? '' : model.value(id, 'title');
    tools.artist = id == null ? '' : model.value(id, 'artist');
    tools.album = id == null ? '' : model.value(id, 'album');
    tools.search = {};
    tools.detail = {};
    tools.note = '';
  }

  Widget toolbar() => line([
        for (final name in ['自动编号', '模板互转', '在线匹配', '歌词搜索'])
          toggle(name, tools.tab == name, () {
            tools.tab = tools.tab == name ? null : name;
            fill();
          }),
        if (model.drafts.isEmpty)
          TextButton(
              onPressed: () => redraw(() => compare = !compare),
              child: const Text('变更对比'))
      ]);
  Widget comparison() => line([
        TextButton.icon(
            onPressed: () => redraw(() => compare = !compare),
            icon: Icon(compare ? Icons.expand_more : Icons.expand_less),
            label: Text(
                '${model.drafts.values.fold<int>(0, (n, v) => n + v.length)} 项待写变更')),
        if (compare) ...[
          FilledButton(
              onPressed: model.busy || model.drafts.isEmpty
                  ? null
                  : () => run(model.save),
              child: const Text('全部写入 (Ctrl+S)')),
          TextButton(
              onPressed: model.busy ? null : model.undo,
              child: const Text('全部放弃')),
          if (model.drafts.isNotEmpty) const Text('文件名   /   字段   /   原值 → 新值')
        ]
      ]);
  Widget changes() {
    final entries = [
      for (final d in model.drafts.entries)
        for (final k in d.value.keys) (d.key, k)
    ];
    return ListView.builder(
        itemCount: entries.length,
        itemBuilder: (c, i) {
          final (id, key) = entries[i];
          final colors = Theme.of(c).colorScheme;
          Widget item(String value, [TextStyle? style]) => Expanded(
              child: Tooltip(
                  message: value,
                  child: Text(value.isEmpty ? '（空）' : value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: style)));
          return Row(children: [
            item(model.value(id, 'file')),
            item(tagFields[key]!),
            item(
                (model.tags[id]?[key] ?? '').toString(),
                TextStyle(
                    color: colors.outline,
                    decoration: TextDecoration.lineThrough)),
            const Icon(Icons.arrow_forward, size: 16),
            item(model.value(id, key),
                TextStyle(color: colors.primary, fontWeight: FontWeight.bold)),
            TextButton(
                onPressed: model.busy ? null : () => model.revert(id, key),
                child: const Text('撤销此项'))
          ]);
        });
  }

  Widget panel() {
    final t = tools;
    switch (t.tab) {
      case '自动编号':
        return line([
          input('起始编号', t.start, (v) => t.start = v, 90),
          choice({'1': '1', '2': '01', '3': '001'}, t.digits.toString(),
              (v) => t.digits = int.parse(v)),
          toggle('写入总轨数', t.total, () => t.total = !t.total),
          toggle('按碟号重置', t.reset, () => t.reset = !t.reset),
          FilledButton(
              onPressed: !model.editable
                  ? null
                  : () {
                      final n = int.tryParse(t.start);
                      if (n == null || n < 1) {
                        redraw(() => error = '请输入正整数');
                        return;
                      }
                      compare = true;
                      error = null;
                      model.number(n, t.digits, t.total, t.reset);
                    },
              child: Text(
                  '应用到选中曲目（进草稿） · ${model.visible.where(model.selected.contains).length} 首可见曲目'))
        ]);
      case '模板互转':
        return conversions();
      default:
        return online(t.tab == '歌词搜索');
    }
  }

  Widget conversions() {
    final t = tools;
    final ids = model.selected.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      line([
        KeyedSubtree(
            key: ValueKey(t.templateVersion),
            child: input('文件名模板', t.template, (v) => t.template = v, 360)),
        action('执行重命名', () => model.rename(t.template)),
        for (final pattern in templates)
          ActionChip(
              label: Text(pattern),
              onPressed: () => redraw(() {
                    t.template = pattern;
                    t.templateVersion++;
                  }))
      ]),
      SizedBox(
          height: ids.length == 1 ? 26 : 60,
          child: ListView.builder(
              itemCount: ids.length,
              itemBuilder: (c, i) => Text(
                  '${model.value(ids[i], "file")} → ${model.filename(ids[i], t.template)}'))),
      line([
        choice({
          for (final k in [
            'title',
            'artist',
            'album',
            'albumArtist',
            'genre',
            'composer',
            'comment',
            'lyrics',
            'bpm',
            'year',
            'track',
            'disc'
          ])
            k: tagFields[k]!
        }, t.field, (v) => t.field = v),
        input('查找', t.find, (v) => t.find = v),
        input('替换为', t.replacement, (v) => t.replacement = v),
        toggle('提取时覆盖已有值', t.overwrite, () => t.overwrite = !t.overwrite)
      ]),
      line([
        const Text('基于原值生成草稿'),
        for (final op in {
          'fromFilename': '从文件名提取',
          'upper': '大写',
          'lower': '小写',
          'titleCase': '首字母大写',
          'replace': '查找替换',
          'trim': '去首尾空白',
          'clear': '清空字段',
          'clearAll': '清空全部标签'
        }.entries)
          action(op.value, () async {
            final trim = op.key == 'trim';
            if (op.key == 'replace' && t.find.isEmpty)
              throw StateError('请填写查找内容');
            await model.transform({
              'mode': trim ? 'replace' : op.key,
              'field': t.field,
              'find': trim ? r'^\s+|\s+$' : t.find,
              'replacement': trim ? '' : t.replacement,
              'regex': trim,
              'overwrite': t.overwrite
            });
            compare = true;
          })
      ])
    ]);
  }

  Future<void> poll() async {
    final t = tools;
    final version = ++t.pollVersion;
    t.timer?.cancel();
    try {
      final status = await model.request('lyricBatchStatus');
      if (!mounted || version != t.pollVersion) return;
      redraw(() => t.batch = status);
      if (status['running'] == true)
        t.timer = Timer(const Duration(milliseconds: 750), poll);
    } catch (e) {
      if (mounted && version == t.pollVersion)
        redraw(() => error = '进度查询失败 $e');
    }
  }

  Widget batchControls() {
    final t = tools, b = t.batch;
    final running = b['running'] == true;
    final p = b['progress'] as Map? ?? {};
    final s = b['summary'] as Map? ?? p;
    final total = p['total'] ?? s['total'] ?? 0, done = p['done'] ?? 0;
    return line([
      if (!running)
        action('批量下载歌词', () async {
          await model.request('lyricBatchStart', {
            'ids': model.selected.toList(),
            'source': t.provider,
            'translation': false,
            'skipExisting': true,
            'location': 'songFolder'
          });
          if (mounted) {
            t.batch = {'running': true};
            await poll();
          }
        })
      else
        TextButton(
            onPressed: model.busy
                ? null
                : () => execute(() async {
                      await model.request('lyricBatchStop');
                      if (mounted) await poll();
                    }),
            child: const Text('停止')),
      if (b.isNotEmpty) ...[
        SizedBox(
            width: 150,
            child:
                LinearProgressIndicator(value: total > 0 ? done / total : 0)),
        Text(
            '${running ? p["status"] ?? "下载中" : s["canceled"] == true ? "已停止" : "已结束"} $done/$total · 成功 ${s["saved"] ?? 0} · 跳过 ${s["skipped"] ?? 0} · 失败 ${(s["failed"] ?? 0) + (s["noMatch"] ?? 0) + (s["noLyric"] ?? 0)} ${b["error"] ?? ""}'),
        TextButton(onPressed: poll, child: const Text('更新进度'))
      ]
    ]);
  }

  String description(Map c) => [
        c['title'],
        c['artist'],
        c['album'],
        c['year'],
        if (c['trackCount'] != null) '${c["trackCount"]} 首',
        c['durationText'] ?? c['duration'],
        c['source']
      ].where((v) => v != null && v != '' && v != 0).join(' · ');
  Widget online(bool lyric) {
    final t = tools;
    final list = t.search['candidates'] as List? ?? [];
    final d = t.detail;
    final candidate = d['candidate'] as Map? ?? {};
    final args = {
      'searchId': t.search['searchId'],
      'index': d['index'],
      'ids': model.selected.toList()
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      line([
        if (lyric)
          choice({'LRClib': 'LRClib', 'QQ': 'QQ'}, t.provider,
              (v) => t.provider = v)
        else
          choice({'MusicBrainz': 'MusicBrainz', 'iTunes': 'iTunes'}, t.source,
              (v) => t.source = v),
        input('搜索标题', t.title, (v) => t.title = v),
        input('搜索艺人', t.artist, (v) => t.artist = v),
        if (!lyric) input('搜索专辑', t.album, (v) => t.album = v),
        action(lyric ? '搜索歌词' : '搜索发行版', () async {
          t.detail = {};
          t.search = {};
          t.note = '';
          t.search =
              await model.request(lyric ? 'searchLyrics' : 'searchOnline', {
            'source': lyric ? t.provider : t.source,
            'title': t.title,
            'artist': t.artist,
            'album': t.album
          });
          t.note = t.search['note'] ?? '';
        }),
        if (t.search.isNotEmpty && list.isEmpty) const Text('没有匹配结果'),
        Text(t.note)
      ]),
      if (lyric) batchControls(),
      if (list.isNotEmpty)
        SizedBox(
            height: 148,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final hit = list[i] as Map;
                        final url = hit['coverUrl']?.toString() ?? '';
                        return Material(
                            child: ListTile(
                                dense: true,
                                selected: d['index'] == hit['index'],
                                leading: !lyric && url.startsWith('https://')
                                    ? Image.network(url,
                                        width: 42,
                                        errorBuilder: (_, e, s) =>
                                            const Icon(Icons.album))
                                    : Icon(lyric ? Icons.lyrics : Icons.album),
                                title: Text(description(hit)),
                                onTap: model.busy
                                    ? null
                                    : () => execute(() async {
                                          t.detail = {};
                                          t.note = '';
                                          final data = await model.request(
                                              lyric
                                                  ? 'lyricPreview'
                                                  : 'onlineDetail',
                                              {
                                                'searchId':
                                                    t.search['searchId'],
                                                'index': hit['index'],
                                                'title': t.title,
                                                'translation': false
                                              });
                                          t.detail = {
                                            ...data,
                                            'index': hit['index']
                                          };
                                        })));
                      })),
              if (d.isNotEmpty)
                Expanded(
                    child: Column(children: [
                  if (lyric) ...[
                    if (model.selected.length == 1)
                      action('保存歌词', () async {
                        final data = await model.request('lyricSave', {
                          ...args,
                          'translation': false,
                          'location': 'songFolder',
                          'target': 'Sidecar'
                        });
                        final result = (data['results'] as List).single;
                        if (result['ok'] != true)
                          throw StateError(result['error'] ?? '保存失败');
                        t.note = '已保存到歌曲目录';
                      })
                    else
                      const Text('请选择一首歌保存歌词'),
                    Expanded(
                        child: SingleChildScrollView(
                            child: SelectableText(d['text'] ?? '')))
                  ] else ...[
                    line([
                      action('应用标签到草稿', () async {
                        for (final id in model.selected) {
                          for (final k in [
                            'title',
                            'artist',
                            'album',
                            'albumArtist',
                            'year',
                            'genre',
                            'track',
                            'trackCount',
                            'disc',
                            'discCount'
                          ]) {
                            final v = candidate[k]?.toString() ?? '';
                            if (v.trim().isNotEmpty && v != '0')
                              model.stage(id, k, v);
                          }
                        }
                        compare = true;
                      }),
                      action('应用在线封面', () async {
                        await model.request('coverOnline', args);
                        model.client.clearCoverCache(model.selected);
                        await model.readSelected();
                        t.note = '已写入封面';
                      })
                    ]),
                    Expanded(
                        child: SingleChildScrollView(
                            child: Row(children: [
                      if ((d['cover'] ?? '') != '')
                        SizedBox(
                            width: 90,
                            height: 90,
                            child: FittedBox(
                                child: _EmbeddedCover(data: d['cover']))),
                      Expanded(
                          child: Text([
                        description(candidate),
                        candidate['genre'],
                        if (candidate['track'] != null)
                          '轨道 ${candidate["track"]}'
                      ].whereType<String>().join(' · ')))
                    ])))
                  ]
                ]))
            ]))
    ]);
  }
}
