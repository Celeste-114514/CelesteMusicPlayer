import 'inline_choice.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import 'audio_dsp_widgets.dart';

class AudioSettingsPage extends StatefulWidget {
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpenDsp;
  final VoidCallback? onBack;
  const AudioSettingsPage(
      {super.key,
      required this.client,
      required this.palette,
      required this.onOpenDsp,
      this.onBack});
  @override
  State<AudioSettingsPage> createState() => _AudioSettingsPageState();
}

class _AudioSettingsPageState extends State<AudioSettingsPage> {
  Map<String, dynamic> settings = {}, chain = {}, prefs = {};
  bool busy = true, polling = false;
  String? error;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    if (busy || polling) return;
    polling = true;
    try {
      final v = await audioRequest(widget.client, 'audioChain');
      if (mounted) setState(() => chain = v);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      polling = false;
    }
  }

  Future<void> load() async {
    if (mounted) setState(() => busy = true);
    try {
      final a = await audioRequest(
          widget.client, 'audioSettings', {'operation': 'get'});
      final b =
          await audioRequest(widget.client, 'audioPrefs', {'operation': 'get'});
      final c = await audioRequest(widget.client, 'audioChain');
      if (mounted)
        setState(() {
          settings = a;
          prefs = b;
          chain = c;
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(String op,
      [Map<String, dynamic> args = const {}, bool preference = false]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await audioRequest(
          widget.client,
          preference ? 'audioPrefs' : 'audioSettings',
          {'operation': op, ...args});
      if (mounted)
        setState(() {
          if (preference) {
            prefs = data;
          } else {
            settings = data;
          }
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
    await poll();
  }

  void pref(String name, dynamic value) =>
      change('set', {'name': name, 'value': value}, true);
  Widget toggle(String label, bool value, ValueChanged<bool> callback) =>
      SwitchListTile(
          title: Text(label), value: value, onChanged: busy ? null : callback);
  Widget preferenceToggle(String name, String label) =>
      toggle(label, prefs[name] == true, (v) => pref(name, v));
  @override
  Widget build(BuildContext context) {
    String display(String text) => text.replaceAll('ECHO', '原生音频');
    final p = widget.palette;
    final mode = settings['selectedMode']?.toString() ?? 'Shared';
    return Material(
        color: p.bg,
        child: ListView(padding: const EdgeInsets.all(18), children: [
          Row(children: [
            if (widget.onBack != null)
              IconButton(
                  onPressed: widget.onBack, icon: const Icon(Icons.arrow_back)),
            if (widget.onBack == null)
              const Spacer()
            else
              const Expanded(
                  child: Text('播放与音频输出', style: TextStyle(fontSize: 24))),
            IconButton(
                tooltip: '刷新音频状态',
                onPressed: busy ? null : load,
                icon: const Icon(Icons.refresh))
          ]),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(display(error!),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          AudioCard(palette: p, title: '实时音频信号链路', children: [
            Chip(
                label: Text(chain['bitPerfectConfirmed'] == true
                    ? (chain['bitPerfect'] == true
                        ? 'Bit-Perfect · 已确认'
                        : 'Bit-Perfect · 未达成')
                    : 'Bit-Perfect · 待确认')),
            Text(display('${chain['verdictReason'] ?? '等待后端确认'}')),
            Text(display('${chain['summaryLine'] ?? '—'}')),
            const SizedBox(height: 12),
            SizedBox(
                height: 140,
                child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: audioRows(chain['nodes']).map((n) {
                      final color = switch (n['state']) {
                        'active' => Colors.green,
                        'bypassed' => p.accent,
                        'standby' => Colors.orange,
                        _ => p.muted
                      };
                      return Container(
                          width: 220,
                          margin: const EdgeInsets.only(right: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              border: Border.all(color: color),
                              borderRadius: BorderRadius.circular(14)),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(display('${n['title']}'),
                                    style: TextStyle(
                                        color: color,
                                        fontWeight: FontWeight.bold)),
                                Text(display('${n['stateText'] ?? ''}')),
                                Text(display('${n['detail'] ?? ''}')),
                                if (n['latencyMs'] != null)
                                  Text('${n['latencyMs']} ms')
                              ]));
                    }).toList())),
            ExpansionTile(title: const Text('详细技术字段与诊断'), children: [
              for (final key in ['fields', 'dacFields', 'stabilityFields'])
                ...audioRows(chain[key]).map((f) => ListTile(
                    title: Text(display('${f['label']}: ${f['value'] ?? '—'}')),
                    subtitle: Text(display('${f['note'] ?? ''}')))),
              ...audioRows(chain['diagnostics']).map((d) => ListTile(
                  title: Text(display('${d['category']} · ${d['title']}')),
                  subtitle: Text(display('${d['reason']}\n${d['advice']}')))),
            ]),
          ]),
          AudioCard(palette: p, title: '输出设备与模式', children: [
            Wrap(
                spacing: 8,
                children: {
                  'Shared': 'WASAPI 共享',
                  'WasapiExclusive': 'WASAPI 独占',
                  'Asio': 'ASIO'
                }
                    .entries
                    .map((e) => ChoiceChip(
                        label: Text(e.value),
                        selected: mode == e.key,
                        onSelected: busy
                            ? null
                            : (_) => change('setMode', {'mode': e.key})))
                    .toList()),
            inlineChoice<String>(
                '输出设备',
                settings['selectedDeviceId']?.toString(),
                {
                  for (final d in audioRows(settings['devices']))
                    '${d['id']}': display('${d['name']}')
                },
                busy
                    ? null
                    : (v) =>
                        change('setDevice', {'mode': mode, 'deviceId': v})),
            TextButton.icon(
                onPressed: busy ? null : () => change('refresh'),
                icon: const Icon(Icons.refresh),
                label: const Text('刷新设备')),
            preferenceToggle('EchoNativePlayback', '原生音频引擎'),
            preferenceToggle('StreamingPlayback', '流式解码起播'),
            preferenceToggle('HiFiSoftwareVolume', 'HiFi 软件音量'),
            AudioSlider(
                label: '输出缓冲 (ms)',
                value: audioNumber(prefs['OutputBufferMs'], 100),
                min: 20,
                max: 500,
                step: 10,
                enabled: !busy,
                onCommit: (v) => pref('OutputBufferMs', v.round())),
            const Text('引擎、解码和缓冲设置在下一次起播时生效。'),
            const SizedBox(height: 12),
            const Text('解码与 DSD'),
            inlineChoice<String>(
                'DSD 输出方式',
                prefs['DsdOutputMode']?.toString(),
                const {
                  'Pcm': '转成 PCM',
                  'Dop': 'DoP 直出',
                  'Native': 'ASIO 原生 DSD'
                },
                busy ? null : (v) => pref('DsdOutputMode', v)),
            inlineChoice<String>(
                'DoP 容器摆位',
                prefs['DopContainerMode']?.toString(),
                const {'Packed24': '24位紧凑', 'Container32': '32位标准集装箱'},
                busy ? null : (v) => pref('DopContainerMode', v)),
            preferenceToggle('AsioFeederEnabled', 'ASIO 后台喂料'),
            toggle('设备 DSP 自动记忆', settings['deviceMemory'] == true,
                (v) => change('deviceMemory', {'enabled': v})),
            OutlinedButton(
                onPressed: busy || settings['canSaveProfile'] != true
                    ? null
                    : () => change('saveDeviceProfile'),
                child: const Text('保存当前设备 DSP 配置')),
          ]),
          AudioCard(palette: p, title: '播放行为与过渡', children: [
            AudioSlider(
                key: const ValueKey('playback-rate'),
                label: '播放速度 (×)',
                value: audioNumber(settings['rate'], 1),
                min: 0.5,
                max: 2,
                step: 0.05,
                enabled: !busy,
                onCommit: (v) => change('setRate', {'rate': v})),
            toggle('变速保调', settings['preservePitch'] == true,
                (v) => change('setPitch', {'preservePitch': v})),
            AudioSlider(
                label: '交叉淡化 (ms)',
                value: audioNumber(prefs['CrossfadeMs']),
                min: 0,
                max: 12000,
                step: 250,
                enabled: !busy,
                onCommit: (v) => pref('CrossfadeMs', v.round())),
            Text(display('${settings['abHint'] ?? 'A-B 循环'}')),
            Wrap(
                spacing: 8,
                children: {
                  'a': '设 A 点',
                  'b': '设 B 点',
                  'toggle': settings['abActive'] == true ? '停止循环' : '启动循环',
                  'clear': '清除'
                }
                    .entries
                    .map((e) => OutlinedButton(
                        onPressed:
                            busy ? null : () => change('ab', {'action': e.key}),
                        child: Text(e.value)))
                    .toList()),
            inlineChoice<int>(
                '睡眠定时器',
                settings['sleepSelection'] == 8 &&
                        settings['sleepMinutes'] == 45
                    ? 45
                    : (settings['sleepSelection'] as num?)?.toInt(),
                const {
                  0: '关闭',
                  1: '15 分钟',
                  2: '30 分钟',
                  45: '45 分钟',
                  3: '60 分钟',
                  4: '90 分钟',
                  5: '120 分钟',
                  6: '播完当前曲',
                  7: '再播一首后停止'
                },
                busy
                    ? null
                    : (v) => change('setSleep', {
                          'selection': v == 45 ? 8 : v,
                          'tracks': 1,
                          if (v == 45) 'minutes': 45
                        })),
          ]),
          TactilePress(
              onTap: widget.onOpenDsp,
              child: AudioCard(
                  palette: p,
                  title: '打开 12 项 DSP 与参数 EQ 机架 →',
                  children: const [Text('听音方案、处理链路与精细声音调整')])),
        ]));
  }
}
