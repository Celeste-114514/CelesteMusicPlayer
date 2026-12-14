part of 'fluid_eq_workbench.dart';

class _OpraPanel extends StatefulWidget {
  final CelestePipeClient client;
  final void Function(String, _Json) send;
  final int applied;
  const _OpraPanel(this.client, this.send, this.applied);
  @override
  State<_OpraPanel> createState() => _OpraPanelState();
}

class _OpraPanelState extends State<_OpraPanel> {
  final query = TextEditingController();
  Timer? debounce;
  int revision = 0;
  bool loading = false;
  String? error, product;
  _Json catalog = {}, preview = {};
  List<_Json> products = [], presets = [];
  List<_Json> get favorites => audioRows(catalog['favorites']);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_OpraPanel old) {
    super.didUpdateWidget(old);
    if (widget.applied != old.applied) {
      run(() async {
        final info = await fetch('opraInit');
        return () => catalog = info;
      });
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    super.dispose();
  }

  Future<_Json> fetch(String op, [_Json params = const {}]) =>
      audioRequest(widget.client, 'opra', {'operation': op, ...params});

  Future<void> run(Future<void Function()> Function() action) async {
    final ticket = ++revision;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final update = await action();
      if (mounted && ticket == revision) setState(update);
    } catch (e) {
      if (mounted && ticket == revision) setState(() => error = _clean(e));
    } finally {
      if (mounted && ticket == revision) setState(() => loading = false);
    }
  }

  void load([bool refresh = false]) {
    debounce?.cancel();
    final text = query.text.trim();
    run(() async {
      final info = refresh || catalog.isEmpty
          ? await fetch(refresh ? 'opraRefresh' : 'opraInit')
          : catalog;
      final rows = text.length < 2
          ? <_Json>[]
          : audioRows((await fetch('opraSearch', {'query': text}))['products']);
      return () {
        catalog = info;
        products = rows;
        product = null;
        presets = [];
        preview = {};
      };
    });
  }

  void select(_Json item) => run(() async {
        final data = await fetch('opraPreview', {'eqId': item['eqId']});
        return () => preview = data;
      });

  void restoreDefaults() {
    widget.send('reset', {});
    setState(() {
      product = null;
      presets = [];
      preview = {};
    });
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已恢复默认（未使用耳机校正曲线）')));
  }

  Widget shortcuts(String label, List<_Json> rows) =>
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(label),
        if (rows.isEmpty) const Text('  暂无'),
        for (final row in rows)
          TextButton(
              onPressed: () => select(row),
              child: Text(_clean(
                  "${row['vendorName']} ${row['productName']} · ${row['author']}")))
      ]);

  Widget preset(_Json row) {
    final id = row['eqId'];
    final saved = favorites.any((f) => f['eqId'] == id);
    final author = _clean(row['author']);
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
      Chip(
          label: Text(
              RegExp(r'auto\s*eq', caseSensitive: false).hasMatch(author)
                  ? 'AutoEQ'
                  : 'OPRA')),
      TextButton(
          onPressed: () => select(row),
          child:
              Text("$author · ${row['bandCount']} 段 · ${row['preampDb']} dB")),
      IconButton(
          tooltip: saved ? '取消收藏' : '收藏',
          icon: Icon(saved ? Icons.star : Icons.star_border),
          onPressed: loading
              ? null
              : () => run(() async {
                    await fetch('opraFavorite', {'eqId': id});
                    final info = await fetch('opraInit');
                    return () => catalog = info;
                  }))
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final status = catalog['status'];
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text('耳机校正 · OPRA + AutoEQ',
                    style: Theme.of(context).textTheme.titleMedium),
                if (status != null)
                  Text(
                      "${status['vendorCount']} 家厂商 · ${status['productCount']} 个型号 · ${status['eqCount']} 条曲线"),
                IconButton(
                    tooltip: '刷新在线库',
                    onPressed: loading ? null : () => load(true),
                    icon: const Icon(Icons.refresh)),
                Tooltip(
                    message: '清除耳机校正曲线并恢复平坦默认',
                    child: TextButton.icon(
                        onPressed: restoreDefaults,
                        icon: const Icon(Icons.settings_backup_restore, size: 18),
                        label: const Text('恢复默认'))),
                TextButton(
                    onPressed: importText,
                    child: const Text('粘贴 AutoEQ/APO 文本')),
                TextButton(
                    onPressed: importFile,
                    child: const Text('导入 AutoEQ/APO 文件'))
              ]),
          CompactSearchField(
              controller: query,
              hint: '搜索品牌或耳机型号（至少两个字符）',
              onChanged: (_) {
                revision++;
                debounce?.cancel();
                debounce = Timer(const Duration(milliseconds: 250), load);
              },
              onSubmitted: (_) => load()),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Wrap(children: [
              Text(error!),
              TextButton(onPressed: load, child: const Text('重试'))
            ]),
          Wrap(spacing: 6, children: [
            for (final v in audioRows(catalog['vendors']))
              ActionChip(
                  label: Text(_clean(v['name'])),
                  onPressed: () {
                    query.text = v['name'];
                    load();
                  })
          ]),
          shortcuts('最近使用', audioRows(catalog['recent'])),
          shortcuts('收藏', favorites),
          if (!loading &&
              query.text.trim().length >= 2 &&
              products.isEmpty &&
              error == null)
            const Text('未找到匹配型号'),
          if (products.isNotEmpty)
            ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: ListView.builder(
                    primary: false,
                    shrinkWrap: true,
                    itemCount: products.length,
                    itemBuilder: (_, i) {
                      final row = products[i];
                      return TextButton(
                          onPressed: () => run(() async {
                                final result = await fetch('opraPresets',
                                    {'productId': row['productId']});
                                return () {
                                  product = _clean(
                                      "${row['vendorName']} ${row['name']}");
                                  presets = audioRows(result['presets']);
                                  preview = {};
                                };
                              }),
                          child: Text(_clean(
                              "${row['vendorName']} ${row['name']} · ${row['eqCount']} 条曲线")));
                    })),
          if (product != null) Text(product!),
          for (final row in presets) preset(row),
          if (preview.isNotEmpty) ...[
            Text(_clean(
                "${preview['title']} · ${preview['author']} · ${preview['count']} 段 · 推荐前置增益 ${preview['preampDb']} dB")),
            Text(_clean(preview['details'] ?? '暂无说明')),
            FilledButton(
                onPressed: loading
                    ? null
                    : () => widget.send('opraApply', {'eqId': preview['eqId']}),
                child: const Text('应用到均衡器'))
          ]
        ]);
  }

  Future<void> importText() async {
    String input = '';
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => CelesteDialog(
                maxWidth: 560,
                icon: Icons.equalizer,
                title: '导入本地 AutoEQ/APO 文本',
                content: SizedBox(
                    width: 500,
                    child: TextField(
                        minLines: 4,
                        maxLines: 10,
                        onChanged: (v) => input = v,
                        decoration: const InputDecoration(
                            hintText: '粘贴 Preamp 和 Filter 参数，导入后替换当前频段'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('导入'))
                ]));
    if (!mounted || ok != true) return;
    applyText(input);
  }

  Future<void> importFile() async {
    try {
      final path = await NativeFilePicker.open('导入 AutoEQ/APO 文件', ['txt']);
      if (path == null) return;
      final text = await File(path).readAsString();
      if (mounted) applyText(text);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  void applyText(String input) {
    final rows = <_Json>[];
    double preamp = 0;
    try {
      for (final line in input.split('\n')) {
        if (RegExp(r'^\s*Preamp:', caseSensitive: false).hasMatch(line)) {
          preamp = double.parse(
              line.split(':').last.trim().split(RegExp(r'\s+')).first);
        } else if (RegExp(r'^\s*Filter\s*\d*:\s*ON\b', caseSensitive: false)
            .hasMatch(line)) {
          final match = RegExp(
                  r'Fc\s+([+\d.-]+)\s*Hz\s+Gain\s+([+\d.-]+)\s*dB\s+Q\s+([+\d.-]+)',
                  caseSensitive: false)
              .firstMatch(line);
          if (match == null) throw const FormatException();
          rows.add({
            'frequency': double.parse(match[1]!),
            'gainDb': double.parse(match[2]!),
            'q': double.parse(match[3]!),
            'enabled': true
          });
        }
      }
      if (rows.isEmpty || !preamp.isFinite) throw const FormatException();
      widget.send('applyCorrection', {'bands': rows, 'preampDb': preamp});
    } on FormatException {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请检查 AutoEQ/APO 文本中的 Fc、Gain、Q 与前置增益')));
    }
  }
}
