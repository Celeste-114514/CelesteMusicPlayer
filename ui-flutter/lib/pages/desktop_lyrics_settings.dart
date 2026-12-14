import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../window/native_file_picker.dart';
import 'desktop_lrc_editor.dart';

class DesktopLyricsSettings extends StatefulWidget {
  const DesktopLyricsSettings(
      {super.key,
      required this.client,
      required this.defs,
      required this.field,
      required this.reload});
  final CelestePipeClient client;
  final List<Map> defs;
  final Widget Function(Map) field;
  final Future<void> Function() reload;

  @override
  State<DesktopLyricsSettings> createState() => _DesktopLyricsSettingsState();
}

class _DesktopLyricsSettingsState extends State<DesktopLyricsSettings> {
  static const tabs = ['外观', '排版', '同步', '歌词源', '窗口'];
  static const groups = [
    [
      'ColorMode',
      'PlayedColor',
      'UnplayedColor',
      'GradientStart',
      'GradientEnd',
      'OutlineColor',
      'OutlineWidth',
      'ShadowStrength',
      'Opacity',
      'ShowBackgroundBar',
      'BackgroundColor'
    ],
    [
      'FontSize',
      'SecondaryFontSize',
      'FontFamily',
      'FontFile',
      'Direction',
      'Align',
      'LineSpacing',
      'VisibleLines',
      'Scale',
      'ShowRomanization',
      'HideTranslation'
    ],
    ['LyricOffsetMs'],
    <String>[],
    [
      'HideWithoutLyric',
      'HideWhenPaused',
      'LockOnStart',
      'ClickThrough',
      'ShowUnlockWhenLocked'
    ],
  ];
  int tab = 0;
  Map<String, dynamic> state = {};
  bool busy = false;
  String? error;
  StreamSubscription<Map<String, dynamic>>? subscription;

  @override
  void initState() {
    super.initState();
    command('lyricState');
    subscription = widget.client.events.listen((event) {
      final next = event['state'];
      if (!busy &&
          mounted &&
          event['kind'] == 'celeste.state' &&
          next is Map &&
          (next['trackId'] != state['trackId'] ||
              next['desktopLyrics'] != state['desktopLyrics'] ||
              next['desktopLyricsLocked'] != state['desktopLyricsLocked'])) {
        command('lyricState');
      }
    });
  }

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  Future<void> command(String action,
      [Map<String, dynamic> data = const {}]) async {
    if (!mounted || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final reply = await widget.client
          .sendCommand('desktop', {'action': action, ...data});
      if (reply['ok'] != true)
        throw StateError(reply['error']?.toString() ?? '操作失败');
      if (mounted) state = Map<String, dynamic>.from(reply['data'] as Map);
      if (mounted && action == 'toggleLyrics') await widget.reload();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void change(String key, dynamic value) {
    command('lyricOptions', {key: value, 'trackId': state['trackId']});
  }

  Future<Map> editorAction(String track, String op, [double? seconds]) async {
    final reply = await widget.client.sendCommand('desktop', {
      'action': 'editor',
      'operation': op,
      'trackId': track,
      if (seconds != null) 'seconds': seconds
    });
    if (reply['ok'] != true)
      throw StateError(reply['error']?.toString() ?? '校准失败');
    return reply['data'] as Map;
  }

  Future<void> useLrc(String source) async {
    final track = state['trackId'] as String;
    try {
      String? text;
      if (source == 'file') {
        final path = await NativeFilePicker.open('选择同步歌词', ['lrc']);
        if (path == null) return;
        final file = File(path);
        if (await file.length() > 768000) throw StateError('歌词文件过大');
        text = await file.readAsString();
      } else {
        final current = (await editorAction(track, 'read'))['text'] as String;
        if (!mounted) return;
        if (source == 'save') {
          if (current.trim().isEmpty) throw StateError('没有可以导出的歌词');
          final path =
              await NativeFilePicker.save('另存桌面歌词', 'lrc', 'Celeste.lrc');
          if (path != null)
            await File(path).writeAsString(current, flush: true);
          return;
        }
        text = await editDesktopLrc(context,
            initialText: source == 'paste' ? '' : current,
            readPosition: () async =>
                ((await editorAction(track, 'time'))['seconds'] as num)
                    .toDouble(),
            seek: (seconds) async {
              await editorAction(track, 'seek', seconds);
            },
            togglePlay: () async {
              await editorAction(track, 'play');
            });
      }
      if (text == null || text.trim().isEmpty || !mounted) return;
      await command('useLrc', {'trackId': track, 'text': text});
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Widget choices(String title, String key, Map<dynamic, String> options) =>
      ListTile(
          title: Text(title),
          subtitle: Wrap(spacing: 8, children: [
            for (final entry in options.entries)
              ChoiceChip(
                  label: Text(entry.value),
                  selected: state[key[0].toLowerCase() + key.substring(1)] ==
                      entry.key,
                  onSelected: busy ? null : (_) => change(key, entry.key))
          ]));

  Widget flag(String title, String key) => SwitchListTile(
      title: Text(title),
      value: state[key[0].toLowerCase() + key.substring(1)] == true,
      onChanged: busy ? null : (v) => change(key, v));

  @override
  Widget build(BuildContext context) {
    final on = state['desktopLyrics'] == true;
    final track = (state['trackId'] ?? '').toString().isNotEmpty;
    final offset = state['offset'] as int? ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile(
          title: const Text('桌面歌词'),
          subtitle: Text(state['title'] ?? '未在播放',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          value: on,
          onChanged: busy ? null : (_) => command('toggleLyrics')),
      if (state['desktopLyricsLocked'] == true)
        ListTile(
            leading: const Icon(Icons.lock_open),
            title: const Text('解锁桌面歌词'),
            onTap: () => command('unlockLyrics')),
      if (error != null)
        ListTile(
            title: Text(error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            trailing: IconButton(
                onPressed: () => command('lyricState'),
                icon: const Icon(Icons.refresh))),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Wrap(spacing: 8, children: [
            for (int i = 0; i < tabs.length; i++)
              ChoiceChip(
                  label: Text(tabs[i]),
                  selected: tab == i,
                  onSelected: (_) => setState(() => tab = i))
          ])),
      if (tab == 0)
        choices(
            '高亮方式', 'Highlight', {'word': '逐字', 'line': '逐行', 'static': '静态'}),
      if (tab == 1) ...[
        flag('加粗原文', 'Bold'),
        choices('副行内容', 'Secondary', {
          'translation': '译文优先',
          'roman': '音译',
          'next': '下一句',
          'previous': '上一句',
          'none': '无'
        }),
      ],
      if (tab == 2)
        ListTile(
            title: Text('本曲偏移  ${(offset / 1000).toStringAsFixed(2)} 秒'),
            subtitle:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(track ? '按曲目单独保存，与下方全局偏移叠加。' : '请先选择一首歌曲。'),
              Wrap(spacing: 10, children: [
                for (final entry in {
                  '提前 0.1 秒': offset - 100,
                  '延后 0.1 秒': offset + 100,
                  '归零': 0
                }.entries)
                  OutlinedButton(
                      onPressed: busy || !track
                          ? null
                          : () => change('offset', entry.value),
                      child: Text(entry.key))
              ])
            ])),
      if (tab == 2 || tab == 3)
        Wrap(spacing: 10, children: [
          FilledButton.tonalIcon(
              onPressed: track ? () => useLrc('edit') : null,
              icon: const Icon(Icons.lyrics_outlined),
              label: const Text('编辑与逐句校准')),
          TextButton.icon(
              onPressed: track ? () => useLrc('save') : null,
              icon: const Icon(Icons.save_alt),
              label: const Text('另存 LRC')),
        ]),
      if (tab == 3) ...[
        ListTile(
            title: Text(state['custom'] == true ? '本次临时歌词' : '自动匹配歌词'),
            subtitle:
                const Text('使用本地或内嵌歌词。可为当前歌曲临时指定 UTF-8 格式的 LRC，原文件保持不变。')),
        Wrap(spacing: 10, children: [
          FilledButton.tonal(
              onPressed: track ? () => useLrc('file') : null,
              child: const Text('选择 LRC')),
          FilledButton.tonal(
              onPressed: track ? () => useLrc('paste') : null,
              child: const Text('粘贴歌词')),
          TextButton(
              onPressed: state['custom'] == true
                  ? () => command(
                      'useLrc', {'trackId': state['trackId'], 'text': ''})
                  : null,
              child: const Text('恢复自动匹配')),
        ]),
      ],
      if (tab == 4) ...[
        flag('保持置顶', 'Topmost'),
        flag('全屏应用运行时隐藏', 'HideFullscreen'),
        choices('目标屏幕', 'Monitor', {
          -1: '跟随窗口',
          for (int i = 0; i < (state['screens'] ?? 1); i++) i: '显示器 ${i + 1}'
        }),
        ListTile(
            title: const Text('屏幕停靠位置'),
            subtitle: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                    width: 156,
                    child: Wrap(children: [
                      for (int i = 0; i < 9; i++)
                        IconButton(
                            tooltip: const [
                              '左上',
                              '上方',
                              '右上',
                              '左侧',
                              '居中',
                              '右侧',
                              '左下',
                              '下方',
                              '右下'
                            ][i],
                            onPressed: on
                                ? () => command('position', {'slot': i})
                                : null,
                            icon: Icon(const [
                              Icons.north_west,
                              Icons.north,
                              Icons.north_east,
                              Icons.west,
                              Icons.center_focus_strong,
                              Icons.east,
                              Icons.south_west,
                              Icons.south,
                              Icons.south_east
                            ][i]))
                    ])))),
      ],
      for (final suffix in groups[tab])
        for (final def in widget.defs)
          if (def['id'] ==
              (suffix == 'LyricOffsetMs' ? suffix : 'DesktopLyric$suffix'))
            widget.field(def),
    ]);
  }
}
