import 'dart:io';
import '../window/native_file_picker.dart';
import 'inline_choice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ui_profile.dart';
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
  String message = '';
  String? appliedPresetId;
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller ?? UiProfileController.instance;
    return ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final p = c.profile;
          final data = p.toJson();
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
                                      padding:
                                          const EdgeInsets.only(right: 10),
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
                    padding: const EdgeInsets.all(18),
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
                      Text('动效速度 ${p.motionSpeed.toStringAsFixed(1)}×'),
                      Slider(
                          value: p.motionSpeed,
                          min: 0.5,
                          max: 1.5,
                          divisions: 10,
                          onChanged: (v) => c.patch({'motionSpeed': v})),
                      toggle('减弱动态效果', 'reducedMotion')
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
                  if (tab == 2)
                    card('播放控件', [
                      select('底栏布局模式', 'miniBarLayout', [
                        'pcStandard',
                        'topProgress',
                        'symfoniumCompact'
                      ], [
                        'PC 标准三段式',
                        '顶部通栏进度条',
                        'Symfonium 极简胶囊'
                      ]),
                      toggle('悬浮胶囊底栏', 'miniBarFloating'),
                      range('底栏圆角', 'miniBarCornerRadius', 8, 32),
                      select('进度条', 'seekBarStyle',
                          ['basic', 'wave', 'waveform'], ['基础', '波浪', '波形']),
                      toggle('封面旋转', 'nowPlayingCoverRotate'),
                      range('封面圆角 %', 'nowPlayingCoverRadius', 0, 50),
                      range('背景模糊', 'nowPlayingBgBlur', 0, 100),
                      toggle('显示音质徽章', 'showAudioQualityBadge')
                    ]),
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
        width: 216,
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
                                    color:
                                        theme.colorScheme.onSurfaceVariant))
                          ]))
                    ])))));
  }
}
