import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/ui_profile.dart';
import '../bridge/pipe_client.dart';
import '../theme/symfonium_theme.dart';
import 'symfonium_widgets.dart';

const artworkStyleLabels = {
  'uappElevated': 'UAPP 浮雕四宫格',
  'classicQuad': '经典无缝四宫格',
  'vinylFan': '唱片叠层',
  'minimalMono': '极简单封聚焦'
};

class GeneratedArtwork extends StatelessWidget {
  final String style, title;
  final List<Widget> images;
  final Color seed;
  const GeneratedArtwork(
      {super.key,
      required this.style,
      this.images = const [],
      this.title = '音乐',
      this.seed = const Color(0xff5b8cff)});
  @override
  Widget build(BuildContext context) {
    Widget image(int i) => images.isEmpty
        ? ColoredBox(
            color: Color.lerp(seed, Colors.black, (i % 4) * 0.16)!,
            child: Center(
                child: Icon(Icons.music_note,
                    color: Colors.white.withValues(alpha: 0.8))))
        : images[i % images.length];
    Widget tile(int i) =>
        ClipRRect(borderRadius: BorderRadius.circular(8), child: image(i));
    // 单张封面时直接铺满单图，避免把同一张封面重复拼贴成 4 格。
    if (images.length == 1 && style != 'minimalMono') {
      return AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: images.first,
        ),
      );
    }
    Widget classicLayout() {
      final n = images.isEmpty ? 4 : images.length;
      if (n == 2) {
        return Row(children: [
          Expanded(child: image(0)),
          Expanded(child: image(1)),
        ]);
      }
      if (n == 3) {
        return Row(children: [
          Expanded(child: image(0)),
          Expanded(
              child: Column(children: [
            Expanded(child: image(1)),
            Expanded(child: image(2)),
          ])),
        ]);
      }
      return Column(children: [
        for (int r = 0; r < 2; r++)
          Expanded(
              child: Row(children: [
            for (int c = 0; c < 2; c++) Expanded(child: image(r * 2 + c))
          ]))
      ]);
    }

    // UAPP 叠层逻辑：底层完整铺满第 1 张封面，其余不重复封面依次带阴影叠放上去。
    Widget uappStack() {
      final count = images.isEmpty ? 4 : images.length.clamp(1, 4);
      return LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final h = c.maxHeight;
        final overlays = count - 1;
        return Stack(fit: StackFit.expand, children: [
          image(0),
          ColoredBox(color: Colors.black.withValues(alpha: 0.16)),
          for (int i = 1; i < count; i++)
            Positioned(
              left: w * (0.06 + (i - 1) * (0.24 / (overlays < 1 ? 1 : overlays))),
              top: h * (0.06 + (i - 1) * (0.24 / (overlays < 1 ? 1 : overlays))),
              width: w * (0.76 - (i - 1) * 0.04),
              height: h * (0.76 - (i - 1) * 0.04),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                        color: Colors.black54,
                        blurRadius: 10,
                        offset: Offset(2, 4))
                  ],
                ),
                child: tile(i),
              ),
            ),
        ]);
      });
    }

    final fanCount = images.isEmpty ? 3 : images.length.clamp(1, 3);
    return AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: switch (style) {
              'classicQuad' => classicLayout(),
              'vinylFan' => LayoutBuilder(
                  builder: (context, c) => Stack(children: [
                        for (int i = fanCount - 1; i >= 0; i--)
                          Positioned(
                              left: c.maxWidth * (0.08 + i * 0.10),
                              top: c.maxHeight * (0.08 + i * 0.10),
                              width: c.maxWidth * 0.65,
                              height: c.maxHeight * 0.65,
                              child: Transform.rotate(
                                  angle: (i - 1) * 0.12,
                                  child: DecoratedBox(
                                      decoration: const BoxDecoration(
                                          boxShadow: [
                                            BoxShadow(
                                                color: Colors.black54,
                                                blurRadius: 10,
                                                offset: Offset(3, 5))
                                          ]),
                                      child: tile(i))))
                      ])),
              'minimalMono' => DecoratedBox(
                  decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                    seed,
                    Color.lerp(seed, Colors.black, 0.6)!
                  ])),
                  child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: images.isEmpty
                          ? Center(
                              child: Text(
                                  title.isEmpty ? '♪' : title.characters.first,
                                  style: const TextStyle(
                                      fontSize: 48, color: Colors.white)))
                          : tile(0))),
              _ => uappStack()
            }));
  }
}

/// Uses the same crop transform for the editor and all persisted thumbnails.
class CustomArtworkImage extends StatelessWidget {
  final Map data;
  const CustomArtworkImage({super.key, required this.data});
  @override
  Widget build(BuildContext context) {
    Widget fallback() => const ColoredBox(
        color: Color(0xff354b7a),
        child: Center(child: Icon(Icons.broken_image_outlined)));
    final location = '${data['location'] ?? ''}';
    if (location.isEmpty) return fallback();
    final image = data['source'] == 'file'
        ? Image.file(File(location),
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback())
        : Image.network(location,
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback());
    return ClipRect(
        child: LayoutBuilder(
            builder: (context, c) => Transform.translate(
                offset: Offset(
                    (data['x'] as num? ?? 0).toDouble() * c.maxWidth / 2,
                    (data['y'] as num? ?? 0).toDouble() * c.maxHeight / 2),
                child: Transform.scale(
                    scale: (data['zoom'] as num? ?? 1).toDouble(),
                    child: SizedBox.expand(child: image)))));
  }
}

class ProfileArtwork extends StatelessWidget {
  final String artworkId, title;
  final List<String> trackIds;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  const ProfileArtwork(
      {super.key,
      required this.artworkId,
      required this.title,
      required this.trackIds,
      required this.client,
      required this.palette});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: UiProfileController.instance,
      builder: (context, _) {
        final p = UiProfileController.instance.profile;
        final data = p.artworkOverrides[artworkId] as Map?;
        if (data != null && data['source'] != 'generated')
          return CustomArtworkImage(data: data);
        return GeneratedArtwork(
            style: data?['style'] ?? p.generatedArtStyle,
            title: title,
            seed: palette.accent,
            images: trackIds
                .toSet()
                .take(4)
                .map((id) => CoverImage(
                    client: client, trackId: id, palette: palette, radius: 0))
                .toList());
      });
}

Future<void> showArtworkEditorDialog(BuildContext context,
        {required String artworkId,
        required String title,
        List<Widget> images = const [],
        UiProfileController? controller}) =>
    showDialog<void>(
        context: context,
        builder: (_) => _ArtworkEditor(
            artworkId: artworkId,
            title: title,
            images: images,
            controller: controller ?? UiProfileController.instance));

class _ArtworkEditor extends StatefulWidget {
  final String artworkId, title;
  final List<Widget> images;
  final UiProfileController controller;
  const _ArtworkEditor(
      {required this.artworkId,
      required this.title,
      required this.images,
      required this.controller});
  @override
  State<_ArtworkEditor> createState() => _ArtworkEditorState();
}

class _ArtworkEditorState extends State<_ArtworkEditor> {
  final path = TextEditingController(), url = TextEditingController();
  int source = 0;
  double zoom = 1, x = 0, y = 0;
  late String style;
  String? error;
  @override
  void initState() {
    super.initState();
    final d =
        widget.controller.profile.artworkOverrides[widget.artworkId] as Map?;
    style = d?['style'] ?? widget.controller.profile.generatedArtStyle;
    if (d != null) {
      source = switch (d['source']) { 'file' => 1, 'url' => 2, _ => 0 };
      path.text = d['source'] == 'file' ? d['location'] : '';
      url.text = d['source'] == 'url' ? d['location'] : '';
      zoom = (d['zoom'] as num).toDouble();
      x = (d['x'] as num).toDouble();
      y = (d['y'] as num).toDouble();
    }
  }

  @override
  void dispose() {
    path.dispose();
    url.dispose();
    super.dispose();
  }

  Map<String, dynamic> get data => {
        'source': source == 0
            ? 'generated'
            : source == 1
                ? 'file'
                : 'url',
        'style': style,
        'location': source == 1 ? path.text.trim() : url.text.trim(),
        'zoom': zoom,
        'x': x,
        'y': y
      };
  void apply() {
    final d = data;
    if (source == 1 &&
        (!RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false)
                .hasMatch(path.text.trim()) ||
            !File(path.text.trim()).existsSync())) {
      setState(() => error = '请输入存在的 jpg/png/webp 文件路径');
      return;
    }
    final uri = Uri.tryParse(url.text.trim());
    if (source >= 2 &&
        (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty)) {
      setState(() => error = '请输入有效的 HTTP/HTTPS 图片地址');
      return;
    }
    widget.controller.setArtwork(widget.artworkId, d);
    Navigator.pop(context);
  }

  Future<void> search() async {
    final uri =
        Uri.https('www.bing.com', '/images/search', {'q': widget.title});
    try {
      if (Platform.isWindows) {
        await Process.start(
            'rundll32.exe', ['url.dll,FileProtocolHandler', uri.toString()]);
      } else {
        await Process.start('xdg-open', [uri.toString()]);
      }
    } catch (e) {
      if (mounted) setState(() => error = '无法打开浏览器：$e');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text('更改本地缩略图 / 头像 · ${widget.title}'),
          content: SizedBox(
              width: 640,
              height: 530,
              child: SingleChildScrollView(
                  child: Column(children: [
                Wrap(spacing: 8, children: [
                  for (final (i, label)
                      in ['从歌曲生成', '本地图片', '图片 URL', '在线搜索'].indexed)
                    ChoiceChip(
                        label: Text(label),
                        selected: source == i,
                        onSelected: (_) => setState(() {
                              source = i;
                              error = null;
                            }))
                ]),
                const SizedBox(height: 12),
                if (source == 0)
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    for (final s in generatedArtStyles)
                      SizedBox(
                          width: 132,
                          child: InkWell(
                              onTap: () {
                                style = s;
                                apply();
                              },
                              child: Column(children: [
                                GeneratedArtwork(
                                    style: s,
                                    images: widget.images,
                                    title: widget.title),
                                Text(artworkStyleLabels[s]!),
                                if (style == s) const Icon(Icons.check_circle)
                              ])))
                  ]),
                if (source > 0) ...[
                  if (source == 3)
                    FilledButton.tonal(
                        onPressed: search,
                        child: const Text('打开在线图源搜索，然后粘贴图片地址')),
                  TextField(
                      controller: source == 1 ? path : url,
                      decoration: InputDecoration(
                          labelText: source == 1
                              ? '本地 jpg/png/webp 完整路径'
                              : 'HTTP/HTTPS 图片地址'),
                      onChanged: (_) => setState(() {})),
                  const SizedBox(height: 12),
                  SizedBox(
                      width: 210,
                      height: 210,
                      child: CustomArtworkImage(data: data)),
                  for (final (label, value, change, min, max) in <(
                    String,
                    double,
                    ValueChanged<double>,
                    double,
                    double
                  )>[
                    ('缩放', zoom, (v) => setState(() => zoom = v), 1, 3),
                    ('水平偏移', x, (v) => setState(() => x = v), -1, 1),
                    ('垂直偏移', y, (v) => setState(() => y = v), -1, 1)
                  ])
                    Row(children: [
                      SizedBox(width: 80, child: Text(label)),
                      Expanded(
                          child: Slider(
                              value: value,
                              min: min,
                              max: max,
                              onChanged: change))
                    ])
                ],
                if (error != null)
                  Text(error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error))
              ]))),
          actions: [
            TextButton(
                onPressed: () {
                  widget.controller.setArtwork(widget.artworkId, null);
                  Navigator.pop(context);
                },
                child: const Text('移除自定义图像')),
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            FilledButton(onPressed: apply, child: const Text('应用'))
          ]);
}

class ProfileMaterial extends StatelessWidget {
  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  const ProfileMaterial(
      {super.key,
      required this.child,
      required this.color,
      this.borderRadius = const BorderRadius.all(Radius.circular(16))});
  @override
  Widget build(BuildContext context) {
    final mode = UiProfileController.instance.profile.surfaceMaterial;
    final glass = mode == 'liquidGlass';
    Widget surface = Container(
        decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: mode == 'solid'
                ? null
                : Border.all(
                    color: Colors.white.withValues(alpha: glass ? 0.35 : 0.12)),
            gradient: glass
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                        Colors.white.withValues(alpha: 0.16),
                        Colors.white.withValues(alpha: 0.02),
                        Colors.white.withValues(alpha: 0.10)
                      ])
                : null),
        child: Material(
            color: color.withValues(
                alpha: mode == 'solid'
                    ? 1
                    : glass
                        ? 0.65
                        : 0.85),
            child: child));
    if (mode != 'solid')
      surface = BackdropFilter(
          filter: ImageFilter.blur(
              sigmaX: glass ? 20 : 12, sigmaY: glass ? 20 : 12),
          child: surface);
    return ClipRRect(borderRadius: borderRadius, child: surface);
  }
}

/// Tint the detail header from its artwork without changing cached source pixels.
class DetailArtworkBackdrop extends StatefulWidget {
  final Widget child;
  final CelestePipeClient client;
  final String trackId;
  const DetailArtworkBackdrop(
      {super.key,
      required this.child,
      required this.client,
      required this.trackId});
  @override
  State<DetailArtworkBackdrop> createState() => _DetailArtworkBackdropState();
}

class _DetailArtworkBackdropState extends State<DetailArtworkBackdrop> {
  Color? tint;
  bool enabled = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DetailArtworkBackdrop old) {
    super.didUpdateWidget(old);
    if (old.trackId != widget.trackId ||
        enabled != UiProfileController.instance.profile.detailDynamicColor)
      _load();
  }

  Future<void> _load() async {
    enabled = UiProfileController.instance.profile.detailDynamicColor;
    final token = ++revision;
    if (!enabled) {
      tint = null;
      return;
    }
    try {
      final path =
          await widget.client.resolveCoverPath(widget.trackId, size: 240);
      if (path == null || !File(path).existsSync()) return;
      final colors =
          await ColorScheme.fromImageProvider(provider: FileImage(File(path)));
      if (mounted && token == revision) setState(() => tint = colors.primary);
    } catch (_) {/* Artwork fallback remains usable. */}
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        widget.child,
        if (enabled && tint != null)
          DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                tint!.withValues(alpha: 0.38),
                tint!.withValues(alpha: 0.08)
              ])))
      ]);
}
