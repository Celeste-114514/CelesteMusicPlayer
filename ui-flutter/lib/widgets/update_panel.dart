import 'dart:async';

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/ui_profile.dart';
import '../theme/symfonium_theme.dart';
import 'celeste_dialog.dart';

/// 关于与软件更新面板：顶部关于卡片 + 完整更新状态机。
/// 状态唯一真相来自后台 UpdateService：initState 同步一次快照，
/// 之后靠管道 update.status 事件实时刷新（下载进度、校验、就绪、失败）。
class UpdatePanel extends StatefulWidget {
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final Map<String, dynamic> about;
  final Map<String, dynamic>? initialStatus;

  const UpdatePanel({
    super.key,
    required this.client,
    required this.palette,
    required this.about,
    this.initialStatus,
  });

  @override
  State<UpdatePanel> createState() => UpdatePanelState();
}

class UpdatePanelState extends State<UpdatePanel> {
  Map<String, dynamic> _status = const {};
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus ?? const {};
    _sub = widget.client.events.listen((e) {
      if (!mounted) return;
      if (e['kind'] == 'celeste.event' &&
          e['event'] == 'update.status' &&
          e['data'] is Map) {
        setState(() => _status = Map<String, dynamic>.from(e['data'] as Map));
      }
    });
    _send(const {'action': 'status'});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _send(Map<String, dynamic> args) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.client
          .sendCommand('settings', {'operation': 'update', ...args});
      if (!mounted) return;
      if (r['ok'] == true && r['data'] is Map) {
        setState(() => _status = Map<String, dynamic>.from(r['data'] as Map));
      } else if (r['ok'] != true) {
        setState(() => _status = {
              ..._status,
              'stage': 'failed',
              'error': (r['error'] ?? '操作失败').toString(),
            });
      }
    } catch (e) {
      if (mounted) {
        setState(
            () => _status = {..._status, 'stage': 'failed', 'error': '$e'});
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 供宿主页面（关于与更新页的「在线检查更新」入口）直接触发一次检查。
  Future<void> checkNow() => _send(const {'action': 'check'});

  Future<void> _openRelease() =>
      _send({'action': 'openRelease', 'url': _str('releaseUrl')});

  Future<void> _confirmInstall() async {
    final yes = await showCelesteConfirmDialog(context,
        title: '立即重启并安装 ${_latest}？',
        message: '程序会保存设置并退出，更新助手完成安装后自动重启。',
        confirmLabel: '重启并安装');
    if (yes && mounted) await _send(const {'action': 'install'});
  }

  String _str(String key) => (_status[key] ?? '').toString();
  bool _flag(String key) => _status[key] == true;
  int _num(String key) => (_status[key] as num?)?.toInt() ?? 0;

  String get _stage {
    final s = _str('stage');
    if (s.isNotEmpty) return s;
    return switch (_str('status')) {
      'available' || 'unsupported' => 'available',
      'failed' => 'failed',
      _ => 'idle',
    };
  }

  String get _latest {
    final latest = _str('latest');
    return latest.isNotEmpty ? latest : _str('latestTag');
  }

  String get _currentVersion {
    final raw = _str('current').isNotEmpty
        ? _str('current')
        : (widget.about['version'] ?? '').toString();
    if (raw.isEmpty) return '';
    return raw.startsWith('v') || raw.startsWith('V') ? raw : 'v$raw';
  }

  String get _variantText {
    final kind = _str('packageKind');
    if (kind.contains('版')) return kind;
    final variant = _str('variant').isNotEmpty
        ? _str('variant')
        : '${widget.about['variant'] ?? ''}';
    return switch (variant) {
      'sc' => '自包含版',
      'fd' => '框架依赖版',
      _ => kind,
    };
  }

  static String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ListenableBuilder(
        listenable: UiProfileController.instance,
        builder: (context, _) {
          final summary = _str('lastInstallSummary');
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _aboutCard(p),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _installBanner(p, summary),
                ],
                const SizedBox(height: 12),
                _stateCard(p),
              ]);
        });
  }

  Widget _chip(SymfoniumPalette p, String text, {Color? color}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
          color: color ?? p.tonal, borderRadius: BorderRadius.circular(20)),
      child: Text(text,
          style: TextStyle(
              color: p.onBg, fontSize: 11, fontWeight: FontWeight.w600)));

  Widget _aboutCard(SymfoniumPalette p) {
    final version = _currentVersion;
    final variant = _variantText;
    final architecture = _str('architecture');
    return Material(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Column(children: [
              Row(children: [
                Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [p.accent, p.tonal]),
                        borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.music_note_rounded,
                        color: Colors.white, size: 30)),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('Celeste Music Player',
                          style: TextStyle(
                              color: p.onBg,
                              fontSize: 16,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 7),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        if (version.isNotEmpty) _chip(p, version),
                        if (variant.isNotEmpty) _chip(p, variant),
                        if (architecture.isNotEmpty) _chip(p, architecture),
                      ]),
                    ])),
              ]),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('自动检查更新',
                      style: TextStyle(color: p.onBg, fontSize: 14)),
                  subtitle: Text('启动后静默检查一次，不打扰播放',
                      style: TextStyle(color: p.muted, fontSize: 12)),
                  value: UiProfileController.instance.profile.autoCheckUpdates,
                  onChanged: (v) => UiProfileController.instance
                      .patch({'autoCheckUpdates': v})),
            ])));
  }

  Widget _installBanner(SymfoniumPalette p, String summary) {
    final ok = _flag('lastInstallSucceeded');
    final color = ok ? Colors.green : Colors.amber;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
              size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
              child:
                  Text(summary, style: TextStyle(color: p.onBg, fontSize: 12))),
        ]));
  }

  Widget _stateCard(SymfoniumPalette p) {
    return Material(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _stateChildren(p))));
  }

  List<Widget> _stateChildren(SymfoniumPalette p) {
    final stage = _stage;
    switch (stage) {
      case 'checking':
        return [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text('正在连接 GitHub 检查新版本…',
              style: TextStyle(color: p.muted, fontSize: 13)),
        ];
      case 'available':
        final verified = _str('checksum') == 'verified';
        final notes = _str('releaseNotes');
        final canDownload = _flag('canDownload');
        return [
          Text('发现新版本 ${_latest}',
              style: TextStyle(
                  color: p.onBg, fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (_variantText.isNotEmpty) _chip(p, _variantText),
            _chip(p, verified ? '官方 SHA-256 已验证' : '缺少哈希清单，建议手动下载',
                color: (verified ? Colors.green : Colors.amber)
                    .withValues(alpha: 0.18)),
          ]),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('更新说明',
                style: TextStyle(
                    color: p.accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                    child: SelectableText(notes,
                        style: TextStyle(
                            color: p.onBg, fontSize: 12.5, height: 1.5)))),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, children: [
            if (canDownload) ...[
              FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () =>
                          _send(const {'action': 'download', 'async': true}),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('下载更新')),
              TextButton(
                  onPressed: _busy ? null : _openRelease,
                  child: const Text('前往发布页')),
            ] else
              FilledButton.icon(
                  onPressed: _busy ? null : _openRelease,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('前往发布页手动下载')),
          ]),
        ];
      case 'downloading':
        final received = _num('bytesReceived');
        final total = _num('bytesTotal');
        final percent =
            total > 0 ? (received * 100 / total).clamp(0, 100).round() : null;
        return [
          LinearProgressIndicator(value: total > 0 ? received / total : null),
          const SizedBox(height: 12),
          Text(
              total > 0
                  ? '${_mb(received)} MB / ${_mb(total)} MB · $percent%'
                  : '正在下载… ${_mb(received)} MB',
              style: TextStyle(color: p.onBg, fontSize: 13)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
              onPressed: _busy ? null : () => _send(const {'action': 'cancel'}),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text('取消下载')),
        ];
      case 'verifying':
        return [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text('正在校验安装包 SHA-256 完整性…',
              style: TextStyle(color: p.muted, fontSize: 13)),
        ];
      case 'ready':
        return [
          Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Icon(Icons.check_circle_rounded,
                    size: 18, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('新版本 ${_latest} 已下载并校验通过，随时可以安装',
                        style: TextStyle(color: p.onBg, fontSize: 13))),
              ])),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: _busy ? null : _confirmInstall,
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('立即重启并安装')),
            TextButton(
                onPressed:
                    _busy ? null : () => _send(const {'action': 'discard'}),
                child: const Text('放弃安装包')),
          ]),
        ];
      case 'preparing':
      case 'installing':
        return [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text('正在启动更新助手并保存设置，程序即将重启…',
              style: TextStyle(color: p.muted, fontSize: 13)),
        ];
      case 'cancelled':
      case 'failed':
        final error = _str('error');
        final staleTag = _str('lastKnownTag');
        return [
          Row(children: [
            Icon(
                stage == 'cancelled'
                    ? Icons.cancel_outlined
                    : Icons.error_outline_rounded,
                size: 18,
                color: stage == 'cancelled' ? Colors.amber : Colors.redAccent),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    error.isNotEmpty
                        ? error
                        : (stage == 'cancelled' ? '下载已取消' : '更新失败'),
                    style: TextStyle(color: p.onBg, fontSize: 13))),
          ]),
          if (_flag('stale') && staleTag.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('上次发现新版本 $staleTag',
                style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: _busy ? null : checkNow,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重新检查')),
            TextButton(
                onPressed: _busy ? null : _openRelease,
                child: const Text('前往发布页')),
          ]),
        ];
      default:
        final checkedAt = _str('checkedAt');
        return [
          Row(children: [
            const Icon(Icons.verified_rounded, size: 18, color: Colors.green),
            const SizedBox(width: 8),
            Text('当前已是最新版本',
                style: TextStyle(
                    color: p.onBg, fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
          if (checkedAt.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('上次检查 $checkedAt',
                style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: _busy ? null : checkNow,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('检查更新')),
            TextButton(
                onPressed: _busy ? null : _openRelease,
                child: const Text('打开发布页')),
          ]),
        ];
    }
  }
}
