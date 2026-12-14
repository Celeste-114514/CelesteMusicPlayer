import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import 'celeste_dialog.dart';

/// 快捷键速查窗：主界面按 F1 或 Ctrl+/ 打开，分三组列出当前真实生效的快捷键。
class ShortcutsGuideDialog extends StatelessWidget {
  const ShortcutsGuideDialog({super.key});

  static const groups = <(String, IconData, List<(String, String)>)>[
    (
      '播放控制',
      Icons.play_circle_outline_rounded,
      [
        ('Space', '播放 / 暂停'),
        ('Ctrl + ←', '上一首'),
        ('Ctrl + →', '下一首'),
      ]
    ),
    (
      '音量控制',
      Icons.volume_up_outlined,
      [
        ('Ctrl + ↑', '音量 +5%（上限 100%）'),
        ('Ctrl + ↓', '音量 -5%（下限 0%）'),
        ('M', '静音 / 恢复静音前音量（输入框内不生效）'),
      ]
    ),
    (
      '全局导航',
      Icons.explore_outlined,
      [
        ('F1 或 Ctrl + /', '打开本快捷键速查窗'),
        ('Ctrl + F', '跳转到搜索页'),
        ('Esc', '关闭沉浸播放页 / 播放队列'),
      ]
    ),
    (
      '标签工作台',
      Icons.sell_outlined,
      [
        ('Ctrl + S', '保存全部标签修改'),
      ]
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CelesteDialog(
        title: '快捷键速查',
        subtitle: '随时按 F1 或 Ctrl+/ 打开',
        icon: Icons.keyboard_outlined,
        maxWidth: 520,
        content:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (title, icon, rows) in groups) ...[
            Row(children: [
              Icon(icon, size: 17, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(title, style: theme.textTheme.titleSmall)
            ]),
            const SizedBox(height: 6),
            for (final (keys, action) in rows)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                                color: theme.colorScheme.outlineVariant)),
                        child: Text(keys,
                            style: theme.textTheme.labelMedium
                                ?.copyWith(fontFamily: 'Consolas'))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(action, style: theme.textTheme.bodyMedium))
                  ])),
            const SizedBox(height: 12)
          ]
        ]),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context), child: const Text('知道了'))
        ]);
  }
}

/// 实时音频链路浮窗：点击底栏音质徽章弹出。
/// 只展示后端确认的读数；拿不到的值显示「—」，不拿源文件规格冒充输出规格。
class AudioStatusDialog extends StatelessWidget {
  final Map<String, dynamic>? readout;
  final Map<String, dynamic>? chain;
  final TrackItem? track;
  final VoidCallback? onOpenDsp;
  const AudioStatusDialog(
      {super.key, this.readout, this.chain, this.track, this.onOpenDsp});

  String get _format {
    final codec = track?.codec ?? '';
    return codec.isEmpty ? '—' : codec.toUpperCase();
  }

  String get _sampleRate {
    final rate = track?.sampleRate ?? 0;
    if (rate <= 0) return '—';
    final khz = rate / 1000.0;
    return khz == khz.roundToDouble()
        ? '${khz.toInt()} kHz'
        : '${khz.toStringAsFixed(1)} kHz';
  }

  String get _bitDepth {
    final bits = track?.bits ?? 0;
    return bits > 0 ? '$bits bit' : '—';
  }

  String _readoutField(String key) {
    final value = readout?[key];
    if (value == null || '$value'.isEmpty) return '—';
    return '$value';
  }

  String get _equalizer {
    final nodes = (chain?['nodes'] as List?) ?? const [];
    for (final node in nodes.whereType<Map>()) {
      final title = '${node['title']}';
      if (title.contains('EQ') || title.contains('均衡')) {
        final state = '${node['stateText'] ?? ''}';
        return state.isEmpty ? '已启用' : state;
      }
    }
    final tags = (chain?['techTags'] as List?) ?? const [];
    for (final tag in tags.whereType<Map>()) {
      final text = '${tag['text']}';
      if (text.contains('均衡器')) return text;
    }
    return chain == null ? '—' : '未启用';
  }

  String get _latency {
    final nodes = (chain?['nodes'] as List?) ?? const [];
    double total = 0;
    var found = false;
    for (final node in nodes.whereType<Map>()) {
      final ms = (node['latencyMs'] as num?)?.toDouble() ?? 0;
      if (ms > 0) {
        total += ms;
        found = true;
      }
    }
    return found ? '${total.toStringAsFixed(1)} ms' : '—';
  }

  String get _buffer {
    final ms = (readout?['bufferMs'] as num?)?.toInt() ?? 0;
    return ms > 0 ? '$ms ms' : '—';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <(String, String)>[
      ('解码格式', _format),
      ('采样率', _sampleRate),
      ('位深', _bitDepth),
      ('输出模式', _readoutField('mode')),
      ('实际输出', _readoutField('deviceFormat')),
      ('均衡器', _equalizer),
      ('输出缓冲', _buffer),
      ('链路处理延迟', _latency),
    ];
    return CelesteDialog(
        title: '实时音频链路',
        subtitle: track == null || track!.title.isEmpty
            ? '未在播放'
            : '${track!.title} · ${track!.displayArtist}',
        icon: Icons.graphic_eq_rounded,
        maxWidth: 480,
        content:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (label, value) in rows)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  SizedBox(
                      width: 128,
                      child: Text(label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant))),
                  Expanded(
                      child: Text(value,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600)))
                ])),
          const SizedBox(height: 6),
          Text('读数来自后台实时链路快照，未确认的值显示「—」。',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          FilledButton.icon(
              onPressed: onOpenDsp,
              icon: const Icon(Icons.tune_rounded, size: 17),
              label: const Text('打开音效处理'))
        ]);
  }
}

/// 关于 Celeste：标识、版本、桌面引擎简介与开源许可声明。
class AboutCelesteDialog extends StatefulWidget {
  final String? version;
  final CelestePipeClient? client;
  final VoidCallback? onOpenUpdate;
  const AboutCelesteDialog(
      {super.key, this.version, this.client, this.onOpenUpdate});

  @override
  State<AboutCelesteDialog> createState() => _AboutCelesteDialogState();
}

class _AboutCelesteDialogState extends State<AboutCelesteDialog> {
  bool _checking = false;
  String? _summary;

  Future<void> _check() async {
    final client = widget.client;
    if (client == null || _checking) return;
    setState(() {
      _checking = true;
      _summary = null;
    });
    try {
      final r = await client
          .sendCommand('settings', {'operation': 'update', 'action': 'check'});
      if (!mounted) return;
      if (r['ok'] == true && r['data'] is Map) {
        final d = Map<String, dynamic>.from(r['data'] as Map);
        final latest = (d['latest'] ?? d['latestTag'] ?? '').toString();
        final failed = d['stage'] == 'failed' || d['status'] == 'failed';
        setState(() => _summary = failed
            ? '检查失败：${d['error'] ?? '网络异常'}'
            : d['hasUpdate'] == true && latest.isNotEmpty
                ? '发现新版本 $latest，可到设置 → 关于与更新页下载安装。'
                : '当前已是最新版本。');
      } else {
        setState(() => _summary = '检查失败：${r['error'] ?? '后台未连接'}');
      }
    } catch (e) {
      if (mounted) setState(() => _summary = '检查失败：$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final version = widget.version;
    return CelesteDialog(
        title: '关于 Celeste',
        subtitle: 'Windows 桌面 HiFi 音乐播放器',
        icon: Icons.music_note_rounded,
        maxWidth: 500,
        content:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          theme.colorScheme.primary,
                          theme.colorScheme.tertiary
                        ]),
                    borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.music_note_rounded,
                    color: Colors.white, size: 30)),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Celeste Music Player',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(
                      version == null || version!.isEmpty
                          ? '桌面版'
                          : '版本 $version',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
                ]))
          ]),
          const SizedBox(height: 16),
          Text('桌面引擎', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
              'Flutter Windows 原生界面（Symfonium Material 3 设计语言），'
              '通过本机命名管道桥接 C# 无窗口后台：SQLite 统一元数据曲库、'
              '原生音频宿主与 DSP 音效处理，支持 WASAPI / ASIO 与 DSD 输出。',
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.6)),
          const SizedBox(height: 14),
          Text('开源许可', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
              'Celeste 基于开源生态构建：Flutter（BSD-3-Clause）、'
              '.NET（MIT）与 SQLite（公有领域）。'
              '界面设计参考 Symfonium 的 Material 3 布局思路，'
              '不包含其任何代码或资源。曲目版权归各自权利人所有。',
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.6)),
          if (_checking) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(),
          ],
          if (_summary != null) ...[
            const SizedBox(height: 12),
            Text(_summary!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.primary))
          ]
        ]),
        actions: [
          if (widget.onOpenUpdate != null)
            TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onOpenUpdate!();
                },
                icon: const Icon(Icons.system_update_alt_rounded, size: 17),
                label: const Text('检查更新'))
          else if (widget.client != null)
            TextButton.icon(
                onPressed: _checking ? null : _check,
                icon: const Icon(Icons.system_update_alt_rounded, size: 17),
                label: const Text('检查更新')),
          FilledButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭'))
        ]);
  }
}
