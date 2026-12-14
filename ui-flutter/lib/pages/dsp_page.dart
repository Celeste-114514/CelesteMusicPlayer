import 'package:flutter/material.dart';
import '../bridge/pipe_client.dart';
import '../window/native_file_picker.dart';
import '../theme/symfonium_theme.dart';
import '../theme/motion_system.dart';
import 'audio_dsp_widgets.dart';
import 'dsp_eq_curve.dart';
import 'fluid_eq_workbench.dart';

class DspModuleDescriptor {
  final String id, title, group;
  const DspModuleDescriptor(this.id, this.title, [this.group = '']);
}

class DspEnginePluginSlot {
  final String id, title, description;
  final bool available;
  const DspEnginePluginSlot(
      {required this.id,
      required this.title,
      required this.description,
      this.available = false});
}

const dspModules = [
  DspModuleDescriptor('profiles', '听音方案'),
  DspModuleDescriptor('rack', 'DSP 机架编排'),
  DspModuleDescriptor('headroom', '输入余量', '输入'),
  DspModuleDescriptor('rg', '响度 · ReplayGain', '输入'),
  DspModuleDescriptor('src', 'SRC / 升频', '采样率'),
  DspModuleDescriptor('eq', '参数 EQ', '塑形'),
  DspModuleDescriptor('comp', '动态压缩器', '塑形'),
  DspModuleDescriptor('channel', '声道工具', '声道'),
  DspModuleDescriptor('stereo', '立体声场', '声道'),
  DspModuleDescriptor('matrix', '声道矩阵', '声道'),
  DspModuleDescriptor('fir', 'FIR / 房间校正', '空间'),
  DspModuleDescriptor('safety', '输出安全', '输出安全'),
];
const externalDspSlot = DspEnginePluginSlot(
    id: 'external',
    title: '外部 DSP 插件槽',
    description: '预留参数均衡器 / 第三方开源 DSP 插件化扩展');

class DspPage extends StatelessWidget {
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback? onBack;
  final String initialModule;
  const DspPage(
      {super.key,
      required this.client,
      required this.palette,
      this.onBack,
      this.initialModule = 'eq'});
  @override
  Widget build(BuildContext context) {
    return FluidEqWorkbench(client, palette, onBack, initialModule == 'rack');
  }
}

@visibleForTesting
Widget legacyDspForTest(DspPage page) => _LegacyDsp(page);

class _LegacyDsp extends StatefulWidget {
  final DspPage page;
  const _LegacyDsp(this.page);
  CelestePipeClient get client => page.client;
  SymfoniumPalette get palette => page.palette;
  VoidCallback? get onBack => page.onBack;
  String get initialModule => page.initialModule;
  @override
  State<_LegacyDsp> createState() => _DspPageState();
}

class _DspPageState extends State<_LegacyDsp> {
  late String module;
  Map<String, dynamic> data = {}, active = {};
  bool busy = true;
  String? error;
  int selected = 0;
  final nameController = TextEditingController();
  @override
  void initState() {
    super.initState();
    module = widget.initialModule;
    load();
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> request(String op,
          [Map<String, dynamic> args = const {}]) =>
      audioRequest(widget.client, 'dsp', {'operation': op, ...args});
  Future<void> load() async {
    if (mounted) setState(() => busy = true);
    try {
      final result = await request(
          switch (module) {
            'eq' => 'get',
            'profiles' => 'profiles',
            'rack' => 'rack',
            _ => 'module'
          },
          {'module': module});
      if (module == 'safety') {
        final levels = await request('levels');
        result['info'] = {...(result['info'] as Map? ?? {}), ...levels};
      }
      final indicators = await request('modules');
      if (mounted)
        setState(() {
          data = result;
          active =
              Map<String, dynamic>.from(indicators['modules'] as Map? ?? {});
          selected = selected.clamp(
              0, (audioRows(data['bands']).length - 1).clamp(0, 31));
          error = null;
        });
    } catch (e) {
      if (module == 'eq') {
        try {
          final saved = await request('get');
          if (mounted) setState(() => data = saved);
        } catch (_) {
          // Keep the last visible draft and the original failure message.
        }
      }
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> mutate(String op, [Map<String, dynamic> args = const {}]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await request(op, args);
      await load();
    } catch (e) {
      if (module == 'eq') {
        try {
          final saved = await request('get');
          if (mounted) setState(() => data = saved);
        } catch (_) {}
      }
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void eqSet(Map<String, dynamic> patch) => mutate('set', patch);
  List<Map<String, dynamic>> get bands => audioRows(data['bands']);
  void bandSet(String key, dynamic value) {
    final b = bands;
    if (b.isEmpty) return;
    b[selected][key] = value;
    eqSet({'bands': b});
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Material(
        color: p.bg,
        child: Column(children: [
          Row(children: [
            if (widget.onBack != null)
              IconButton(
                  onPressed: widget.onBack, icon: const Icon(Icons.arrow_back)),
            const Expanded(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('DSP 与参数 EQ', style: TextStyle(fontSize: 24)))),
            IconButton(
                tooltip: '刷新 DSP',
                onPressed: busy ? null : load,
                icon: const Icon(Icons.refresh))
          ]),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Padding(
                padding: const EdgeInsets.all(8),
                child: Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error))),
          Expanded(
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 230,
                child: ListView(padding: const EdgeInsets.all(10), children: [
                  for (int i = 0; i < dspModules.length; i++) ...[
                    if (dspModules[i].group.isNotEmpty &&
                        (i == 0 ||
                            dspModules[i - 1].group != dspModules[i].group))
                      Padding(
                          padding: const EdgeInsets.fromLTRB(12, 14, 0, 4),
                          child: Text(dspModules[i].group,
                              style: TextStyle(color: p.muted))),
                    ListTile(
                        key: ValueKey('dsp-nav-${dspModules[i].id}'),
                        dense: true,
                        selected: module == dspModules[i].id,
                        selectedTileColor: p.tonal,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        title: Text(dspModules[i].title),
                        trailing: Semantics(
                            label: active[dspModules[i].id] == true
                                ? '正在处理'
                                : '未激活',
                            child: Container(
                                key: ValueKey('dsp-active-${dspModules[i].id}'),
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: active[dspModules[i].id] == true
                                        ? Colors.green
                                        : p.muted.withValues(alpha: 0.3)))),
                        onTap: busy
                            ? null
                            : () {
                                setState(() {
                                  module = dspModules[i].id;
                                  data = {};
                                  busy = true;
                                });
                                load();
                              }),
                  ],
                  AudioCard(
                      palette: p,
                      title: externalDspSlot.title,
                      children: [
                        Text(externalDspSlot.description),
                        const Text('尚未安装外部引擎')
                      ]),
                ])),
            Expanded(
                child: ListView(padding: const EdgeInsets.all(16), children: [
              AnimatedContainer(
                  duration: CelesteMotion.fast,
                  child: AudioCard(
                      palette: p,
                      title: dspModules.firstWhere((d) => d.id == module).title,
                      children: panel()))
            ])),
          ])),
        ]));
  }

  List<Widget> panel() => switch (module) {
        'eq' => eqPanel(),
        'profiles' => profilesPanel(),
        'rack' => rackPanel(),
        _ => genericPanel()
      };
  List<Widget> eqPanel() {
    final b = bands;
    return [
      SwitchListTile(
          title: const Text('EQ 总开关'),
          value: data['enabled'] == true,
          onChanged: busy ? null : (v) => eqSet({'enabled': v})),
      AudioSlider(
          label: '前置增益 (dB)',
          value: audioNumber(data['preampDb']),
          min: -24,
          max: 24,
          step: 0.1,
          enabled: !busy,
          onCommit: (v) => eqSet({'preampDb': v})),
      audioSelect<String>(
          'EQ 预设',
          data['presetId']?.toString(),
          {
            'flat': '平坦',
            'pop': '流行',
            'rock': '摇滚',
            'jazz': '爵士',
            'classical': '古典',
            'bass': '低音增强',
            'soft': '柔和',
            for (final item in audioRows(data['userPresets']))
              '${item['id']}': '${item['name']}'
          },
          busy ? null : (v) => mutate('preset', {'presetId': v})),
      Wrap(spacing: 8, children: [
        TextButton(
            onPressed:
                busy || data['undo'] != true ? null : () => mutate('undo'),
            child: const Text('撤销')),
        TextButton(
            onPressed:
                busy || data['redo'] != true ? null : () => mutate('redo'),
            child: const Text('重做')),
        OutlinedButton(
            onPressed: busy ? null : () => mutate('ab'),
            child: Text('A/B 对比 · ${data['abShowingA'] == true ? 'A' : 'B'}')),
        TextButton(
            onPressed: busy ? null : () => mutate('reset'),
            child: const Text('复位平坦')),
      ]),
      EqCurveEditor(
          bands: b,
          preamp: audioNumber(data['preampDb']),
          selected: selected,
          palette: widget.palette,
          enabled: !busy,
          onSelect: (v) => setState(() => selected = v),
          onDrag: (i, f, g) => setState(() {
                final next = bands;
                next[i]['freq'] = f;
                next[i]['gain'] = g;
                data = {...data, 'bands': next};
              }),
          onCommit: () => eqSet({'bands': bands})),
      if (b.isNotEmpty) ...[
        audioSelect<int>(
            '频段',
            selected,
            {
              for (int i = 0; i < b.length; i++)
                i: '${i + 1} · ${audioNumber(b[i]['freq']).round()} Hz'
            },
            busy ? null : (v) => setState(() => selected = v)),
        SwitchListTile(
            title: const Text('启用频段'),
            value: b[selected]['enabled'] == true,
            onChanged: busy ? null : (v) => bandSet('enabled', v)),
        audioSelect<String>(
            '滤波器类型',
            b[selected]['type']?.toString(),
            const {
              'Peaking': '峰值',
              'LowShelf': '低频搁架',
              'HighShelf': '高频搁架',
              'LowPass': '低通',
              'HighPass': '高通',
              'Notch': '陷波'
            },
            busy ? null : (v) => bandSet('type', v)),
        AudioSlider(
            label: '频率 (Hz)',
            value: audioNumber(b[selected]['freq'], 1000),
            min: 20,
            max: 20000,
            enabled: !busy,
            onCommit: (v) => bandSet('freq', v)),
        AudioSlider(
            label: '增益 (dB)',
            value: audioNumber(b[selected]['gain']),
            min: -24,
            max: 24,
            step: 0.1,
            enabled: !busy,
            onCommit: (v) => bandSet('gain', v)),
        AudioSlider(
            label: 'Q 值',
            value: audioNumber(b[selected]['q'], 1),
            min: 0.1,
            max: 24,
            step: 0.1,
            enabled: !busy,
            onCommit: (v) => bandSet('q', v)),
      ],
    ];
  }

  List<Widget> profilesPanel() => [
        TextField(
            controller: nameController,
            decoration: const InputDecoration(labelText: '新方案名称')),
        FilledButton(
            onPressed: busy
                ? null
                : () {
                    if (nameController.text.trim().isNotEmpty)
                      mutate(
                          'profileSave', {'name': nameController.text.trim()});
                  },
            child: const Text('新建听音方案')),
        for (final profile in audioRows(data['profiles']))
          ListTile(
              title: Text(
                  '${profile['name']}${profile['active'] == true ? ' · 当前' : ''}'),
              subtitle: Text('${profile['stamp'] ?? ''}'),
              trailing: Wrap(children: [
                for (final op in {
                  'profileApply': '应用',
                  'profileUpdate': '更新',
                  'profileDelete': '删除'
                }.entries)
                  TextButton(
                      onPressed: busy
                          ? null
                          : () => mutate(op.key, {'name': profile['name']}),
                      child: Text(op.value))
              ])),
      ];
  List<Widget> rackPanel() => [
        TextButton(
            onPressed: busy ? null : () => mutate('rackReset'),
            child: const Text('恢复默认机架顺序')),
        for (final row in audioRows(data['modules']))
          ListTile(
              title: Text('${row['name']}'),
              subtitle: Text('${row['hint'] ?? ''}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    tooltip: '上移',
                    onPressed: busy || row['index'] == 0
                        ? null
                        : () => mutate(
                            'rackMove', {'index': row['index'], 'delta': -1}),
                    icon: const Icon(Icons.arrow_upward)),
                IconButton(
                    tooltip: '下移',
                    onPressed: busy ||
                            row['index'] ==
                                audioRows(data['modules']).length - 1
                        ? null
                        : () => mutate(
                            'rackMove', {'index': row['index'], 'delta': 1}),
                    icon: const Icon(Icons.arrow_downward))
              ])),
      ];
  List<Widget> genericPanel() => [
        for (final c in audioRows(data['controls'])) control(c),
        if (module == 'fir')
          Wrap(children: [
            TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        try {
                          final path =
                              await NativeFilePicker.open('导入房间脉冲响应', ['wav']);
                          if (path != null && mounted)
                            await mutate('firImport', {'path': path});
                        } catch (e) {
                          if (mounted) setState(() => error = '$e');
                        }
                      },
                child: const Text('导入房间脉冲响应')),
            TextButton(
                onPressed: busy ? null : () => mutate('firClear'),
                child: const Text('清除脉冲响应'))
          ]),
        for (final entry in (data['info'] as Map? ?? {}).entries)
          if (infoLabels.containsKey(entry.key))
            ListTile(
                dense: true,
                title: Text(infoLabels[entry.key]!),
                subtitle: Text('${entry.value ?? '—'}')),
      ];
  Widget control(Map<String, dynamic> c) {
    final name = '${c['name']}', label = controlLabel(name);
    final enabled = !busy && c['enabled'] != false;
    void apply(dynamic v, [String key = 'value']) =>
        mutate('setControl', {'module': module, 'name': name, key: v});
    return switch (c['kind']) {
      'switch' => SwitchListTile(
          key: ValueKey(name),
          title: Text(label),
          value: c['value'] == true,
          onChanged: enabled ? (v) => apply(v) : null),
      'slider' => AudioSlider(
          key: ValueKey(name),
          label: label,
          value: audioNumber(c['value']),
          min: audioNumber(c['min']),
          max: audioNumber(c['max'], 100),
          step: audioNumber(c['step'], 1),
          enabled: enabled,
          onCommit: (v) => apply(v)),
      'combo' => audioSelect<int>(
          label,
          (c['index'] as num?)?.toInt(),
          {
            for (int i = 0; i < (c['items'] as List? ?? []).length; i++)
              i: '${c['items'][i]}'
          },
          enabled ? (v) => apply(v, 'index') : null),
      _ => ListTile(title: Text(label), subtitle: Text('${c['value'] ?? '—'}')),
    };
  }
}

const infoLabels = {
  'peakDb': '输出峰值 (dBFS)',
  'clipCount': '削波次数',
  'overload': '过载状态',
  'compressorGr': '压缩增益衰减 (dB)',
  'session': '播放会话',
  'src': '采样率处理状态',
  'srcTarget': '目标采样率',
  'headroom': '输入余量 (dB)',
  'limiter': '限幅保护',
  'irName': '脉冲响应',
  'taps': '抽头数',
  'sampleRate': '采样率',
  'channels': '声道数',
  'clippingRisk': '卷积削波风险'
};
String controlLabel(String name) {
  if (name.startsWith('DspPower')) return '模块启用';
  const labels = {
    'AudioFxSafetyHeadroomSlider': '输入余量 (dB)',
    'AudioFxSafetyLimiterToggle': '限幅保护',
    'AudioFxRgModeCombo': 'ReplayGain 模式',
    'AudioFxRgPreampSlider': 'ReplayGain 增益 (dB)',
    'AudioFxRgPreventClippingToggle': '防止削波',
    'SrcRateCombo': '目标采样率',
    'SrcQualityCombo': '重采样质量',
    'SrcDitherCombo': '抖动',
    'DspCompToggle': '压缩器开关',
    'DspCompThresholdSlider': '阈值 (dB)',
    'DspCompRatioSlider': '压缩比',
    'DspCompAttackSlider': '启动时间 (ms)',
    'DspCompReleaseSlider': '释放时间 (ms)',
    'DspCompKneeSlider': '拐点 (dB)',
    'DspCompMakeupSlider': '补偿增益 (dB)',
    'DspCompMixSlider': '混合比例',
    'DspFieldToggle': '声场开关',
    'DspFieldWidthSlider': '立体声宽度',
    'DspFieldCenterSlider': '中央增益 (dB)',
    'DspFieldSideSlider': '侧边增益 (dB)',
    'DspMatrixToggle': '矩阵开关',
    'DspMatrixLlSlider': '左 → 左',
    'DspMatrixLrSlider': '右 → 左',
    'DspMatrixRlSlider': '左 → 右',
    'DspMatrixRrSlider': '右 → 右',
    'RoomIrEnabledToggle': '启用房间校正',
    'RoomIrGainSlider': '脉冲增益 (dB)',
    'RoomTrimSlider': '修整增益 (dB)',
    'AudioFxChannelToggle': '声道工具开关',
    'AudioFxChannelBalanceSlider': '左右平衡',
    'AudioFxChannelLeftGainSlider': '左声道增益 (dB)',
    'AudioFxChannelRightGainSlider': '右声道增益 (dB)',
    'AudioFxChannelMonoCombo': '单声道模式',
    'AudioFxChannelSwapToggle': '交换左右声道',
    'AudioFxChannelInvertLToggle': '左声道反相',
    'AudioFxChannelInvertRToggle': '右声道反相',
    'AudioFxChannelLeftDelaySlider': '左声道延迟 (ms)',
    'AudioFxChannelRightDelaySlider': '右声道延迟 (ms)',
    'AudioFxChannelCrossfeedToggle': '交叉馈送',
    'AudioFxChannelCrossfeedSlider': '交叉馈送比例',
    'AudioFxChannelCrossfeedCutoffSlider': '交叉馈送截止频率 (Hz)',
  };
  return labels[name] ?? '扩展模块参数';
}
