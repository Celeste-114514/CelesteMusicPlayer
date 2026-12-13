import 'dart:io';
import '../window/native_file_picker.dart';
import 'inline_choice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ui_profile.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/artwork_generator.dart';

class InterfaceCustomizerPage extends StatelessWidget {
  final UiProfileController? controller;
  final VoidCallback? onBack;
  const InterfaceCustomizerPage(
      {super.key, this.controller, required this.onBack});
  @override
  Widget build(BuildContext context) {
    final c = controller ?? UiProfileController.instance;
    return ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final p = c.profile;
          Widget card(String title, List<Widget> children) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ProfileMaterial(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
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
                  p.toJson()[key],
                  {
                    for (var i = 0; i < values.length; i++) values[i]: labels[i]
                  },
                  (v) => c.patch({key: v}));
          Widget toggle(String label, String key) => SwitchListTile(
              title: Text(label),
              value: p.toJson()[key],
              onChanged: (v) => c.patch({key: v}));
          Future<void> import() async {
            final input = TextEditingController();
            String? error;
            await showDialog<void>(
                context: context,
                builder: (ctx) => StatefulBuilder(
                    builder: (ctx, set) => AlertDialog(
                            title: const Text('导入界面 JSON'),
                            content: SizedBox(
                                width: 520,
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextField(
                                          controller: input,
                                          maxLines: 10,
                                          decoration: const InputDecoration(
                                              labelText: '粘贴 JSON')),
                                      if (error != null) Text(error!)
                                    ])),
                            actions: [
                              TextButton(
                                  onPressed: () async {
                                    try {
                                      final path = await NativeFilePicker.open(
                                          '导入界面 JSON', ['json']);
                                      if (path == null || !ctx.mounted) return;
                                      final text =
                                          await File(path).readAsString();
                                      if (!ctx.mounted) return;
                                      c.importJson(text);
                                      Navigator.pop(ctx);
                                    } catch (e) {
                                      if (ctx.mounted) set(() => error = '$e');
                                    }
                                  },
                                  child: const Text('导入 JSON 文件')),
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('取消')),
                              FilledButton(
                                  onPressed: () {
                                    try {
                                      c.importJson(input.text);
                                      Navigator.pop(ctx);
                                    } catch (e) {
                                      set(() => error = '$e');
                                    }
                                  },
                                  child: const Text('导入'))
                            ])));
            await Future<void>.delayed(const Duration(milliseconds: 300));
            input.dispose();
          }

          final colors = SymfoniumPalette.fromProfile(
              p, MediaQuery.platformBrightnessOf(context),
              dynamicCoverSeed: c.dynamicCoverSeed);
          return Column(children: [
            if (onBack != null)
              Row(children: [
                IconButton(
                    onPressed: onBack, icon: const Icon(Icons.arrow_back)),
                const Text('自定义与外观')
              ]),
            Expanded(
                child: ListView(padding: const EdgeInsets.all(18), children: [
              if (c.error != null) Text(c.error!),
              card('应用程序样式预设', [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final entry in UiProfile.presets.entries)
                    FilledButton.tonal(
                        onPressed: () => c.update(entry.value),
                        child: Text(entry.key)),
                  TextButton(onPressed: import, child: const Text('导入 JSON')),
                  TextButton(
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: p.encode()));
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('界面 JSON 已复制')));
                      },
                      child: const Text('导出 JSON')),
                  TextButton(
                      onPressed: () async {
                        try {
                          final path = await NativeFilePicker.save(
                              '导出界面 JSON', 'json', 'celeste-interface');
                          if (path != null)
                            await File(path).writeAsString(p.encode());
                        } catch (e) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text('$e')));
                        }
                      },
                      child: const Text('导出 JSON 文件')),
                  TextButton(onPressed: c.reset, child: const Text('恢复默认'))
                ])
              ]),
              card('主题、配色与材质', [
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
                        tooltip: '#${color.toRadixString(16).substring(2)}',
                        onPressed: () => c.patch({
                              'colorSource': 'customSeed',
                              'seedColorValue': color
                            }),
                        icon: Icon(Icons.circle, color: Color(color), size: 30))
                ]),
                TextFormField(
                    key: ValueKey(p.seedColorValue),
                    initialValue: p.seedColorValue
                        .toRadixString(16)
                        .substring(2)
                        .toUpperCase(),
                    decoration: const InputDecoration(labelText: 'Hex 基色（6 位）'),
                    onFieldSubmitted: (v) {
                      final n = int.tryParse(v.replaceAll('#', ''), radix: 16);
                      if (n != null && v.replaceAll('#', '').length == 6)
                        c.patch(
                            {'colorSource': 'customSeed', 'seedColorValue': n});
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
                        'homeSections': list.map((s) => s.toJson()).toList()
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
                                child: inlineChoice<String>(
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
                                                      ? v.copyWith(style: style)
                                                      : v)
                                                  .toJson())
                                              .toList()
                                        }))))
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
              card('媒体库、详情页与正在播放', [
                Text('网格列数 ${p.libraryColumns}'),
                Slider(
                    value: p.libraryColumns.toDouble(),
                    min: 3,
                    max: 6,
                    divisions: 3,
                    onChanged: (v) => c.patch({'libraryColumns': v.round()})),
                select('网格间距', 'librarySpacing', ['compact', 'normal', 'loose'],
                    ['紧凑', '正常', '宽松']),
                toggle('网格文字居中', 'centerGridText'),
                toggle('显示项目数量', 'showItemCounts'),
                select('详情页页眉', 'detailHeaderStyle',
                    ['standard', 'compact', 'immersive'], ['标准', '紧凑', '沉浸大图']),
                toggle('详情页动态取色', 'detailDynamicColor'),
                select('正在播放封面', 'nowPlayingDiscStyle', ['disc', 'square'],
                    ['圆形旋转唱片', '圆角方形封面']),
                const Text('默认生成封面 / 头像样式'),
                Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final style in generatedArtStyles)
                    SizedBox(
                        width: 140,
                        child: InkWell(
                            onTap: () => c.patch({'generatedArtStyle': style}),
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
