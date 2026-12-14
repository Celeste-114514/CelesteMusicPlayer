import '../widgets/celeste_dialog.dart';
import 'dart:io';
import 'dart:convert';
import '../window/native_file_picker.dart';
import 'dart:ui' show PointMode;
import 'dart:async';
import 'dart:math' as m;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../bridge/pipe_client.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/artwork_generator.dart';
import '../widgets/compact_search_field.dart';
import '../widgets/studio_audio_widgets.dart';
import 'audio_dsp_widgets.dart';
part 'fluid_rack.dart';
part 'opra_panel.dart';
part 'fluid_curve.dart';

typedef _Json = Map<String, dynamic>;
const _tabs = ['均衡器', 'DSP 机架', '耳机校正与卷积', '方案与链路'];
const _styles = ['分格频谱柱', '平滑频谱', '仅曲线'];
const _freq = [
  25,
  40,
  63,
  100,
  160,
  250,
  400,
  630,
  1000,
  1600,
  2500,
  4000,
  6300,
  10000,
  16000
];
String _clean(Object? x) =>
    '$x'.replaceAll(RegExp('echo', caseSensitive: false), '原生');

class FluidEqWorkbench extends StatefulWidget {
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback? back;
  final bool rack;
  const FluidEqWorkbench(this.client, this.palette, this.back, this.rack,
      {super.key});
  @override
  State<FluidEqWorkbench> createState() => _Studio();
}

class _Studio extends State<FluidEqWorkbench>
    with SingleTickerProviderStateMixin {
  SymfoniumPalette get p => widget.palette;
  _Json data = {}, chain = {};
  List<_Json> get bands => (data['bands'] as List).cast<_Json>();
  List<String> get names => List<String>.from(data['presets'] ?? []);
  String? active, error;
  String effect = 'bassForge';
  late int tab = widget.rack ? 1 : 0;
  int opraRevision = 0;
  int style = 0, sub = 0, index = 0, ticks = 0;
  bool inspector = true, polling = false, sending = false;
  final name = TextEditingController();
  Timer? timer;
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  final pulse = ValueNotifier(0);
  final history = <double>[],
      levels = [-120.0, -120.0],
      _targetLevels = [-120.0, -120.0],
      holds = [-120.0, -120.0];
  List<double> spectrum = [], _targetSpectrum = [], peaks = [], impulse = [];
  double lufs = -120;
  _Json confirmed = {};
  void restore() {
    data = {
      ...confirmed,
      'bands': audioRows(confirmed['bands']),
      'effects': <String, dynamic>{
        for (final e in (confirmed['effects'] as Map).entries)
          e.key: Map<String, dynamic>.from(e.value)
      }
    };
    index = index.clamp(0, m.max(0, bands.length - 1));
  }

  final pending = <_Json>[];
  bool? beforeBypass;
  @override
  void initState() {
    super.initState();
    send('get');
  }

  @override
  void dispose() {
    timer?.cancel();
    _ticker?.dispose();
    pulse.dispose();
    name.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? (1.0 / 60.0)
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final attack = 1.0 - m.exp(-dt * 28.0);
    final release = 1.0 - m.exp(-dt * 11.0);
    final peakFall = dt * 0.28;
    var changed = false;

    for (int i = 0; i < 2; i++) {
      final target = _targetLevels[i];
      final k = target > levels[i] ? attack : release;
      final next = levels[i] + (target - levels[i]) * k;
      if ((next - levels[i]).abs() > 0.02) {
        levels[i] = next;
        changed = true;
      }
      final nextHold = m.max(levels[i], holds[i] - dt * 12.0);
      if ((nextHold - holds[i]).abs() > 0.02) {
        holds[i] = nextHold;
        changed = true;
      }
    }

    if (_targetSpectrum.isNotEmpty) {
      if (spectrum.length != _targetSpectrum.length) {
        spectrum = List<double>.from(_targetSpectrum);
        peaks = List<double>.from(_targetSpectrum);
        changed = true;
      } else {
        for (int i = 0; i < _targetSpectrum.length; i++) {
          final target = _targetSpectrum[i];
          final cur = spectrum[i];
          final k = target > cur ? attack : release;
          final next = cur + (target - cur) * k;
          if ((next - cur).abs() > 0.0005) {
            spectrum[i] = next;
            changed = true;
          }
          final nextPeak = m.max(spectrum[i], peaks[i] - peakFall);
          if ((nextPeak - peaks[i]).abs() > 0.0005) {
            peaks[i] = nextPeak;
            changed = true;
          }
        }
      }
    }

    if (changed) {
      pulse.value++;
    } else {
      // 柱状图与电平已平滑落位，自动暂停 Ticker（零空闲 CPU 占用且兼容 pumpAndSettle）
      _ticker?.stop();
      _lastTick = Duration.zero;
    }
  }

  Future<_Json> request(_Json msg) => audioRequest(
      widget.client, msg['operation'] == 'opraApply' ? 'opra' : 'fluidEq', msg);
  void send(String op, [_Json args = const {}]) {
    final msg = {'operation': op, ...args};
    if (pending.isNotEmpty &&
        ['setBand', 'setEffect', 'setGlobal', 'setMode', 'replaceBands']
            .contains(op) &&
        pending.last['operation'] == op &&
        pending.last['index'] == args['index'] &&
        pending.last['effect'] == args['effect']) {
      pending.last.addAll(args);
    } else {
      pending.add(msg);
    }
    if (!sending) flush();
  }

  Future<void> flush() async {
    sending = true;
    while (pending.isNotEmpty) {
      final msg = pending.removeAt(0);
      try {
        final result = await request(msg);
        if (!mounted) return;
        if (result['bands'] == null && data.isEmpty) {
          throw StateError('无法读取均衡器，请检查后台连接后重试');
        }
        if (result['bands'] != null) {
          confirmed = result;
          restore();
          if (result.containsKey('selectedPreset'))
            active = result['selectedPreset'];
          if (result['impulse'] != null)
            impulse = (result['impulse'] as List).map(audioNumber).toList();
          if (timer == null) {
            meter(result['meters'] ?? {});
            timer = Timer.periodic(
                const Duration(milliseconds: 33), (_) => poll());
          }
        }
        switch (msg['operation']) {
          case 'opraApply':
          case 'applyCorrection':
            if (msg['operation'] == 'opraApply') opraRevision++;
            beforeBypass = null;
            active = null;
            index = 0;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(_clean(
                    '已应用到均衡器 · ${result["appliedTitle"] ?? "本地曲线"}'))));
          case 'importConfig':
            beforeBypass = null;
            index = 0;
          case 'savePreset':
          case 'applyPreset':
            if (msg['operation'] == 'applyPreset') beforeBypass = null;
            active = msg['name'];
          case 'deletePreset':
            if (msg['name'] == active) active = null;
          case 'reset':
            active = null;
            beforeBypass = null;
        }
        error = null;
      } catch (e) {
        if (!mounted) return;
        error = _clean(e is StateError ? e.message : e);
        pending.clear();
        if (confirmed.isNotEmpty) restore();
        beforeBypass = null;
      }
      if (mounted)
        setState(() {
          for (final cmd in pending) {
            preview(cmd);
          }
        });
    }
    sending = false;
  }

  void preview(_Json msg) {
    final patch = {...msg}
      ..remove('operation')
      ..remove('index')
      ..remove('effect');
    switch (msg['operation']) {
      case 'setBand':
        if (msg['index'] < bands.length) bands[msg['index']].addAll(patch);
      case 'setEffect':
        data['effects'][msg['effect']].addAll(patch);
      case 'setGlobal':
      case 'setMode':
        data.addAll(patch);
      case 'replaceBands':
        data['bands'] = audioRows(msg['bands']);
    }
  }

  void edit(String op, _Json args) {
    setState(() => preview({'operation': op, ...args}));
    send(op, args);
  }

  void selectBand(int i) => setState(() => index = i);
  void choose(String k) => setState(() => effect = k);
  void band(int i, _Json args) {
    index = i;
    edit('setBand', {'index': i, ...args});
  }

  void meter(Map r) {
    for (int i = 0; i < 2; i++) {
      _targetLevels[i] = studioDb(audioNumber(r[i == 0 ? 'peakL' : 'peakR']));
      if (levels[i] <= -119.5) levels[i] = _targetLevels[i];
      holds[i] = m.max(holds[i], _targetLevels[i]);
    }
    history.add(m.pow(10, _targetLevels.reduce(m.max) / 20).toDouble());
    if (history.length > 30) history.removeAt(0);
    lufs = audioNumber(r['lufs'], -120);
    final incoming = <double>[
      for (final x in r['spectrum'] ?? [])
        ((studioDb(audioNumber(x)) + 80) / 80).clamp(0.0, 1.0)
    ];
    _targetSpectrum = incoming;
    if (spectrum.length != incoming.length) {
      spectrum = List<double>.from(incoming);
      peaks = List<double>.from(incoming);
    }
    _ticker ??= createTicker(_onTick);
    if (!_ticker!.isActive &&
        (incoming.isNotEmpty || _targetLevels.any((v) => v > -119.5))) {
      _lastTick = Duration.zero;
      _ticker!.start();
    }
    pulse.value++;
  }

  Future<void> poll() async {
    if (polling) return;
    polling = true;
    try {
      final r = await request({
        'operation': 'meters',
        if (tab == 0 && style != 2) 'spectrum': true
      });
      if (!mounted) return;
      meter(r);
      if (tab == 3 && ticks++ % 10 == 0) {
        final c = await audioRequest(widget.client, 'audioChain');
        if (!mounted) return;
        final state = await request({'operation': 'get'});
        if (mounted)
          setState(() {
            chain = c;
            for (final k in [
              'active',
              'available',
              'eqLatencyMs',
              'sampleRate',
              'error'
            ]) {
              if (state.containsKey(k)) data[k] = state[k];
            }
          });
      }
    } catch (e) {
      if (mounted && error == null) setState(() => error = _clean(e));
    } finally {
      polling = false;
    }
  }

  Widget live(Widget Function() build) => ValueListenableBuilder(
      valueListenable: pulse, builder: (_, __, ___) => build());
  Widget card(Widget child, {double pad = 10}) => ProfileMaterial(
      color: p.rail,
      child: Padding(padding: EdgeInsets.all(pad), child: child));
  Widget title(String text) => Text(text,
      style: TextStyle(
          color: p.accent, fontSize: 16, fontWeight: FontWeight.w600));
  Widget strip(List<Widget> items) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(spacing: 6, children: items));
  Widget button(String label, VoidCallback f) =>
      TextButton(onPressed: f, child: Text(label));
  Widget choices(List<String> labels, int value, ValueChanged<int> change) =>
      strip([
        for (final (i, label) in labels.indexed)
          ChoiceChip(
              label: Text(label),
              showCheckmark: false,
              selected: i == value,
              onSelected: (_) => change(i))
      ]);
  Widget wrapChoices(List<String> labels, int value, ValueChanged<int> change) =>
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (i, label) in labels.indexed)
          ChoiceChip(
              label: Text(label),
              labelPadding: const EdgeInsets.symmetric(horizontal: 6),
              visualDensity: VisualDensity.compact,
              showCheckmark: false,
              selected: i == value,
              onSelected: (_) => change(i))
      ]);
  @override
  Widget build(BuildContext context) {
    if (data.isEmpty)
      return Material(
          child: Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Wrap(children: [
                      Text(error!),
                      button('重试', () => send('get')),
                      button('返回', () => widget.back?.call())
                    ])));
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Material(
        color: p.bg,
        child: DefaultTextStyle.merge(
            style: TextStyle(color: p.onBg, fontSize: 13),
            child: Padding(
                padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + bottomInset),
                child: Column(spacing: 8, children: [
                  Row(children: [
                    if (widget.back != null)
                      IconButton(
                          onPressed: widget.back,
                          icon: const Icon(Icons.arrow_back)),
                    Expanded(
                        child: choices(
                            _tabs,
                            tab,
                            (i) => setState(() {
                                  tab = i;
                                  ticks = 0;
                                }))),
                    Flexible(
                        flex: 0,
                        child: PopupMenuButton<int>(
                            tooltip: '频谱背景样式',
                            icon: const Icon(Icons.graphic_eq),
                            onSelected: (i) => setState(() => style = i),
                            itemBuilder: (_) => [
                                  for (final (i, v) in _styles.indexed)
                                    CheckedPopupMenuItem(
                                        value: i,
                                        checked: i == style,
                                        child: Text(v))
                                ])),
                    ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(_clean(active ?? '当前配置'),
                            overflow: TextOverflow.ellipsis)),
                    button(
                        beforeBypass == null
                            ? 'A/B'
                            : beforeBypass!
                                ? 'B · 原声'
                                : 'B · 处理', () {
                      final old = beforeBypass;
                      beforeBypass =
                          old == null ? data['enabled'] == true : null;
                      edit('setGlobal',
                          {'enabled': old ?? !(data['enabled'] == true)});
                    }),
                    IconButton(
                        tooltip: '全局重置',
                        icon: const Icon(Icons.restart_alt),
                        onPressed: () => send('reset')),
                    if (tab == 0)
                      IconButton(
                          tooltip: '精调面板',
                          icon: const Icon(Icons.tune),
                          onPressed: () =>
                              setState(() => inspector = !inspector))
                  ]),
                  if (error != null || data['error'] != null)
                    Text(_clean(error ?? data['error']), maxLines: 2),
                  Expanded(
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                        master(),
                        Expanded(
                            child: switch (tab) {
                          0 => eq(),
                          1 => rack(),
                          2 => convolution(),
                          _ => profiles()
                        })
                      ]))
                ]))));
  }

  Widget master() => SizedBox(
      width: 88,
      child: card(LayoutBuilder(builder: (_, b) {
        final on = data['enabled'] == true;
        final panel = Column(children: [
          IconButton.filled(
              tooltip: '总电源',
              style: IconButton.styleFrom(
                  backgroundColor: on ? p.accent : p.surfaceHigh,
                  foregroundColor: on ? p.bg : p.muted,
                  elevation: on ? 8 : 0,
                  shadowColor: p.accent),
              iconSize: 30,
              onPressed: () {
                beforeBypass = null;
                edit('setGlobal', {'enabled': !on});
              },
              icon: const Icon(Icons.power_settings_new)),
          StudioRotaryKnob(p, '前置增益', audioNumber(data['preampDb']), -18, 18, 0,
              (v) => edit('setGlobal', {'preampDb': v}),
              unit: 'dB'),
          for (final e
              in {'autoNormalize': '自动归一化', 'antiClip': '防削波'}.entries) ...[
            Text(e.value, style: const TextStyle(fontSize: 11)),
            Switch(
                key: ValueKey(e.key),
                value: data[e.key] == true,
                onChanged: (v) => edit('setGlobal', {e.key: v}))
          ],
          Expanded(child: live(() => StudioLevelMeters(p, levels, holds, lufs)))
        ]);
        return b.maxHeight < 470
            ? SingleChildScrollView(child: SizedBox(height: 470, child: panel))
            : panel;
      }), pad: 3));
  Widget eq() => LayoutBuilder(builder: (_, b) {
        final show = inspector && b.maxWidth >= 620;
        return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                    Expanded(
                        flex: 56,
                        child: KeyedSubtree(
                            key: const ValueKey('curveCard'),
                            child: card(live(() => curve())))),
                    Expanded(
                        flex: 44,
                        child: card(LayoutBuilder(builder: (_, area) {
                          final body = Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                choices(['你的均衡', '预设', '音色', if (!show) '精调'],
                                    sub, (i) => setState(() => sub = i)),
                                Expanded(
                                    child: switch (sub) {
                                  0 => faders(),
                                  1 => presets(false),
                                  2 => tones(),
                                  _ => details()
                                })
                              ]);
                          return area.maxHeight < 215
                              ? SingleChildScrollView(
                                  child: SizedBox(height: 215, child: body))
                              : body;
                        }), pad: 5))
                  ])),
              if (show) SizedBox(width: 276, child: details())
            ]);
      });
  Widget faders() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        strip([
          Text('${bands.length} 段 · dB'),
          button('添加频段', () => send('addBand', {'frequency': 1000})),
          button('清空', () => send('clearBands')),
          button(
              '平坦复位',
              () => replace([
                    for (final b in bands) {...b, 'gainDb': 0}
                  ]))
        ]),
        Expanded(
            child: LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: box.maxWidth),
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              for (final (i, b) in bands.indexed)
                                StudioVerticalFader(
                                    p,
                                    audioNumber(b['frequency']),
                                    audioNumber(b['gainDb']),
                                    audioNumber(b['q']),
                                    i == index,
                                    b['enabled'] == true,
                                    (v) => band(i, {'gainDb': v}),
                                    () => setState(() => index = i))
                            ])))))
      ]);
  void replace(List<_Json> rows) {
    index = index.clamp(0, m.max(0, rows.length - 1));
    edit('replaceBands', {'bands': rows});
  }

  Widget details() => SingleChildScrollView(
      key: const ValueKey('details'),
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            card(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title('EQ 模式'),
              for (final e in {
                'strength': {
                  'normal': '普通',
                  'studio': '录音室 ×0.5',
                  'x2': '强力 ×2'
                },
                'qMode': {
                  'constant': '恒定',
                  'proportional': '比例',
                  'asymmetric': '非对称'
                },
                'phaseMode': {'minimum': '最小相位', 'linear': '线性相位'},
                'qualityMode': {'matched': '极致 Matched', 'classic': '经典'}
              }.entries)
                wrapChoices(
                    e.value.values.toList(),
                    e.value.keys.toList().indexOf(data[e.key] ?? ''),
                    (i) => edit('setMode', {e.key: e.value.keys.elementAt(i)}))
            ])),
            if (bands.isNotEmpty)
              card(Column(children: [
                Row(children: [
                  title('频段 ${index + 1}'),
                  const Spacer(),
                  Switch(
                      value: bands[index]['enabled'] == true,
                      onChanged: (v) => band(index, {'enabled': v})),
                  IconButton(
                      tooltip: '移除频段',
                      onPressed: () => send('removeBand', {'index': index}),
                      icon: const Icon(Icons.remove_circle_outline))
                ]),
                Row(children: [
                  for (final (k, label, lo, hi, reset, step) in [
                    ('frequency', '频率', 20.0, 20000.0, 1000.0, 1.0),
                    ('gainDb', '增益', -24.0, 24.0, 0.0, .1),
                    ('q', 'Q', .1, 30.0, 1.4, .01)
                  ])
                    StudioRotaryKnob(p, label, audioNumber(bands[index][k]), lo,
                        hi, reset, (v) => band(index, {k: v}),
                        step: step,
                        unit: k == 'frequency'
                            ? 'Hz'
                            : k == 'gainDb'
                                ? 'dB'
                                : '')
                ])
              ])),
            management()
          ]));
  void showStudioError(Object failure) => setState(() => error = '$failure');

  Future<void> transferPreset({required bool exporting}) async {
    try {
      if (exporting) {
        final path =
            await NativeFilePicker.save('导出 DSP 方案', 'json', 'celeste-dsp');
        if (path == null || !mounted) return;
        final result = await request(
            {'operation': 'exportConfig', if (active != null) 'name': active});
        await File(path)
            .writeAsString(const JsonEncoder.withIndent('  ').convert(result));
      } else {
        final path = await NativeFilePicker.open('导入 DSP 方案', ['json']);
        if (path == null) return;
        final file = File(path);
        if (await file.length() > 1024 * 1024)
          throw const FormatException('DSP 方案文件过大');
        final config = jsonDecode(await file.readAsString());
        if (mounted) send('importConfig', {'config': config});
      }
    } catch (e) {
      if (mounted) showStudioError(e);
    }
  }

  Widget management() =>
      card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        title('方案配置'),
        DropdownButton<String>(
            isExpanded: true,
            value: names.contains(active) ? active : null,
            hint: const Text('选择方案'),
            items: [
              for (final n in names)
                DropdownMenuItem(value: n, child: Text(_clean(n)))
            ],
            onChanged: (n) => send('applyPreset', {'name': n})),
        TextField(
            controller: name,
            maxLength: 80,
            decoration:
                const InputDecoration(hintText: '方案名称', counterText: '')),
        Wrap(children: [
          button('导入 DSP 方案', () => transferPreset(exporting: false)),
          button('导出 DSP 方案', () => transferPreset(exporting: true)),
          button('新建配置', () {
            final n = name.text.trim();
            if (n.isEmpty || names.contains(n)) {
              setState(() => error = '请输入未使用的方案名称');
              return;
            }
            send('savePreset', {'name': n});
          }),
          if (active != null)
            for (final e in {
              'applyPreset': '还原',
              'savePreset': '更新',
              'deletePreset': '删除'
            }.entries)
              button(e.value, () => send(e.key, {'name': active}))
        ])
      ]));
  Widget profiles() => SingleChildScrollView(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
            card(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title('实时信号链'),
              Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    const Chip(label: Text('原生音频引擎')),
                    const Icon(Icons.arrow_forward),
                    Chip(
                        label: Text(
                            "参数均衡器 · ${data['phaseMode'] == 'linear' ? '线性相位' : '最小相位'} · ${data['active'] == true ? '运行中' : data['available'] == false ? '不可用' : '旁路'}")),
                    const Icon(Icons.arrow_forward),
                    Chip(
                        label: Text(
                            "效果器机架 · ${(data['effects'] as Map).values.where((e) => e['enabled'] == true).length}")),
                    const Icon(Icons.arrow_forward),
                    const Chip(label: Text('输出设备'))
                  ]),
              Text(
                  "${data['sampleRate'] ?? '—'} Hz   EQ 预计延迟 ${data['eqLatencyMs'] ?? '?'} ms   ${_clean(chain['summaryLine'] ?? '等待链路信息')}"),
              if (data['enabled'] == true && data['active'] != true)
                const Text('当前未进入处理链，可重新开始播放。'),
              for (final n in audioRows(chain['nodes']))
                Text(_clean(
                    "${n['title']}   ${n['detail'] ?? ''}   延迟 ${n['latencyMs'] ?? '—'} ms"))
            ])),
            management(),
            for (final n in names)
              card(Wrap(children: [
                button(_clean(n), () => send('applyPreset', {'name': n})),
                button('覆盖保存', () => send('savePreset', {'name': n})),
                button('删除方案', () => send('deletePreset', {'name': n}))
              ])),
          ]));
}
