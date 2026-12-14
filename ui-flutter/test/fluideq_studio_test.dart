import 'package:celeste_ui/main.dart' show SoundRailButton;
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/pages/dsp_page.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/studio_audio_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    if (command == 'opra') {
      final data = switch (msg['operation']) {
        'opraSearch' => {
            'products': [
              {
                'productId': 'p',
                'vendorName': 'Demo',
                'name': 'HD600',
                'eqCount': 1
              }
            ]
          },
        'opraPresets' => {
            'presets': [
              {
                'eqId': 'eq',
                'author': 'AutoEQ Lab',
                'bandCount': 5,
                'preampDb': -3
              }
            ]
          },
        'opraPreview' => {
            'eqId': 'eq',
            'title': 'HD600',
            'count': 5,
            'author': 'AutoEQ Lab',
            'preampDb': -3,
            'details': '测量说明'
          },
        'opraApply' => {
            ...state,
            'enabled': true,
            'preampDb': -3,
            'appliedTitle': 'HD600'
          },
        _ => {
            'status': {'vendorCount': 1, 'productCount': 1, 'eqCount': 1},
            if (calls.any((c) => c['operation'] == 'opraApply'))
              'recent': [
                {
                  'eqId': 'eq',
                  'vendorName': 'Demo',
                  'productName': 'HD600',
                  'author': 'AutoEQ Lab'
                }
              ],
            'vendors': [
              {'name': 'Demo'}
            ]
          }
      };
      return {'ok': true, 'data': data};
    }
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
      case 'reset':
        state['bands'] = [
          for (final b in state['bands']) {...b, 'gainDb': 0}
        ];
        state['preampDb'] = 0;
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
  testWidgets('音效入口与宽屏媒体库', (t) async {
    t.view.physicalSize = const Size(2400, 960);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final p = SymfoniumPalette.light;
    bool open = false;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      Align(
          alignment: Alignment.bottomLeft,
          child: SoundRailButton(p, false, () => open = true)),
      Expanded(child: LibraryHubPage(palette: p, onSelectCategory: (_) {}))
    ]))));
    await t.tap(find.byTooltip('音效处理'));
    expect(open, isTrue);
    final size = t.getSize(find
        .descendant(of: find.byType(GridView), matching: find.byType(InkWell))
        .first);
    expect(size.height, 108);
    expect(size.width, lessThanOrEqualTo(200));
  });

  for (final page in [0, 1, 2, 3]) {
    testWidgets('FluidEQ studio page $page', (t) async {
      t.view.physicalSize = const Size(1520, 960);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final client = FakeStudio();
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: DspPage(
                  client: client,
                  palette: page.isEven
                      ? SymfoniumPalette.dark
                      : SymfoniumPalette.light))));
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
      expect(find.text('传统 DSP 模块'), findsNothing);
      switch (page) {
        case 0:
          final panel = t.getRect(key('details'));
          expect(panel.width, 276);
          expect(panel.top, t.getRect(key('curveCard')).top);
          expect(panel.bottom, lessThanOrEqualTo(960));
          expect(t.takeException(), isNull);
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
          const pickerChannel = MethodChannel('celeste/window');
          final messenger = t.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(pickerChannel, (call) async {
            expect(call.method, 'pickPath');
            expect(call.arguments['extensions'], ['wav']);
            return [r'X:\mock.wav'];
          });
          addTearDown(
              () => messenger.setMockMethodCallHandler(pickerChannel, null));
          await tap(find.text('加载脉冲'));
          sent('setEffect', 'path', r'X:\mock.wav');
          sent('setEffect', 'effect', 'convolver');
          await t.enterText(find.byType(TextField).last, 'HD600');
          await t.pump(const Duration(milliseconds: 300));
          await t.pumpAndSettle();
          await tap(find.text('Demo HD600 · 1 条曲线'));
          expect(find.text('AutoEQ'), findsOneWidget);
          await tap(find.textContaining('AutoEQ Lab'));
          expect(find.text('测量说明'), findsOneWidget);
          await tap(find.text('应用到均衡器'));
          expect(
              client.calls.any((c) =>
                  c['command'] == 'opra' &&
                  c['operation'] == 'opraApply' &&
                  c['eqId'] == 'eq'),
              isTrue);
          expect(find.textContaining('已应用到均衡器'), findsOneWidget);
          expect(find.text('Demo HD600 · AutoEQ Lab'), findsOneWidget);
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
