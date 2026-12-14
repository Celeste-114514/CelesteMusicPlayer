import '../models/ui_profile.dart';
import '../widgets/celeste_dialog.dart';
import 'desktop_lyrics_settings.dart';
import '../widgets/auxiliary_dialogs.dart';
import '../widgets/update_panel.dart';
import '../window/native_file_picker.dart';
import 'inline_choice.dart';
import 'settings_search_index.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/symfonium_widgets.dart';

Future<void> showDesktopLyricSettings(
    BuildContext context, CelestePipeClient client) async {
  await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = UiProfileController.instance;
        final palette = SymfoniumPalette.fromProfile(
            c.profile, MediaQuery.platformBrightnessOf(ctx),
            dynamicCoverSeed: c.dynamicCoverSeed);
        return Dialog(
            backgroundColor: palette.bg,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(c.profile.cornerRadius)),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
                width: 760,
                height: 710,
                child: SettingsSubpage(
                    section: 'desktop',
                    title: '桌面歌词',
                    client: client,
                    palette: palette,
                    onBack: () => Navigator.pop(ctx))));
      });
}

const networkProviders = {
  'webdav': 'WebDAV',
  'baidu': '百度网盘',
  'jellyfin': 'Jellyfin',
  'emby': 'Emby',
  'smb': 'SMB',
  'sshfs': 'SSHFS',
  'subsonic': 'Subsonic'
};

class LyricsSettingsPage extends SettingsSubpage {
  const LyricsSettingsPage(
      {super.key,
      required super.client,
      required super.palette,
      required super.onBack})
      : super(section: 'lyrics', title: '歌词与封面');
}

class MediaSourcesPage extends SettingsSubpage {
  const MediaSourcesPage(
      {super.key,
      required super.client,
      required super.palette,
      required super.onBack})
      : super(section: 'sources', title: '媒体源与曲库');
}

class CacheOnlineSettingsPage extends SettingsSubpage {
  const CacheOnlineSettingsPage(
      {super.key,
      required super.client,
      required super.palette,
      required super.onBack})
      : super(section: 'cache', title: '缓存与在线服务');
}

class GeneralSystemSettingsPage extends SettingsSubpage {
  const GeneralSystemSettingsPage(
      {super.key,
      required super.client,
      required super.palette,
      required super.onBack})
      : super(section: 'system', title: '常规、快捷键与系统');
}

class AdvancedAboutPage extends SettingsSubpage {
  const AdvancedAboutPage(
      {super.key,
      required super.client,
      required super.palette,
      required super.onBack})
      : super(section: 'advanced', title: '关于、更新与诊断');
}

/// The host schema owns labels, ranges, enum values and persistence semantics.
class SettingsSubpage extends StatefulWidget {
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback? onBack;
  final String section, title;
  const SettingsSubpage(
      {super.key,
      required this.client,
      required this.palette,
      required this.onBack,
      required this.section,
      required this.title});
  @override
  State<SettingsSubpage> createState() => _SettingsSubpageState();
}

class _SettingsSubpageState extends State<SettingsSubpage> {
  Map<String, dynamic> snapshot = {},
      sources = {},
      folders = {},
      cache = {},
      hotkeys = {},
      associations = {},
      about = {};
  bool loading = true, busy = false;
  String? error;
  Timer? poll;
  final GlobalKey<UpdatePanelState> _updatePanelKey =
      GlobalKey<UpdatePanelState>();

  @override
  void initState() {
    super.initState();
    reload();
    if (widget.section == 'sources')
      poll =
          Timer.periodic(const Duration(seconds: 3), (_) => refreshSources());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> request(
      String command, Map<String, dynamic> args) async {
    final r = await widget.client.sendCommand(command, args);
    if (r['ok'] != true) throw StateError((r['error'] ?? '操作失败').toString());
    final data = r['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {'result': data};
  }

  Future<Map<String, dynamic>> settings(String op,
          [Map<String, dynamic> args = const {}]) =>
      request('settings', {'operation': op, ...args});
  Future<void> reload() async {
    try {
      final s = await settings('get');
      if (widget.section == 'sources') {
        folders = await settings('folders', {'action': 'list'});
        sources = await request('sources', {'operation': 'list'});
      }
      if (widget.section == 'cache')
        cache = await settings('cache', {'action': 'stats'});
      if (widget.section == 'system') {
        hotkeys = await settings('hotkeys', {'action': 'get'});
        associations = await settings('fileAssoc', {'action': 'get'});
      }
      if (widget.section == 'advanced') about = await settings('about');
      if (mounted)
        setState(() {
          snapshot = s;
          loading = false;
          error = null;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          error = '$e';
        });
    }
  }

  Future<void> refreshSources() async {
    if (busy) return;
    try {
      final s = await request('sources', {'operation': 'list'});
      if (mounted) setState(() => sources = s);
    } catch (_) {/* Keep the last snapshot until a manual refresh. */}
  }

  Future<void> act(Future<dynamic> Function() work,
      {bool showResult = false}) async {
    if (busy) return;
    setState(() => busy = true);
    dynamic result;
    bool ok = false;
    try {
      result = await work();
      ok = true;
      await reload();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (ok && showResult && mounted)
      await showCelesteInfoDialog(context,
          title: '操作结果',
          text: const JsonEncoder.withIndent('  ').convert(result));
  }

  Future<String?> input(String title, String value,
      {bool secret = false}) async {
    return showCelesteInputDialog(context,
        title: title,
        initialValue: value,
        obscureText: secret,
        allowEmpty: true,
        trim: false);
  }

  Future<void> patch(String id, dynamic value) => act(() async {
        final r = await settings('patch', {
          'revision': snapshot['revision'],
          'changes': {id: value}
        });
        if (r['conflict'] == true) throw StateError(r['message'].toString());
      });
  Widget card(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.all(10),
            child: Text(title, style: TextStyle(color: widget.palette.accent))),
        Material(
            color: widget.palette.surfaceHigh,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children))
      ]));
  Widget button(String label, VoidCallback callback, {String? subtitle}) =>
      ListTile(
          title: Text(label),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: busy ? null : callback);
  String clean(dynamic s) => (s ?? '')
      .toString()
      .replaceAll('ECHO', '原生音频')
      .replaceAll('（原生音频 风格）', '');
  Widget field(Map d) {
    final id = '${d['id']}', label = clean(d['label']);
    final value = (snapshot['values'] as Map? ?? {})[id];
    if (d['kind'] == 'bool')
      return SwitchListTile(
          title: Text(label),
          subtitle: Text(clean(d['note'])),
          value: value == true,
          onChanged:
              busy || d['readOnly'] == true ? null : (v) => patch(id, v));
    if (d['kind'] == 'select') {
      final options = (d['options'] as List? ?? [])
          .map((e) => e.toString().split('|'))
          .toList();
      final currentLabel = options
              .where((o) => o.first == value?.toString())
              .map((o) => clean(o.last))
              .firstOrNull ??
          clean(value);
      final note = clean(d['note']);
      return ExpansionTile(
        title: Text(label),
        subtitle: Text(note.isEmpty ? currentLabel : '$currentLabel\n$note'),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          for (final o in options)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 24, right: 16),
              title: Text(clean(o.last)),
              trailing: o.first == value?.toString()
                  ? Icon(Icons.check_rounded,
                      size: 18, color: widget.palette.accent)
                  : null,
              enabled: !busy && d['readOnly'] != true,
              onTap: () => patch(id, o.first),
            ),
        ],
      );
    }
    if (d['kind'] == 'slider') {
      final min = (d['min'] as num?)?.toDouble() ?? 0;
      final max = (d['max'] as num?)?.toDouble() ?? 100;
      final step = (d['step'] as num?)?.toDouble() ?? 1;
      final cur = ((value as num?)?.toDouble() ?? min).clamp(min, max);
      final unit = d['unit'] ?? '';
      final note = clean(d['note']);
      return _InlineSettingSlider(
        label: label,
        note: note,
        unit: '$unit',
        value: cur,
        min: min,
        max: max,
        step: step,
        enabled: !busy && d['readOnly'] != true,
        onCommit: (v) => patch(id, step >= 1 ? v.round() : v),
      );
    }
    if (d['kind'] == 'folder' || d['kind'] == 'file') {
      final currentPath = clean(value);
      final editable = !busy && d['readOnly'] != true;
      return ListTile(
        title: Text(label),
        subtitle: Text([currentPath, clean(d['note'])]
            .where((v) => v.isNotEmpty)
            .join('\n')),
        trailing: currentPath.isEmpty
            ? const Icon(Icons.folder_open)
            : IconButton(
                tooltip: '清空路径',
                onPressed: editable ? () => patch(id, '') : null,
                icon: const Icon(Icons.clear),
              ),
        onTap: editable
            ? () => act(() async {
                  final path = d['kind'] == 'folder'
                      ? await NativeFilePicker.folder(label)
                      : await NativeFilePicker.open(
                          label,
                          id == 'DesktopLyricFontFile'
                              ? ['ttf', 'otf', 'woff', 'woff2']
                              : NativeFilePicker.images);
                  if (path != null && mounted) {
                    final r = await settings('patch', {
                      'revision': snapshot['revision'],
                      'changes': {id: path}
                    });
                    if (r['conflict'] == true)
                      throw StateError(r['message'].toString());
                  }
                })
            : null,
      );
    }
    return button(label, () async {
      final text = await input(label, value?.toString() ?? '');
      if (text == null || !mounted) return;
      await patch(id, text);
    }, subtitle: '${clean(value)} ${d['unit'] ?? ''}\n${clean(d['note'])}');
  }

  Future<void> editSource([Map? source]) async {
    final saved = await showDialog<Map<String, dynamic>>(
        context: context, builder: (_) => _SourceDialog(source: source));
    if (saved != null)
      await act(() => request('sources', {'operation': 'save', ...saved}));
  }

  Future<void> sourceAction(String operation, Map source,
          {bool result = false}) =>
      act(
          () => request(
              'sources', {'operation': operation, 'sourceId': source['id']}),
          showResult: result);
  List<Widget> sourceCards() => [
        card('本地媒体源', [
          for (final f in folders['folders'] as List? ?? [])
            ListTile(
                title: Text('${f['path']}'),
                subtitle:
                    Text(f['exists'] == false ? '目录不存在' : '${f['tracks']} 首曲目'),
                trailing: IconButton(
                    tooltip: '删除媒体源',
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: busy
                        ? null
                        : () async {
                            if (await showCelesteConfirmDialog(context,
                                    title: '删除媒体源？',
                                    message: "从曲库移除 ${f['path']}？音乐文件会保留。",
                                    destructive: true,
                                    confirmLabel: '删除') &&
                                mounted) {
                              await act(() => settings('folders',
                                  {'action': 'remove', 'path': f['path']}));
                            }
                          })),
          button('添加本地媒体源', () async {
            await act(() async {
              final path = await NativeFilePicker.folder('添加本地媒体源');
              if (path != null && mounted)
                await settings('folders', {'action': 'add', 'path': path});
            });
          }),
        ]),
        card('网络音乐源', [
          button('刷新来源状态', reload),
          button('新建网络源', editSource,
              subtitle: networkProviders.values.join(' / ')),
          for (final s in sources['sources'] as List? ?? [])
            ExpansionTile(
                title: Text(
                    '${networkProviders[s['provider']] ?? s['provider']} · ${s['name']}'),
                subtitle: Text(
                    '${s['endpoint']}\n${(s['job'] as Map?)?['running'] == true ? s['job']['phase'] : s['error'] ?? s['lastSync'] ?? '尚未同步'}'),
                trailing: Switch(
                    value: s['enabled'] == true,
                    onChanged: busy ? null : (_) => sourceAction('toggle', s)),
                children: [
                  button('编辑网络源', () => editSource(s)),
                  button('测试连接', () => sourceAction('test', s, result: true)),
                  button('浏览根目录', () => browseSource(s, '')),
                  button('立即同步', () => sourceAction('sync', s)),
                  button('取消同步', () => sourceAction('cancel', s)),
                  if (s['provider'] == 'baidu') ...[
                    button('百度网盘授权', () => sourceAction('authorize', s)),
                    button('提交百度授权码', () async {
                      final code = await input('授权码', '');
                      if (code != null)
                        await act(() => request('sources', {
                              'operation': 'exchange',
                              'sourceId': s['id'],
                              'code': code
                            }));
                    }),
                  ],
                ]),
          button(
              '清空网络缓存',
              () => act(() => request('sources', {'operation': 'clearCache'}),
                  showResult: true)),
        ]),
      ];
  Future<void> browseSource(Map source, String path) => act(() async {
        final data = await request('sources',
            {'operation': 'browse', 'sourceId': source['id'], 'path': path});
        if (!mounted) return;
        final next = await showDialog<String>(
            context: context,
            builder: (c) => CelesteDialog(
                icon: Icons.folder_open,
                title: path.isEmpty ? '根目录' : path,
                content: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final f in data['folders'] as List? ?? [])
                        TextButton(
                            onPressed: () => Navigator.pop(c, '${f['path']}'),
                            child: Text('${f['name']}')),
                      for (final t in data['tracks'] as List? ?? [])
                        Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text('${t['title']}')),
                    ])));
        if (next != null && mounted) {
          setState(() => busy = false);
          await browseSource(source, next);
        }
      });
  List<Widget> cacheCards() => [
        card('缓存与存储', [
          for (final entry in {'cover': '封面缓存', 'transcode': '转码缓存'}.entries)
            button(
                '清理${entry.value}',
                () => act(() async {
                      final r = await settings(
                          'cache', {'action': 'clear', 'kind': entry.key});
                      if (entry.key == 'cover') {
                        widget.client.clearCoverCache(const [], all: true);
                        PaintingBinding.instance.imageCache.clear();
                        PaintingBinding.instance.imageCache.clearLiveImages();
                      }
                      return {'message': r['cleared']};
                    }, showResult: true),
                subtitle: '${(cache[entry.key] as Map?)?['size'] ?? '暂无统计'}'),
          button('清理最近播放', () => act(() => settings('clearRecent'))),
        ]),
        card('账号凭据状态', [
          for (final e in (snapshot['accounts'] as Map? ?? {}).entries.where(
              (e) => e.key.toString().toLowerCase().startsWith('lastfm')))
            ListTile(title: Text('${e.key}'), subtitle: Text(clean(e.value)))
        ]),
      ];
  List<Widget> systemCards() => [
        card('播放窗口与任务栏', [
          for (final action in const {
            'showMini': '打开迷你播放器',
            'showScattered': '打开零散播放器',
            'toggleLyrics': '显示或隐藏桌面歌词',
          }.entries)
            button(action.value,
                () => act(() => request('desktop', {'action': action.key}))),
          button(
              '桌面歌词设置', () => showDesktopLyricSettings(context, widget.client)),
          for (final d in <Map<String, dynamic>>[
            {'id': 'MiniPlayerAlwaysOnTop', 'label': '迷你播放器置顶', 'kind': 'bool'},
            {
              'id': 'OpenMiniPlayerOnStartup',
              'label': '启动时打开迷你播放器',
              'kind': 'bool'
            },
            {'id': 'TaskbarPlayerEnabled', 'label': '任务栏播放条', 'kind': 'bool'},
            {'id': 'ShowTaskbarProgress', 'label': '任务栏显示播放进度', 'kind': 'bool'},
            {
              'id': 'MiniPlayerBackground',
              'label': '迷你播放器底色',
              'kind': 'select',
              'options': ['Cover|跟随封面', 'Dark|深色', 'Frosted|毛玻璃']
            },
            {
              'id': 'ScatteredPlayBackground',
              'label': '零散播放窗口背景',
              'kind': 'select',
              'options': ['Cover|跟随封面', 'Dark|深色', 'Light|浅色', 'Frosted|毛玻璃']
            },
          ])
            if ((snapshot['values'] as Map? ?? {}).containsKey(d['id']) &&
                !(snapshot['defs'] as List? ?? [])
                    .any((v) => v['id'] == d['id']))
              field(d),
        ]),
        card('全局热键', [
          for (final e in (hotkeys['defaults'] as Map? ?? {}).entries)
            ListTile(
                title: Text('${e.key}'),
                subtitle: Text(
                    '${(hotkeys['custom'] as Map? ?? {})[e.key] ?? e.value}'))
        ]),
        card('文件关联', [
          ListTile(
              title: const Text('关联状态'),
              subtitle: Text('${associations['registered'] ?? []}')),
          button(
              '注册音乐文件关联',
              () => act(() => settings('fileAssoc', {'action': 'register'}),
                  showResult: true)),
          button(
              '取消文件关联',
              () => act(() => settings('fileAssoc', {'action': 'unregister'}),
                  showResult: true))
        ]),
      ];
  List<Widget> advancedCards() => [
        card('按分组恢复默认设置', [
          for (final g in (snapshot['groups'] as List? ?? []).where((g) =>
              (snapshot['defs'] as List? ?? [])
                  .any((d) => d['group'] == g['id'])))
            button('恢复 ${clean(g['label'])}', () async {
              final yes = await showCelesteConfirmDialog(context,
                  title: '恢复 ${clean(g['label'])}？',
                  message: '这会覆盖该分组的当前偏好。',
                  confirmLabel: '恢复默认');
              if (yes == true)
                await act(() => settings('reset', {'group': g['id']}));
            })
        ]),
        card('连接与后台', [
          button(
              '连接与后台诊断信息',
              () => act(() => request('diagnostics', {'action': 'status'}),
                  showResult: true)),
          button('导出设置备份到文件', exportPreferences),
          button('从文件恢复设置备份', importPreferences)
        ]),
        Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: UpdatePanel(
                key: _updatePanelKey,
                client: widget.client,
                palette: widget.palette,
                about: about)),
        card('关于与更新', [
          button(
              '关于 Celeste',
              () => showDialog<void>(
                  context: context,
                  builder: (_) => AboutCelesteDialog(
                      version: clean(about['version']).isEmpty
                          ? null
                          : clean(about['version']),
                      client: widget.client))),
          button(
              '快捷键速查',
              () => showDialog<void>(
                  context: context,
                  builder: (_) => const ShortcutsGuideDialog())),
          if ('${about['configDirectory'] ?? ''}'.isNotEmpty)
            ListTile(
                title: const Text('配置目录'),
                subtitle: SelectableText('${about['configDirectory']}')),
          button('在线检查更新', () => _updatePanelKey.currentState?.checkNow())
        ]),
      ];
  Future<void> exportPreferences() => act(() async {
        final path =
            await NativeFilePicker.save('导出设置备份', 'json', 'celeste-settings');
        if (path != null && mounted) {
          final result = await settings('export', {'path': path});
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(clean(result['message']))));
        }
      });

  Future<void> importPreferences() => act(() async {
        final path = await NativeFilePicker.open('恢复设置备份', ['json']);
        if (path != null && mounted) {
          final result = await settings('import', {'path': path});
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(clean(result['message'] ?? '设置备份已恢复'))));
        }
      });

  @override
  Widget build(BuildContext context) {
    final defs = (snapshot['defs'] as List? ?? [])
        .whereType<Map>()
        .where((d) => belongsTo(widget.section, d))
        .toList();
    return Column(children: [
      if (widget.onBack != null)
        SymfoniumSubHeader(
            palette: widget.palette,
            title: widget.title,
            icon: Icons.settings_outlined,
            onBack: widget.onBack),
      if (busy) const LinearProgressIndicator(),
      Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(18), children: [
                  if (error != null)
                    button('读取失败，点击重试', reload, subtitle: error),
                  if (widget.section == 'desktop')
                    DesktopLyricsSettings(
                        client: widget.client,
                        defs: (snapshot['defs'] as List? ?? [])
                            .whereType<Map>()
                            .toList(),
                        field: field,
                        reload: reload),
                  if (widget.section == 'lyrics')
                    button('桌面歌词设置', () async {
                      await showDesktopLyricSettings(context, widget.client);
                      if (mounted) await reload();
                    }, subtitle: '逐字高亮、双语、单曲校准与多屏位置'),
                  if (widget.section == 'sources') ...sourceCards(),
                  for (final group in defs.map((d) => d['group']).toSet())
                    card(
                        clean((snapshot['groups'] as List? ?? [])
                                .whereType<Map>()
                                .where((g) => g['id'] == group)
                                .firstOrNull?['label'] ??
                            group),
                        defs
                            .where((d) => d['group'] == group)
                            .map(field)
                            .toList()),
                  if (widget.section == 'system') ...systemCards(),
                  if (widget.section == 'cache') ...cacheCards(),
                  if (widget.section == 'advanced') ...advancedCards(),
                ]))
    ]);
  }
}

class _SourceDialog extends StatefulWidget {
  final Map? source;
  const _SourceDialog({this.source});
  @override
  State<_SourceDialog> createState() => _SourceDialogState();
}

class _SourceDialogState extends State<_SourceDialog> {
  String? validationError;
  late String provider = widget.source?['provider'] ?? 'webdav';
  late String auth = widget.source?['auth'] ?? 'password';
  late final fields = {
    for (final key in [
      'name',
      'endpoint',
      'root',
      'username',
      'secret',
      'userId',
      'clientId',
      'clientSecret',
      'refreshToken'
    ])
      key: TextEditingController(text: widget.source?[key]?.toString() ?? '')
  };
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mount = provider == 'smb' || provider == 'sshfs';
    final labels = {
      'name': '名称',
      'endpoint': mount ? '完整 UNC / 映射盘 / SSHFS 挂载路径' : '服务器地址（http/https）',
      'root': '根目录',
      'username': '用户名',
      'secret': auth == 'token' ? '访问令牌' : '密码',
      'userId': '用户 ID',
      'clientId': '百度应用 Client ID',
      'clientSecret': '百度应用 Client Secret',
      'refreshToken': '刷新令牌'
    };
    final visible = [
      'name',
      'endpoint',
      'root',
      if (!mount && provider != 'baidu') ...['username', 'secret'],
      if (provider == 'jellyfin' || provider == 'emby') 'userId',
      if (provider == 'baidu') ...['clientId', 'clientSecret', 'refreshToken']
    ];
    return CelesteDialog(
        maxWidth: 560,
        icon: Icons.cloud_outlined,
        title: widget.source == null ? '新建网络源' : '编辑网络源',
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          inlineChoice<String>(
              '来源类型',
              provider,
              networkProviders,
              widget.source != null
                  ? null
                  : (v) => setState(() => provider = v)),
          if (['jellyfin', 'emby'].contains(provider))
            inlineChoice<String>(
                '认证方式',
                auth,
                const {'password': '密码', 'token': '令牌'},
                (v) => setState(() => auth = v)),
          for (final key in visible)
            TextField(
                controller: fields[key],
                obscureText:
                    ['secret', 'clientSecret', 'refreshToken'].contains(key),
                decoration: InputDecoration(
                    suffixIcon: mount && key == 'endpoint'
                        ? IconButton(
                            tooltip: '选择 Windows 文件夹',
                            icon: const Icon(Icons.folder_open),
                            onPressed: () async {
                              try {
                                final path = await NativeFilePicker.folder(
                                    '选择 Windows 文件夹');
                                if (mounted && path != null)
                                  fields[key]!.text = path;
                              } catch (e) {
                                if (mounted)
                                  setState(() => validationError = '$e');
                              }
                            },
                          )
                        : null,
                    labelText: labels[key],
                    helperText:
                        key == 'secret' && widget.source?['hasSecret'] == true
                            ? '留空保留已保存凭据'
                            : null)),
          if (mount) const Text('使用 Windows 已连接的共享目录或 SSHFS 挂载目录。'),
          if (validationError != null)
            Text(validationError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () {
                if (fields['name']!.text.trim().isEmpty ||
                    (provider != 'baidu' &&
                        fields['endpoint']!.text.trim().isEmpty)) {
                  setState(() => validationError = '请填写来源名称和地址');
                  return;
                }
                Navigator.pop(context, <String, dynamic>{
                  if (widget.source != null) 'sourceId': widget.source!['id'],
                  if (widget.source != null)
                    'revision': widget.source!['revision'],
                  'provider': provider,
                  'auth': ['jellyfin', 'emby'].contains(provider)
                      ? auth
                      : 'password',
                  'enabled': widget.source?['enabled'] ?? true,
                  for (final key in visible)
                    key:
                        ['secret', 'clientSecret', 'refreshToken'].contains(key)
                            ? fields[key]!.text
                            : fields[key]!.text.trim(),
                });
              },
              child: const Text('保存'))
        ]);
  }
}

class _InlineSettingSlider extends StatefulWidget {
  final String label, note, unit;
  final double value, min, max, step;
  final bool enabled;
  final ValueChanged<double> onCommit;
  const _InlineSettingSlider({
    required this.label,
    required this.note,
    required this.unit,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.enabled,
    required this.onCommit,
  });

  @override
  State<_InlineSettingSlider> createState() => _InlineSettingSliderState();
}

class _InlineSettingSliderState extends State<_InlineSettingSlider> {
  double? _draft;

  @override
  void didUpdateWidget(covariant _InlineSettingSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _draft = null;
  }

  @override
  Widget build(BuildContext context) {
    final v = (_draft ?? widget.value).clamp(widget.min, widget.max);
    final text = widget.step >= 1
        ? '${v.round()}${widget.unit}'
        : '${v.toStringAsFixed(2)}${widget.unit}';
    final divs = widget.step > 0
        ? ((widget.max - widget.min) / widget.step).round().clamp(1, 500)
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(widget.label)),
            Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
          if (widget.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(widget.note,
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          Slider(
            value: v,
            min: widget.min,
            max: widget.max,
            divisions: divs,
            onChanged:
                widget.enabled ? (n) => setState(() => _draft = n) : null,
            onChangeEnd: widget.enabled
                ? (n) {
                    setState(() => _draft = null);
                    widget.onCommit(n);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
