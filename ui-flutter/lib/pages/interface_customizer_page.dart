import 'dart:io';
import 'dart:convert';
import '../window/native_file_picker.dart';
import 'inline_choice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ui_profile.dart';
import '../models/symfonium_template.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/artwork_generator.dart';

class InterfaceCustomizerPage extends StatefulWidget {
  final UiProfileController? controller;
  final bool embedded;
  final VoidCallback? onBack;
  const InterfaceCustomizerPage(
      {super.key, this.controller, this.embedded = false, this.onBack});
  @override
  State<InterfaceCustomizerPage> createState() => _CenterState();
}

class _CenterState extends State<InterfaceCustomizerPage> {
  int tab = 0;
  bool importing = false;
  bool auxImporting = false;
  String message = '';
  String? appliedPresetId;
  final input = TextEditingController();
  final auxImportInput = TextEditingController();
  final qualityTemplateInput = TextEditingController();
  String? qualityTemplateSynced;
  final extraTemplateInput = TextEditingController();
  String? extraTemplateSynced;
  @override
  void dispose() {
    input.dispose();
    auxImportInput.dispose();
    qualityTemplateInput.dispose();
    extraTemplateInput.dispose();
    super.dispose();
  }

  Future<void> run(Future<String?> Function() action) async {
    try {
      final m = await action();
      if (mounted && m != null) setState(() => message = m);
    } catch (e) {
      if (mounted) setState(() => message = '操作失败：$e');
    }
  }

  void _applyAuxPreset(String id, String label) {
    final preset = UiProfile.auxWindowPresets[id];
    if (preset == null) return;
    final c = widget.controller ?? UiProfileController.instance;
    c.patch(preset);
    if (mounted) {
      setState(() => message = '已应用零散窗口预设：$label · 主界面外观保持不变');
    }
  }

  String _applyAuxImport(UiProfileController c, String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('需要 JSON 对象');
    }
    final dynamic rawAux = decoded['format'] == 'celeste-aux-style'
        ? decoded['auxStyle']
        : decoded['auxStyle'] is Map
            ? decoded['auxStyle']
            : decoded.keys.any(UiProfile.auxWindowKeys.contains)
                ? decoded
                : null;
    final normalized = decoded['format'] == 'celeste-aux-style'
        ? decoded
        : <String, dynamic>{
            'format': 'celeste-aux-style',
            'version': 1,
            'auxStyle': rawAux
          };
    final result = c.importFromJson(jsonEncode(normalized));
    auxImporting = false;
    return result;
  }

  String qualityPreview(UiProfile p) {
    final rendered =
        SymfoniumStringFormatter.format(p.qualityBadgeTemplate, const {
      'title': '示例曲目',
      'artist': '示例艺术家',
      'album': '示例专辑',
      'codec': 'FLAC',
      'bitdepth': 24,
      'samplerate': 96000,
      'bitrate': 4608,
      'channels': 2,
      'year': 2026,
      'position': '01:23',
      'duration': '04:56',
      'remaining': '03:33',
      'bool1': 'true',
      'bool2': 'true',
    }).replaceAll(RegExp(r'\s+'), ' ').trim();
    return rendered.isEmpty ? 'Hi-Res · 24/96kHz（默认智能分级）' : rendered;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller ?? UiProfileController.instance;
    return ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final p = c.profile;
          final data = p.toJson();
          final bottomInset = MediaQuery.paddingOf(context).bottom;
          if (qualityTemplateSynced != p.qualityBadgeTemplate) {
            qualityTemplateSynced = p.qualityBadgeTemplate;
            final nextTemplate = p.qualityBadgeTemplate;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && qualityTemplateInput.text != nextTemplate) {
                qualityTemplateInput.text = nextTemplate;
              }
            });
          }
          if (extraTemplateSynced != p.nowPlayingExtraTextTemplate) {
            extraTemplateSynced = p.nowPlayingExtraTextTemplate;
            final nextTemplate = p.nowPlayingExtraTextTemplate;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && extraTemplateInput.text != nextTemplate) {
                extraTemplateInput.text = nextTemplate;
              }
            });
          }
          Widget range(String label, String key, double min, double max) =>
              Row(children: [
                Text('$label  ${data[key].round()}'),
                Expanded(
                    child: Slider(
                        key: ValueKey(key),
                        value: data[key],
                        min: min,
                        max: max,
                        divisions: (max - min).round(),
                        onChanged: (v) => c.patch({key: v})))
              ]);
          String apply(String text) {
            final m = c.importFromJson(text);
            importing = false;
            return m;
          }

          Widget card(String title, List<Widget> children) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ProfileMaterial(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(p.cornerRadius),
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 10),
                            ...children
                          ]))));
          Widget select(String label, String key, List<String> values,
                  List<String> labels) =>
              inlineChoice<String>(
                  label,
                  data[key],
                  {
                    for (var i = 0; i < values.length; i++) values[i]: labels[i]
                  },
                  (v) => c.patch({key: v}));
          Widget toggle(String label, String key) => SwitchListTile(
              title: Text(label),
              value: data[key],
              onChanged: (v) => c.patch({key: v}));
          final colors = SymfoniumPalette.fromProfile(
              p, MediaQuery.platformBrightnessOf(context),
              dynamicCoverSeed: c.dynamicCoverSeed);
          return Column(children: [
            Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  if (!widget.embedded && widget.onBack != null)
                    IconButton(
                        onPressed: widget.onBack,
                        icon: const Icon(Icons.arrow_back)),
                  Text('自定义元素管理中心',
                      style: Theme.of(context).textTheme.titleLarge),
                  TextButton(
                      onPressed: () => run(() async {
                            await Clipboard.setData(
                                ClipboardData(text: p.toExportJson()));
                            return '方案已复制到剪贴板';
                          }),
                      child: const Text('导出方案')),
                  IconButton(
                      tooltip: '导出 JSON 文件',
                      icon: const Icon(Icons.save_alt),
                      onPressed: () => run(() async {
                            final path = await NativeFilePicker.save(
                                '导出方案', 'json', 'celeste-interface');
                            if (path == null) return null;
                            await File(path).writeAsString(p.toExportJson());
                            return '方案已保存';
                          })),
                  TextButton(
                      onPressed: () => setState(() {
                            importing = !importing;
                            message = '';
                          }),
                      child: const Text('导入方案')),
                  TextButton(
                      onPressed: () {
                        c.reset();
                        setState(() => message = '已恢复默认');
                      },
                      child: const Text('恢复默认'))
                ]),
            Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('内置风格预设',
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 6),
                      SizedBox(
                          height: 74,
                          child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: [
                                for (final preset in [
                                  ...builtInThemePresets,
                                  celesteDefaultPreset
                                ])
                                  Padding(
                                      padding: const EdgeInsets.only(right: 10),
                                      child: _PresetCard(
                                          preset: preset,
                                          selected:
                                              appliedPresetId == preset.id,
                                          onTap: () {
                                            c.update(preset.profile);
                                            setState(() {
                                              appliedPresetId = preset.id;
                                              message =
                                                  '已应用预设：${preset.name} · 可继续微调或导出 JSON';
                                            });
                                          }))
                              ]))
                    ])),
            Wrap(spacing: 6, children: [
              for (final (i, label) in const [
                '主题与材质',
                '导航与首页',
                '底栏与播放页',
                '媒体库与详情',
                '歌词外观'
              ].indexed)
                ChoiceChip(
                    label: Text(label),
                    selected: i == tab,
                    onSelected: (_) => setState(() => tab = i))
            ]),
            Expanded(
                child: ListView(
                    key: ValueKey(tab),
                    padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + bottomInset),
                    children: [
                  if (c.error != null) Text(c.error!),
                  if (message.isNotEmpty) Text(message),
                  if (importing)
                    card('Celeste / Symfonium', [
                      TextField(
                          controller: input,
                          maxLines: 4,
                          decoration:
                              const InputDecoration(labelText: '粘贴 JSON')),
                      Wrap(children: [
                        FilledButton(
                            onPressed: () => run(() async => apply(input.text)),
                            child: const Text('应用方案')),
                        TextButton(
                            onPressed: () => run(() async {
                                  final data =
                                      await Clipboard.getData('text/plain');
                                  return mounted
                                      ? apply(data?.text ?? '')
                                      : null;
                                }),
                            child: const Text('从剪贴板导入')),
                        TextButton(
                            onPressed: () => run(() async {
                                  final path = await NativeFilePicker.open(
                                      '导入方案', ['json']);
                                  if (path == null) return null;
                                  final text = await File(path).readAsString();
                                  return mounted ? apply(text) : null;
                                }),
                            child: const Text('导入 JSON 文件'))
                      ])
                    ]),
                  if (tab == 0) ...[
                    card('应用程序样式预设', [
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final entry in UiProfile.presets.entries)
                          FilledButton.tonal(
                              onPressed: () => c.update(entry.value),
                              child: Text(entry.key)),
                      ])
                    ]),
                    card('主题、配色与材质', [
                      range('全局圆角', 'cornerRadius', 4, 20),
                      toggle('播放页封面动态取色', 'dynamicNowPlayingColor'),
                      SwitchListTile(
                          title: const Text('高对比度'),
                          value: p.highContrast,
                          onChanged: (v) => c.patch({'highContrast': v})),
                      SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SegmentedButton<String>(
                              segments: [
                                for (final (v, l) in [
                                  ('system', '系统'),
                                  ('light', '亮色'),
                                  ('dark', '暗色'),
                                  ('amoled', '纯黑')
                                ])
                                  ButtonSegment(value: v, label: Text(l))
                              ],
                              selected: {
                                p.themeMode
                              },
                              onSelectionChanged: (s) =>
                                  c.patch({'themeMode': s.first}))),
                      select(
                          '颜色源',
                          'colorSource',
                          ['defaultBlue', 'customSeed', 'dynamicCover'],
                          ['默认深蓝', '自定义基色', '跟随播放封面']),
                      Wrap(spacing: 8, children: [
                        for (final color in [
                          0xff5b8cff,
                          0xff6750a4,
                          0xffb44d75,
                          0xffb54a3f,
                          0xffac7650,
                          0xff859b42,
                          0xff16856b,
                          0xff238695,
                          0xff4275a9,
                          0xff7d7284
                        ])
                          IconButton(
                              tooltip:
                                  '#${color.toRadixString(16).substring(2)}',
                              onPressed: () => c.patch({
                                    'colorSource': 'customSeed',
                                    'seedColorValue': color
                                  }),
                              icon: Icon(Icons.circle,
                                  color: Color(color), size: 30))
                      ]),
                      TextFormField(
                          key: ValueKey(p.seedColorValue),
                          initialValue: p.seedColorValue
                              .toRadixString(16)
                              .substring(2)
                              .toUpperCase(),
                          decoration:
                              const InputDecoration(labelText: 'Hex 基色（6 位）'),
                          onFieldSubmitted: (v) {
                            final n =
                                int.tryParse(v.replaceAll('#', ''), radix: 16);
                            if (n != null && v.replaceAll('#', '').length == 6)
                              c.patch({
                                'colorSource': 'customSeed',
                                'seedColorValue': n
                              });
                          }),
                      select('调色板', 'paletteStyle', [
                        'tonalSpot',
                        'neutral',
                        'vibrant',
                        'expressive',
                        'monochrome'
                      ], [
                        '柔和色调',
                        '中性',
                        '鲜明',
                        '表现力',
                        '单色'
                      ]),
                      select('对比度', 'contrastLevel', ['low', 'normal', 'high'],
                          ['低', '正常', '高']),
                      Row(children: [
                        for (final col in [
                          colors.bg,
                          colors.rail,
                          colors.surfaceHigh,
                          colors.tonal,
                          colors.tonalText,
                          colors.accent,
                          colors.onBg
                        ])
                          Expanded(child: Container(height: 40, color: col))
                      ]),
                      select(
                          '材质',
                          'surfaceMaterial',
                          ['solid', 'frosted', 'liquidGlass'],
                          ['纯色 Material 3', '柔和磨砂', '液态玻璃']),
                      if (p.surfaceMaterial != 'solid') ...[
                        if (p.surfaceMaterial == 'liquidGlass')
                          select(
                              '液态玻璃通透档',
                              'glassStyle',
                              ['clear', 'balanced', 'frosted'],
                              ['澄澈高透', '均衡液态', '重度磨砂']),
                        range('模糊强度 %', 'glassBlurIntensity', 0, 100),
                        range('可读性底色浓度 %', 'glassTintOpacity', 10, 90),
                        range('高光与棱镜边 %', 'glassHighlight', 0, 100),
                      ],
                      select(
                          '全局字体风格',
                          'fontFamilyChoice',
                          ['system', 'sans', 'geometric', 'mono'],
                          ['系统雅黑', '现代无衬线', '几何硬朗', '录音室等宽']),
                      Text('动效速度 ${p.motionSpeed.toStringAsFixed(1)}×'),
                      Slider(
                          value: p.motionSpeed,
                          min: 0.5,
                          max: 1.5,
                          divisions: 10,
                          onChanged: (v) => c.patch({'motionSpeed': v})),
                      toggle('减弱动态效果', 'reducedMotion')
                    ]),
                    card('零散窗口与托盘皮肤', [
                      Text('一键零散窗口预设',
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 6),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final (id, label) in const [
                          ('liquidGlass', '液态玻璃通透'),
                          ('frostedStudio', '磨砂极简'),
                          ('pureSolid', '纯色 Hi-Fi')
                        ])
                          OutlinedButton(
                              key: ValueKey('aux-preset-$id'),
                              onPressed: () => _applyAuxPreset(id, label),
                              child: Text(label))
                      ]),
                      const SizedBox(height: 6),
                      select(
                          '零散窗口材质',
                          'auxSurfaceMaterial',
                          ['follow', 'solid', 'frosted', 'liquidGlass'],
                          ['跟随主界面', '纯色 Material 3', '柔和磨砂', '液态玻璃']),
                      toggle('封面氛围渐层', 'auxAmbientCoverTint'),
                      toggle('强调色跟随封面', 'auxAccentFollowCover'),
                      toggle('托盘显示封面卡', 'auxTrayShowCover'),
                      select(
                          '任务栏风格',
                          'auxTaskbarStyle',
                          ['compact', 'capsule', 'minimal'],
                          ['紧凑', '胶囊', '极简']),
                      select('独立进度条样式', 'auxSeekBarStyle', [
                        'follow',
                        'basic',
                        'thickCapsule',
                        'wave',
                        'waveform'
                      ], [
                        '跟随主界面',
                        '极简细线',
                        '粗胶囊',
                        '律动波浪',
                        '音频波形'
                      ]),
                      range('零散窗口不透明度 %', 'auxOpacity', 65, 100),
                      range('托盘菜单与任务栏字号 %', 'auxFontScale', 85, 125),
                      range('独立圆角', 'auxCornerRadius', 4, 24),
                      range('封面圆角 %', 'auxCoverRadiusPercent', 0, 50),
                      range('玻璃高光 %', 'auxGlassHighlight', 0, 100),
                      const SizedBox(height: 6),
                      Wrap(spacing: 8, runSpacing: 6, children: [
                        OutlinedButton(
                            onPressed: () => run(() async {
                                  await Clipboard.setData(
                                      ClipboardData(text: p.toAuxExportJson()));
                                  return '零散窗口样式已复制到剪贴板';
                                }),
                            child: const Text('导出零散窗口样式')),
                        OutlinedButton(
                            onPressed: () => run(() async {
                                  final path = await NativeFilePicker.save(
                                      '保存零散窗口 JSON',
                                      'json',
                                      'celeste-aux-style.json');
                                  if (path == null) return null;
                                  await File(path)
                                      .writeAsString(p.toAuxExportJson());
                                  return '零散窗口样式已保存';
                                }),
                            child: const Text('保存零散窗口 JSON')),
                        TextButton(
                            onPressed: () => setState(() {
                                  auxImporting = !auxImporting;
                                  message = '';
                                }),
                            child: const Text('导入零散窗口 JSON'))
                      ]),
                      if (auxImporting) ...[
                        const SizedBox(height: 8),
                        TextField(
                            controller: auxImportInput,
                            maxLines: 4,
                            decoration: const InputDecoration(
                                labelText: '粘贴零散窗口 JSON')),
                        Wrap(spacing: 6, runSpacing: 4, children: [
                          FilledButton(
                              onPressed: () => run(() async {
                                    if (auxImportInput.text.trim().isEmpty) {
                                      return '请先粘贴零散窗口 JSON';
                                    }
                                    return mounted
                                        ? _applyAuxImport(
                                            c, auxImportInput.text)
                                        : null;
                                  }),
                              child: const Text('应用零散窗口样式')),
                          TextButton(
                              onPressed: () => run(() async {
                                    final data =
                                        await Clipboard.getData('text/plain');
                                    final text = data?.text ?? '';
                                    if (text.trim().isEmpty) {
                                      return '剪贴板中没有可用的零散窗口 JSON';
                                    }
                                    return mounted
                                        ? _applyAuxImport(c, text)
                                        : null;
                                  }),
                              child: const Text('从剪贴板导入')),
                          TextButton(
                              onPressed: () => run(() async {
                                    final path = await NativeFilePicker.open(
                                        '导入零散窗口 JSON', ['json']);
                                    if (path == null) return null;
                                    final text =
                                        await File(path).readAsString();
                                    return mounted
                                        ? _applyAuxImport(c, text)
                                        : null;
                                  }),
                              child: const Text('选择 JSON 文件'))
                        ])
                      ],
                      const SizedBox(height: 8),
                      Text('顶部『导出方案 / 导入方案』也会自动包含全部零散窗口样式',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                    ]),
                  ],
                  if (tab == 1) ...[
                    card('导航栏编辑', [
                      toggle('导航轨放右侧', 'navOnRight'),
                      ReorderableListView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          onReorder: (a, b) {
                            final list = p.navItems.toList();
                            if (b > a) b--;
                            list.insert(b, list.removeAt(a));
                            c.patch({'navItems': list});
                          },
                          children: [
                            for (final id in p.navItems)
                              CheckboxListTile(
                                  key: ValueKey(id),
                                  title: Text(navigationLabels[id]!),
                                  value: true,
                                  onChanged: ['home', 'settings'].contains(id)
                                      ? null
                                      : (_) => c.patch({
                                            'navItems': p.navItems
                                                .where((s) => s != id)
                                                .toList()
                                          }))
                          ]),
                      Wrap(children: [
                        for (final id in navigationLabels.keys
                            .where((id) => !p.navItems.contains(id)))
                          TextButton(
                              onPressed: () => c.patch({
                                    'navItems': [...p.navItems, id]
                                  }),
                              child: Text('+ ${navigationLabels[id]}'))
                      ])
                    ]),
                    card('主页区块编排', [
                      toggle('显示 Hero 区域', 'showHero'),
                      toggle('显示顶部统计卡片', 'showStats'),
                      ReorderableListView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          onReorder: (a, b) {
                            final list = p.homeSections.toList();
                            if (b > a) b--;
                            list.insert(b, list.removeAt(a));
                            c.patch({
                              'homeSections':
                                  list.map((s) => s.toJson()).toList()
                            });
                          },
                          children: [
                            for (final s in p.homeSections)
                              ListTile(
                                  key: ValueKey(s.id),
                                  leading: IconButton(
                                      tooltip: '显隐 ${s.title}',
                                      icon: Icon(s.visible
                                          ? Icons.visibility
                                          : Icons.visibility_off),
                                      onPressed: () => c.patch({
                                            'homeSections': p.homeSections
                                                .map((v) => (v.id == s.id
                                                        ? v.copyWith(
                                                            visible: !v.visible)
                                                        : v)
                                                    .toJson())
                                                .toList()
                                          })),
                                  title: Text(s.title),
                                  subtitle: Padding(
                                      padding: const EdgeInsets.only(right: 28),
                                      child: Column(children: [
                                        inlineChoice<String>(
                                            '展示密度',
                                            s.density,
                                            {
                                              'compact': '紧凑',
                                              'standard': '标准',
                                              'comfortable': '宽松'
                                            },
                                            (density) => c.patch({
                                                  'homeSections': [
                                                    for (final v
                                                        in p.homeSections)
                                                      (v.id == s.id
                                                              ? v.copyWith(
                                                                  density:
                                                                      density)
                                                              : v)
                                                          .toJson()
                                                  ]
                                                })),
                                        inlineChoice<String>(
                                            '区块样式',
                                            s.style,
                                            {
                                              for (final (i, style)
                                                  in sectionStyles.indexed)
                                                style: [
                                                  '封面墙',
                                                  '横向大卡',
                                                  '宽幅横条',
                                                  '紧凑横条',
                                                  '列表'
                                                ][i]
                                            },
                                            (style) => c.patch({
                                                  'homeSections': p.homeSections
                                                      .map((v) => (v.id == s.id
                                                              ? v.copyWith(
                                                                  style: style)
                                                              : v)
                                                          .toJson())
                                                      .toList()
                                                }))
                                      ])))
                          ]),
                      TextButton(
                          onPressed: () => c.patch({
                                'homeSections': defaultHomeSections
                                    .map((s) => s.toJson())
                                    .toList(),
                                'showHero': true,
                                'showStats': true
                              }),
                          child: const Text('重置主页布局'))
                    ]),
                  ],
                  if (tab == 2) ...[
                    card('正在播放页面风格', [
                      select('正在播放页面风格', 'nowPlayingStyle', nowPlayingStyles, [
                        'Apple Music 风格',
                        'TIDAL 风格',
                        'Samsung Music 风格',
                        'Stellar Material 风格',
                        'Spotie 风格',
                        'Qobuz 风格'
                      ]),
                      select(
                          '歌词显示位置（TIDAL / Samsung 等双栏风格）',
                          'nowPlayingLyricsSide',
                          nowPlayingLyricsSides,
                          ['右侧', '左侧', '隐藏（大封面）']),
                    ]),
                    card('悬浮底栏骨架', [
                      select(
                          '底栏布局模式',
                          'miniBarLayout',
                          ['pcStandard', 'topProgress', 'symfoniumCompact'],
                          ['PC 标准三段式', '顶部通栏进度条', 'Symfonium 极简胶囊']),
                      toggle('悬浮胶囊底栏', 'miniBarFloating'),
                      range('底栏圆角', 'miniBarCornerRadius', 4, 64),
                      range('底栏左右缩进', 'miniBarMarginH', 0, 180),
                      select(
                          '胶囊进度样式',
                          'miniBarProgressStyle',
                          ['fill', 'bottomLine', 'topLine', 'none'],
                          ['动态填充', '底缘细线', '顶缘细线', '纯净隐藏']),
                    ]),
                    card('正在播放骨架与背景保护罩', [
                      select('播放页分舱骨架', 'nowPlayingPaneLayout', [
                        'twoPaneSwitch',
                        'threePaneStudio',
                        'centeredStack',
                        'splitReversed'
                      ], [
                        '双舱封面切歌词',
                        'PC 三舱同屏工作台',
                        '单列竖向居中',
                        '镜像左控右封面'
                      ]),
                      range('左舱宽度占比 %', 'nowPlayingLeftPanePercent', 35, 58),
                      select(
                          '控制区容器外壳',
                          'nowPlayingDeckStyle',
                          nowPlayingDeckStyles,
                          ['无框纯净悬浮', '磨砂玻璃控制舱', 'Symphi 上下双胶囊', 'M3 分块色卡']),
                      select('播放页背景渲染', 'nowPlayingBgStyle', [
                        'aurora',
                        'pureBlack',
                        'topGradient',
                        'coverBlur',
                        'glow',
                        'flatAccent'
                      ], [
                        '弥散极光',
                        '纯黑 OLED',
                        'Spotify 顶部渐变',
                        '真实封面模糊',
                        '中心聚光光晕',
                        '平面强调色'
                      ]),
                      select(
                          '可读性保护遮罩',
                          'nowPlayingProtection',
                          ['none', 'solid', 'verticalBottom', 'verticalTop'],
                          ['无', '全屏压暗', '底部渐变压暗', '顶部渐变压暗']),
                      range('遮罩浓度 %', 'nowPlayingProtectionOpacity', 0, 90),
                      select(
                          '进度条',
                          'seekBarStyle',
                          ['basic', 'thickCapsule', 'wave', 'waveform'],
                          ['基础细轨', 'Apple 粗胶囊轨', 'M3 灵动波浪', '真实柱状声波']),
                      toggle('声波底部镜像倒影', 'nowPlayingSeekReflection'),
                      toggle('时间左右内联排版', 'nowPlayingTimeInline'),
                      toggle('封面旋转', 'nowPlayingCoverRotate'),
                      range('封面圆角 %', 'nowPlayingCoverRadius', 0, 50),
                      range('背景模糊', 'nowPlayingBgBlur', 0, 100),
                    ]),
                    card('播放页积木楼层编排', [
                      ReorderableListView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          onReorder: (a, b) {
                            final list = p.nowPlayingBlockOrder.toList();
                            if (b > a) b--;
                            list.insert(b, list.removeAt(a));
                            c.patch({'nowPlayingBlockOrder': list});
                          },
                          children: [
                            for (final (i, id)
                                in p.nowPlayingBlockOrder.indexed)
                              ListTile(
                                  key: ValueKey('block-${id}'),
                                  contentPadding: EdgeInsets.zero,
                                  leading: IconButton(
                                      tooltip:
                                          '显隐 ${nowPlayingBlockLabels[id]}',
                                      icon: Icon(
                                          p.nowPlayingHiddenBlocks.contains(id)
                                              ? Icons.visibility_off_outlined
                                              : Icons.visibility_outlined),
                                      onPressed: id == 'titleBlock' ||
                                              id == 'mainControls'
                                          ? null
                                          : () {
                                              final hidden = p
                                                  .nowPlayingHiddenBlocks
                                                  .toList();
                                              if (hidden.contains(id)) {
                                                hidden.remove(id);
                                              } else {
                                                hidden.add(id);
                                              }
                                              c.patch({
                                                'nowPlayingHiddenBlocks': hidden
                                              });
                                            }),
                                  title: Text(nowPlayingBlockLabels[id] ?? id),
                                  trailing: ReorderableDragStartListener(
                                      index: i,
                                      child: const Icon(Icons.drag_handle))),
                          ]),
                      TextButton(
                          onPressed: () => c.patch({
                                'nowPlayingBlockOrder':
                                    List.of(nowPlayingBlocks),
                                'nowPlayingHiddenBlocks':
                                    List.of(defaultNowPlayingHiddenBlocks),
                              }),
                          child: const Text('重置播放页积木顺序')),
                    ]),
                    card('封面造型与叠加角标', [
                      select('封面形态', 'nowPlayingCoverStyle',
                          nowPlayingCoverStyles, ['标准高清', '黑胶唱盘纹路', '立体彩色长投影']),
                      const Text('封面叠加角标'),
                      Wrap(spacing: 8, children: [
                        for (final overlay in nowPlayingCoverOverlayPool)
                          FilterChip(
                              label: Text(
                                  nowPlayingCoverOverlayLabels[overlay] ??
                                      overlay),
                              selected:
                                  p.nowPlayingCoverOverlays.contains(overlay),
                              onSelected: (on) {
                                final overlays =
                                    p.nowPlayingCoverOverlays.toList();
                                if (on) {
                                  if (!overlays.contains(overlay)) {
                                    overlays.add(overlay);
                                  }
                                } else {
                                  overlays.remove(overlay);
                                }
                                c.patch({'nowPlayingCoverOverlays': overlays});
                              }),
                      ]),
                    ]),
                    card('文字排版与公式槽', [
                      select('文字对齐', 'nowPlayingTextAlign', ['start', 'center'],
                          ['左对齐', '居中对齐']),
                      Row(children: [
                        Text(
                            '标题字号缩放  ${(p.nowPlayingTitleScale * 100).round()}%'),
                        Expanded(
                            child: Slider(
                                key: const ValueKey('nowPlayingTitleScale'),
                                value: p.nowPlayingTitleScale,
                                min: 0.85,
                                max: 1.35,
                                divisions: 50,
                                onChanged: (v) =>
                                    c.patch({'nowPlayingTitleScale': v})))
                      ]),
                      toggle('标题前等级角标', 'nowPlayingShowTitlePrefixBadge'),
                      TextFormField(
                          controller: extraTemplateInput,
                          maxLines: 2,
                          decoration: const InputDecoration(
                              labelText: '自定义副文本公式模板',
                              hintText:
                                  '如 %album%{ • %year%，配合积木楼层中的「自定义副文本公式行」显示'),
                          onChanged: (v) {
                            extraTemplateSynced = v;
                            c.patch({'nowPlayingExtraTextTemplate': v});
                          }),
                    ]),
                    card('原子插槽与动态音质公式', [
                      select('主播放键外壳', 'mainControlButtonStyle', [
                        'circleAccent',
                        'whiteContrast',
                        'm3Expressive',
                        'roundedOutline',
                        'minimalFlat'
                      ], [
                        '主题色发光圆',
                        '纯白高对比圆+激活点',
                        'M3 宽药丸+软方块',
                        '录音室圆角描边',
                        'Apple 超大纯图标'
                      ]),
                      toggle('底部工具栏悬浮胶囊坞', 'nowPlayingBottomBarCapsule'),
                      toggle('音质胶囊底板', 'qualityCapsulePill'),
                      toggle('显示音质徽章', 'showAudioQualityBadge'),
                      Wrap(spacing: 8, children: [
                        for (final (label, template) in [
                          ('默认智能分级', ''),
                          (
                            'Symphi 双胶囊完整规格',
                            '{%|format.bitdepth>"16"%Hi-Res Lossless · %format.codec% (%format.bitdepth%-bit/%format.samplerate%kHz)}{%|format.bitdepth<="16"%CD Lossless · %format.codec%}'
                          ),
                          (
                            '极简编码采样率',
                            '%format.codec% · %format.samplerate%kHz'
                          ),
                        ])
                          ActionChip(
                              label: Text(label),
                              onPressed: () =>
                                  c.patch({'qualityBadgeTemplate': template})),
                      ]),
                      TextFormField(
                          controller: qualityTemplateInput,
                          maxLines: 2,
                          decoration: const InputDecoration(
                              labelText: '音质动态公式模板',
                              hintText:
                                  '留空使用默认智能分级，如 %format.codec% · %format.samplerate%kHz'),
                          onChanged: (v) {
                            qualityTemplateSynced = v;
                            c.patch({'qualityBadgeTemplate': v});
                          }),
                      Text('公式预览：${qualityPreview(p)}'),
                      Wrap(spacing: 8, children: [
                        for (final action in nowPlayingActionPool)
                          FilterChip(
                              label: Text(
                                  nowPlayingActionLabels[action] ?? action),
                              selected:
                                  p.nowPlayingBottomSlots.contains(action),
                              onSelected: (on) {
                                final slots = p.nowPlayingBottomSlots.toList();
                                if (on) {
                                  if (!slots.contains(action)) {
                                    slots.add(action);
                                  }
                                } else {
                                  slots.remove(action);
                                }
                                c.patch({'nowPlayingBottomSlots': slots});
                              }),
                      ]),
                    ]),
                  ],
                  if (tab == 4)
                    card('实时预览', [
                      SizedBox(
                          width: double.infinity,
                          child: Column(
                              crossAxisAlignment: p.lyricCentered
                                  ? CrossAxisAlignment.center
                                  : CrossAxisAlignment.start,
                              children: [
                                Text('星光落在窗边',
                                    style: TextStyle(
                                        fontSize: p.lyricMainSize,
                                        fontWeight: p.lyricBold
                                            ? FontWeight.bold
                                            : FontWeight.normal)),
                                SizedBox(height: p.lyricLineSpacing),
                                Text('Starlight by the window',
                                    style: TextStyle(
                                        fontSize: p.lyricTranslationSize))
                              ])),
                      range('主歌词字号', 'lyricMainSize', 18, 38),
                      range('翻译字号', 'lyricTranslationSize', 12, 24),
                      range('行距', 'lyricLineSpacing', 8, 40),
                      toggle('主歌词加粗', 'lyricBold'),
                      toggle('逐字高亮（按行时长估算）', 'lyricKaraoke'),
                      toggle('远行渐隐', 'lyricFadeDistant'),
                      toggle('居中对齐', 'lyricCentered')
                    ]),
                  if (tab == 3)
                    card('媒体库与详情页', [
                      select('艺术家头像形状', 'artistAvatarShape', artistAvatarShapes,
                          ['圆形', '圆角方形', '超椭圆', '方形']),
                      select(
                          '卡片密度',
                          'libraryCardDensity',
                          ['compact', 'standard', 'comfortable'],
                          ['紧凑', '标准', '宽松']),
                      toggle('曲目编号', 'detailShowTrackNumber'),
                      toggle('编码信息', 'detailShowComposer'),
                      range('宽屏头图占比 %', 'detailTwoPaneHeaderPercent', 30, 48),
                      Text('网格列数 ${p.libraryColumns}'),
                      Slider(
                          value: p.libraryColumns.toDouble(),
                          min: 3,
                          max: 6,
                          divisions: 3,
                          onChanged: (v) =>
                              c.patch({'libraryColumns': v.round()})),
                      select('网格间距', 'librarySpacing',
                          ['compact', 'normal', 'loose'], ['紧凑', '正常', '宽松']),
                      toggle('网格文字居中', 'centerGridText'),
                      toggle('显示项目数量', 'showItemCounts'),
                      select(
                          '详情页页眉',
                          'detailHeaderStyle',
                          ['standard', 'compact', 'immersive'],
                          ['标准', '紧凑', '沉浸大图']),
                      toggle('详情页动态取色', 'detailDynamicColor'),
                      const Text('默认生成封面 / 头像样式'),
                      Wrap(spacing: 12, runSpacing: 12, children: [
                        for (final style in generatedArtStyles)
                          SizedBox(
                              width: 140,
                              child: InkWell(
                                  onTap: () =>
                                      c.patch({'generatedArtStyle': style}),
                                  child: Column(children: [
                                    GeneratedArtwork(
                                        style: style,
                                        seed: colors.accent,
                                        title: '音乐'),
                                    Text(artworkStyleLabels[style]!),
                                    if (p.generatedArtStyle == style)
                                      const Icon(Icons.check_circle)
                                  ])))
                      ])
                    ])
                ]))
          ]);
        });
  }
}

class _PresetCard extends StatelessWidget {
  final BuiltInThemePreset preset;
  final bool selected;
  final VoidCallback onTap;
  const _PresetCard(
      {required this.preset, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(
        UiProfileController.instance.profile.cornerRadius);
    return SizedBox(
        width: 280,
        child: Material(
            color: selected
                ? theme.colorScheme.secondaryContainer
                : theme.colorScheme.surfaceContainer,
            borderRadius: radius,
            child: InkWell(
                key: ValueKey('preset-${preset.id}'),
                onTap: onTap,
                borderRadius: radius,
                child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outlineVariant)),
                    child: Row(children: [
                      Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                              color: preset.previewColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: theme.colorScheme.outlineVariant))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(preset.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(preset.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant))
                          ]))
                    ])))));
  }
}
