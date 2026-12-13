import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/pages/dsp_page.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/studio_audio_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeStudio extends CelestePipeClient {
  bool reject = false;
  final calls = <Map<String, dynamic>>[];
  final state = <String, dynamic>{
    'enabled': false,
    'autoNormalize': false,
    'antiClip': true,
    'bands': [
      for (final f in [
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
      ])
        {'frequency': f, 'gainDb': 0, 'q': 1.4, 'enabled': true}
    ],
    'curve': [
      for (int i = 0; i <= 200; i++) {'frequency': 20 + i * 99, 'gainDb': 0}
    ],
    'effects': {
      for (final k in [
        'bassForge',
        'bassPunch',
        'dimension',
        'exciter',
        'harmonics',
        'analogDiode',
        'organic',
        'room',
        'reverb',
        'dynamics',
        'compander',
        'limiter',
        'convolver'
      ])
        k: <String, dynamic>{'enabled': false}
    },
    'presets': ['一号']
  };
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    final msg = {'command': command, ...?extra};
    calls.add(msg);
    if (reject && msg['operation'] == 'setGlobal')
      return {'ok': false, 'error': '写入失败'};
    final patch = {...?extra}
      ..remove('operation')
      ..remove('index')
      ..remove('effect');
    switch (msg['operation']) {
      case 'meters':
        return {
          'ok': true,
          'data': {
            'peakL': .5,
            'peakR': 1.1,
            'lufs': -12,
            'spectrum': [.1, .5, .2]
          }
        };
      case 'setGlobal':
      case 'setMode':
      case 'replaceBands':
        state.addAll(patch);
      case 'setBand':
        state['bands']
            [msg['index']] = {...state['bands'][msg['index']], ...patch};
      case 'setEffect':
        state['effects'][msg['effect']].addAll(patch);
      case 'savePreset':
        state['presets'].add(msg['name']);
      case 'deletePreset':
        state['presets'].remove(msg['name']);
    }
    return {
      'ok': true,
      'data': command == 'audioChain' ? {'summaryLine': 'ECHO DAC'} : {...state}
    };
  }
}

void main() {
  for (final page in [0, 1, 2, 3]) {
    testWidgets('FluidEQ studio page $page', (t) async {
      t.view.physicalSize = const Size(1520, 960);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final client = FakeStudio();
      await t.pumpWidget(MaterialApp(
          home: DspPage(
              client: client,
              palette: page.isEven
                  ? SymfoniumPalette.dark
                  : SymfoniumPalette.light)));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Finder key(String s) => find.byKey(ValueKey(s));
      Future<void> drag(Finder f) async {
        await t.drag(f, const Offset(0, -38));
        await t.pumpAndSettle();
      }

      void sent(String op, String field, [Object? value]) => expect(
          client.calls.any((c) =>
              c['command'] == 'fluidEq' &&
              c['operation'] == op &&
              c.containsKey(field) &&
              (value == null || c[field] == value)),
          isTrue,
          reason: '$op $field');
      if (page > 0)
        await tap(find.text(['', 'DSP 机架', '耳机校正与卷积', '方案与链路'][page]));
      switch (page) {
        case 0:
          await tap(find.byTooltip('总电源'));
          sent('setGlobal', 'enabled', true);
          client.reject = true;
          await tap(find.byTooltip('总电源'));
          expect(find.text('写入失败'), findsOneWidget);
          client.reject = false;
          await tap(find.text('A/B'));
          expect(
              client.calls
                  .where((c) => c['operation'] == 'setGlobal')
                  .last['enabled'],
              false);
          await tap(find.text('B · 原声'));
          await tap(find.byTooltip('频谱背景样式'));
          await tap(find.widgetWithText(CheckedPopupMenuItem<int>, '平滑频谱'));
          await t.pump(const Duration(milliseconds: 150));
          sent('meters', 'spectrum', true);
          await tap(find.byTooltip('频谱背景样式'));
          await tap(find.widgetWithText(CheckedPopupMenuItem<int>, '仅曲线'));
          await t.pump(const Duration(milliseconds: 150));
          expect(client.calls.last['operation'], 'meters');
          expect(client.calls.last.containsKey('spectrum'), isFalse);
          await drag(find.byType(StudioRotaryKnob).first);
          sent('setGlobal', 'preampDb');
          await tap(key('antiClip'));
          await tap(key('autoNormalize'));
          sent('setGlobal', 'antiClip', false);
          sent('setGlobal', 'autoNormalize', true);
          expect(find.byType(StudioVerticalFader), findsNWidgets(15));
          await drag(find.byType(StudioVerticalFader).at(3));
          sent('setBand', 'index', 3);
          await drag(key('node-8'));
          sent('setBand', 'index', 8);
          sent('setBand', 'frequency');
          for (final e in {
            '强力 ×2': 'strength',
            '比例': 'qMode',
            '线性相位': 'phaseMode',
            '经典': 'qualityMode'
          }.entries) {
            await tap(find.text(e.key));
            sent('setMode', e.value);
          }
        case 1:
          await tap(key('fx-bassForge'));
          sent('setEffect', 'enabled', true);
          await drag(key('param-driveDb'));
          sent('setEffect', 'driveDb');
          for (final label in ['低音冲击', '激励器', '空间感', '混响', '动态压缩', '防削波限幅']) {
            await tap(find.text(label).first);
            expect(find.byType(StudioEffectVisualizer), findsOneWidget);
          }
          await drag(key('param-ceilingDb'));
          sent('setEffect', 'effect', 'limiter');
        case 2:
          await t.enterText(find.byType(TextField), r'X:\mock.wav');
          await tap(find.text('加载脉冲'));
          sent('setEffect', 'path', r'X:\mock.wav');
          sent('setEffect', 'effect', 'convolver');
          await tap(find.text('Studio Flat'));
          sent('replaceBands', 'bands');
        case 3:
          await tap(find.text('一号'));
          sent('applyPreset', 'name', '一号');
          await t.enterText(find.byType(TextField), '二号');
          await tap(find.text('新建配置'));
          sent('savePreset', 'name', '二号');
          await tap(find.text('删除'));
          sent('deletePreset', 'name', '二号');
          expect(client.calls.any((c) => c['command'] == 'audioChain'), isTrue);
      }
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('ECHO'), findsNothing);
      t.view.physicalSize = const Size(680, 480);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      final count = client.calls.length;
      await t.pump(const Duration(seconds: 2));
      expect(client.calls.length, count);
    });
  }
}
