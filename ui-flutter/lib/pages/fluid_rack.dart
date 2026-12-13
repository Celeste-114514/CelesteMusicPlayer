part of 'fluid_eq_workbench.dart';

const _schema = <String, Map<String, (double, double, double)>>{
  'bassForge': {
    'driveDb': (6, 0, 24),
    'mix': (0.5, 0, 1),
    'splitHz': (90, 40, 250)
  },
  'bassPunch': {
    'attack': (0.5, 0, 1),
    'sustain': (0.2, -1, 1),
    'mix': (1, 0, 1),
    'splitHz': (110, 40, 250)
  },
  'dimension': {'width': (1.2, 0, 2), 'decorrelation': (0.1, 0, 1)},
  'exciter': {
    'drive': (0.4, 0, 1),
    'mix': (0.3, 0, 1),
    'frequency': (4000, 500, 16000)
  },
  'harmonics': {'amount': (0.3, 0, 1)},
  'analogDiode': {'texture': (0.5, 0, 0.7)},
  'organic': {'amount': (0.3, 0, 1)},
  'dynamics': {'thresholdDb': (-18, -60, 0), 'ratio': (2, 1, 20)},
  'compander': {'mix': (1, 0, 1), 'makeupDb': (0, -12, 12)},
  'limiter': {'ceilingDb': (-1, -12, 0), 'releaseMs': (150, 10, 1000)},
  'room': {'sizeM': (6, 2, 30), 'distanceM': (2, 0.5, 10)},
  'reverb': {'mixDb': (-18, -60, 0), 'decayS': (1.5, 0.1, 10)},
};
const _labels = {
  'driveDb': '驱动',
  'mix': '干湿比',
  'splitHz': '分频',
  'attack': '起音',
  'sustain': '延音',
  'width': '宽度',
  'decorrelation': '去相关',
  'drive': '驱动',
  'frequency': '频率',
  'amount': '强度',
  'texture': '纹理',
  'thresholdDb': '阈值',
  'ratio': '压缩比',
  'makeupDb': '补偿',
  'ceilingDb': '上限',
  'releaseMs': '释放',
  'sizeM': '房间大小',
  'distanceM': '距离',
  'mixDb': '混响量',
  'decayS': '衰减'
};
const _effects = {
  'bassForge': ('低音熔炉', '低频', '为低音添加谐波，让小音箱也能听清低音线条。', Icons.graphic_eq),
  'bassPunch': ('低音冲击', '低频', '分开调整鼓点的起音与尾音。', Icons.multitrack_audio),
  'exciter': ('激励器', '音色与模拟', '增加高频细节，过量会让声音刺耳。', Icons.flare),
  'harmonics': ('模拟谐波', '音色与模拟', '增加泛音，让声音更厚实。', Icons.waves),
  'analogDiode': ('模拟二极管', '音色与模拟', '调整模拟饱和带来的颗粒感。', Icons.bolt),
  'organic': ('有机质感', '音色与模拟', '柔化生硬的数字音色。', Icons.spa),
  'dimension': ('空间感', '空间与声场', '调整左右声道的分离程度。', Icons.spatial_audio),
  'room': ('房间模拟', '空间与声场', '改变虚拟房间尺寸和聆听距离。', Icons.meeting_room),
  'reverb': ('混响', '空间与声场', '控制空间尾音的大小和持续时间。', Icons.surround_sound),
  'dynamics': ('动态压缩', '动态与母带', '降低超过阈值的强音。', Icons.compress),
  'compander': ('压扩器', '动态与母带', '调整强弱对比并补偿响度。', Icons.expand),
  'limiter': ('防削波限幅', '动态与母带', '约束峰值，减少过载失真。', Icons.vertical_align_top)
};

extension _Rack on _Studio {
  Map fx(String k) => data['effects']?[k] ?? {};
  void patch(String k, _Json values) =>
      edit('setEffect', {'effect': k, ...values});
  Widget toggle(String k) => Switch(
      key: ValueKey('fx-$k'),
      value: fx(k)['enabled'] == true,
      onChanged: (v) => patch(k, {'enabled': v}));
  Widget rack() {
    final desc = _effects[effect]!, spec = _schema[effect]!;
    void preset(double weight) => patch(effect, {
          for (final e in spec.entries)
            e.key: e.value.$1 +
                (weight < 0
                        ? e.value.$1 - e.value.$2
                        : e.value.$3 - e.value.$1) *
                    weight
        });
    return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          SizedBox(
              width: 188,
              child: card(
                  SingleChildScrollView(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        for (final group
                            in _effects.values.map((e) => e.$2).toSet()) ...[
                          Padding(
                              padding: const EdgeInsets.all(8),
                              child: title(group)),
                          for (final e in _effects.entries
                              .where((e) => e.value.$2 == group))
                            Material(
                                color: e.key == effect ? p.tonal : p.rail,
                                borderRadius: BorderRadius.circular(12),
                                child: Row(children: [
                                  Expanded(
                                      child: InkWell(
                                          onTap: () => choose(e.key),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 14),
                                              child: Row(children: [
                                                Icon(e.value.$4, size: 17),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                    child: Text(e.value.$1))
                                              ])))),
                                  toggle(e.key)
                                ]))
                        ]
                      ])),
                  pad: 5)),
          Expanded(
              child: LayoutBuilder(
                  builder: (_, b) => SingleChildScrollView(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 10,
                              children: [
                            card(Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 10,
                                      children: [
                                        title(desc.$1),
                                        Switch(
                                            value:
                                                fx(effect)['enabled'] == true,
                                            onChanged: (v) =>
                                                patch(effect, {'enabled': v})),
                                        button('柔和', () => preset(-.25)),
                                        button('鲜明', () => preset(.2)),
                                        button('复位', () => preset(0))
                                      ]),
                                  Text(desc.$3)
                                ])),
                            card(SizedBox(
                                height: (b.maxHeight * .43).clamp(180, 440),
                                child: live(() => StudioEffectVisualizer(
                                    p, effect, history, fx(effect))))),
                            Wrap(spacing: 10, runSpacing: 10, children: [
                              for (final e in spec.entries)
                                card(StudioRotaryKnob(
                                    p,
                                    _labels[e.key]!,
                                    audioNumber(fx(effect)[e.key], e.value.$1),
                                    e.value.$2,
                                    e.value.$3,
                                    e.value.$1,
                                    (v) => patch(effect, {e.key: v}),
                                    key: ValueKey('param-${e.key}'),
                                    step: e.value.$3 > 100 ? 1 : .01,
                                    unit: e.key.endsWith('Db')
                                        ? 'dB'
                                        : e.key.endsWith('Hz') ||
                                                e.key == 'frequency'
                                            ? 'Hz'
                                            : e.key.endsWith('Ms')
                                                ? 'ms'
                                                : e.key.endsWith('M')
                                                    ? 'm'
                                                    : e.key == 'decayS'
                                                        ? 's'
                                                        : e.value.$3 <= 2
                                                            ? '%'
                                                            : ''))
                            ])
                          ]))))
        ]);
  }

  Widget convolution() => SingleChildScrollView(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
            card(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title('卷积 · 脉冲响应'),
              Text(
                  "单声道 WAV · 需匹配 ${data['sampleRate'] ?? 48000} Hz · 最多 524288 帧"),
              TextField(
                  controller: path,
                  decoration: const InputDecoration(hintText: '粘贴本地 WAV 绝对路径')),
              Wrap(children: [
                button(
                    '加载脉冲',
                    () => send('setEffect', {
                          'effect': 'convolver',
                          'enabled': true,
                          'path': path.text.trim()
                        })),
                if (fx('convolver')['enabled'] == true)
                  button('关闭卷积', () => patch('convolver', {'enabled': false}))
              ]),
              if (impulse.isNotEmpty)
                SizedBox(
                    height: 140,
                    width: double.infinity,
                    child: CustomPaint(painter: StudioPaint((c, s) {
                      final max =
                          impulse.fold(.00001, (a, b) => m.max(a, b.abs()));
                      for (final (i, v) in impulse.indexed) {
                        final x = s.width * i / impulse.length;
                        c.drawLine(Offset(x, 70), Offset(x, 70 - v / max * 68),
                            ink(p.accent, 2));
                      }
                    })))
            ])),
            card(_OpraPanel(widget.client, send, opraRevision)),
            card(Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title('耳机目标曲线'),
                  const Text('简化参考曲线 · 点击替换当前均衡频段，未针对具体耳机测量。'),
                  presets(true)
                ]))
          ]));
}
