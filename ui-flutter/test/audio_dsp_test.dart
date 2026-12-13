import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/pages/audio_settings_page.dart';
import 'package:celeste_ui/pages/dsp_page.dart';
import 'package:celeste_ui/pages/dsp_eq_curve.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/pages/home_page.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class AudioDspClient extends CelestePipeClient {
  final calls = <Map<String, dynamic>>[];
  final settings = <String, dynamic>{
    'selectedMode': 'Shared',
    'selectedDeviceId': 'dac',
    'devices': [
      {'id': 'dac', 'name': 'USB DAC'}
    ],
    'rate': 1.0,
    'preservePitch': true,
    'sleepSelection': 0
  };
  final prefs = <String, dynamic>{
    'EchoNativePlayback': true,
    'StreamingPlayback': true,
    'HiFiSoftwareVolume': false,
    'OutputBufferMs': 100,
    'CrossfadeMs': 0,
    'DsdOutputMode': 'Pcm',
    'DopContainerMode': 'Packed24',
    'AsioFeederEnabled': true
  };
  final eq = <String, dynamic>{
    'enabled': true,
    'preampDb': 0.0,
    'presetId': 'flat',
    'undo': true,
    'redo': false,
    'bands': [
      {
        'enabled': true,
        'freq': 1000.0,
        'gain': 0.0,
        'q': 1.0,
        'type': 'Peaking'
      }
    ]
  };
  bool fail = false, moduleOn = false;
  final profiles = <String>[];
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    final args = extra ?? {};
    calls.add({'command': command, ...args});
    if (fail) return {'ok': false, 'error': '设备已断开'};
    final op = args['operation'];
    Object data = {};
    if (command == 'audioSettings') {
      if (op == 'setMode') settings['selectedMode'] = args['mode'];
      if (op == 'setDevice') settings['selectedDeviceId'] = args['deviceId'];
      if (op == 'setRate') settings['rate'] = args['rate'];
      if (op == 'setSleep') {
        settings['sleepSelection'] = args['selection'];
        settings['sleepMinutes'] = args['minutes'];
      }
      data = Map<String, dynamic>.from(settings);
    } else if (command == 'audioPrefs') {
      if (op == 'set') prefs[args['name']] = args['value'];
      data = Map<String, dynamic>.from(prefs);
    } else if (command == 'audioChain') {
      data = {
        'bitPerfect': true,
        'bitPerfectConfirmed': true,
        'verdictReason': '设备格式已确认',
        'summaryLine': '96 kHz / 24 bit / 100 ms',
        'nodes': [
          for (final title in ['解码', 'DSP', '采样率', '硬件输出'])
            {
              'title': title,
              'state': 'active',
              'stateText': '处理中',
              'detail': '96 kHz / 24 bit',
              'latencyMs': 1.5
            }
        ],
        'fields': [
          {'label': '输出格式', 'value': '96 kHz', 'note': '实测'}
        ]
      };
    } else if (command == 'dsp') {
      if (op == 'get') {
        data = Map<String, dynamic>.from(eq);
      } else if (op == 'set') {
        eq.addAll(args..remove('operation'));
        data = {'ok': true};
      } else if (op == 'modules') {
        data = {
          'modules': {
            for (final m in dspModules)
              m.id: m.id == 'eq' || m.id == 'headroom' && moduleOn
          }
        };
      } else if (op == 'module') {
        data = {
          'controls': [
            {
              'name': 'DspPowerHeadroom',
              'kind': 'switch',
              'value': moduleOn,
              'enabled': true
            },
            {
              'name': 'AudioFxSafetyHeadroomSlider',
              'kind': 'slider',
              'value': -3.0,
              'min': -12.0,
              'max': 0.0,
              'step': 0.5,
              'enabled': true
            },
            {
              'name': 'AudioFxRgModeCombo',
              'kind': 'combo',
              'index': 0,
              'items': ['关闭', '曲目'],
              'enabled': true
            },
            {'name': 'status', 'kind': 'info', 'value': '就绪'}
          ]
        };
      } else if (op == 'setControl') {
        moduleOn = args['value'] == true;
        data = {'ok': true};
      } else if (op == 'profiles' || op.toString().startsWith('profile')) {
        if (op == 'profileSave') profiles.add(args['name'] as String);
        if (op == 'profileDelete') profiles.remove(args['name']);
        data = {
          'profiles': [
            for (final n in profiles)
              {'name': n, 'active': false, 'stamp': '12-13'}
          ]
        };
      } else if (op == 'rack') {
        data = {
          'modules': [
            {'index': 0, 'name': 'EQ', 'hint': '均衡器'},
            {'index': 1, 'name': '声道', 'hint': '混音'}
          ]
        };
      }
    }
    return {'ok': true, 'data': data};
  }
}

Future<void> host(WidgetTester tester, Widget child,
    {Brightness brightness = Brightness.light}) async {
  tester.view.resetPhysicalSize();
  tester.view.physicalSize = const Size(1600, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
      theme: SymfoniumPalette.buildTheme(brightness),
      home: Scaffold(body: child)));
  await tester.pumpAndSettle();
}

void main() {
  test('biquad response respects filter types, bypass and adaptive range', () {
    final b = {
      'enabled': true,
      'freq': 1000.0,
      'gain': 6.0,
      'q': 1.0,
      'type': 'Peaking'
    };
    expect(eqBandResponse(b, 1000), closeTo(6, 0.001));
    expect(eqBandResponse({...b, 'enabled': false}, 1000), 0);
    expect(eqBandResponse({...b, 'type': 'LowPass'}, 18000), lessThan(-20));
    expect(eqBandResponse({...b, 'type': 'HighPass'}, 20), lessThan(-40));
    expect(eqRange([b], 0), 12);
    expect(eqRange([b], 15), 24);
  });
  testWidgets('audio output snapshot, mode/device and rate use native protocol',
      (tester) async {
    final client = AudioDspClient();
    await host(
        tester,
        AudioSettingsPage(
            client: client, palette: SymfoniumPalette.light, onOpenDsp: () {}));
    expect(find.text('WASAPI 共享'), findsOneWidget);
    expect(find.text('USB DAC'), findsOneWidget);
    for (final title in ['解码', 'DSP', '采样率', '硬件输出'])
      expect(find.text(title), findsOneWidget);
    expect(find.text('Bit-Perfect · 已确认'), findsOneWidget);
    expect(find.textContaining('缓存'), findsNothing);
    expect(find.textContaining('预载'), findsNothing);
    await tester.tap(find.text('WASAPI 独占'));
    await tester.pumpAndSettle();
    expect(client.calls, contains(containsPair('mode', 'WasapiExclusive')));
    final rate = find.descendant(
        of: find.byKey(const ValueKey('playback-rate')),
        matching: find.byType(Slider));
    await tester.ensureVisible(rate);
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(rate);
    slider.onChanged!(1.5);
    slider.onChangeEnd!(1.5);
    await tester.pumpAndSettle();
    expect(
        client.calls,
        contains(allOf(containsPair('command', 'audioSettings'),
            containsPair('operation', 'setRate'), containsPair('rate', 1.5))));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      '45 minute sleep maps to custom minutes and errors remain visible',
      (tester) async {
    final client = AudioDspClient();
    await host(
        tester,
        AudioSettingsPage(
            client: client, palette: SymfoniumPalette.dark, onOpenDsp: () {}),
        brightness: Brightness.dark);
    final sleep = find.byWidgetPredicate((w) =>
        w is DropdownButtonFormField<int> && w.decoration.labelText == '睡眠定时器');
    await tester.ensureVisible(sleep);
    await tester.pumpAndSettle();
    tester.widget<DropdownButtonFormField<int>>(sleep).onChanged!(45);
    await tester.pumpAndSettle();
    expect(
        client.calls,
        contains(allOf(containsPair('operation', 'setSleep'),
            containsPair('selection', 8), containsPair('minutes', 45))));
    client.fail = true;
    await tester.ensureVisible(find.text('ASIO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ASIO'));
    await tester.pumpAndSettle();
    expect(find.textContaining('设备已断开'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      '12 navigation entries, actual indicators, plugin slot and EQ drag',
      (tester) async {
    final client = AudioDspClient();
    await host(
        tester,
        legacyDspForTest(
            DspPage(client: client, palette: SymfoniumPalette.light)));
    const expected = [
      'profiles',
      'rack',
      'headroom',
      'rg',
      'src',
      'eq',
      'comp',
      'channel',
      'stereo',
      'matrix',
      'fir',
      'safety'
    ];
    expect(dspModules.map((m) => m.id), expected);
    double previousY = -1;
    for (final id in expected) {
      final nav = find.byKey(ValueKey('dsp-nav-$id'));
      expect(nav, findsOneWidget);
      final y = tester.getTopLeft(nav).dy;
      expect(y, greaterThan(previousY));
      previousY = y;
    }
    final dot =
        tester.widget<Container>(find.byKey(const ValueKey('dsp-active-eq')));
    expect((dot.decoration as BoxDecoration).color, Colors.green);
    expect(find.text('外部 DSP 插件槽'), findsOneWidget);
    expect(
        find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is EqResponsePainter),
        findsOneWidget);
    final curve = find.byKey(const ValueKey('eq-curve'));
    final rect = tester.getRect(curve);
    final node =
        eqPoint(client.eq['bands'][0] as Map<String, dynamic>, rect.size, 12) +
            rect.topLeft;
    await tester.dragFrom(node, const Offset(60, -40));
    await tester.pumpAndSettle();
    final sent = client.calls.lastWhere((c) => c['operation'] == 'set');
    final band = (sent['bands'] as List).first as Map;
    expect(band['freq'], greaterThan(1000));
    expect(band['gain'], greaterThan(0));
    expect(band['q'], 1);
    expect(band['type'], 'Peaking');
  });
  testWidgets('self describing controls use value/index and refresh activation',
      (tester) async {
    final client = AudioDspClient();
    await host(
        tester,
        legacyDspForTest(DspPage(
            client: client,
            palette: SymfoniumPalette.dark,
            initialModule: 'headroom')),
        brightness: Brightness.dark);
    await tester.tap(find.byKey(const ValueKey('DspPowerHeadroom')));
    await tester.pumpAndSettle();
    expect(
        client.calls,
        contains(allOf(
            containsPair('operation', 'setControl'),
            containsPair('module', 'headroom'),
            containsPair('name', 'DspPowerHeadroom'),
            containsPair('value', true))));
    final dot = tester
        .widget<Container>(find.byKey(const ValueKey('dsp-active-headroom')));
    expect((dot.decoration as BoxDecoration).color, Colors.green);
    final combo = find.byWidgetPredicate((w) =>
        w is DropdownButtonFormField<int> &&
        w.decoration.labelText == 'ReplayGain 模式');
    tester.widget<DropdownButtonFormField<int>>(combo).onChanged!(1);
    await tester.pumpAndSettle();
    expect(
        client.calls,
        contains(allOf(containsPair('operation', 'setControl'),
            containsPair('index', 1))));
    final slider = find.descendant(
        of: find.byKey(const ValueKey('AudioFxSafetyHeadroomSlider')),
        matching: find.byType(Slider));
    tester.widget<Slider>(slider).onChangeEnd!(-6);
    await tester.pumpAndSettle();
    expect(
        client.calls,
        contains(allOf(containsPair('operation', 'setControl'),
            containsPair('value', -6))));
    expect(find.text('就绪'), findsOneWidget);
  });
  testWidgets('profiles and rack retain dedicated native operations',
      (tester) async {
    final client = AudioDspClient();
    await host(
        tester,
        legacyDspForTest(DspPage(
            client: client,
            palette: SymfoniumPalette.light,
            initialModule: 'profiles')));
    await tester.enterText(find.byType(TextField), '夜间');
    await tester.tap(find.text('新建听音方案'));
    await tester.pumpAndSettle();
    for (final entry in {
      '应用': 'profileApply',
      '更新': 'profileUpdate',
      '删除': 'profileDelete'
    }.entries) {
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(
          client.calls,
          contains(allOf(containsPair('operation', entry.value),
              containsPair('name', '夜间'))));
    }
    await tester.tap(find.byKey(const ValueKey('dsp-nav-rack')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('下移').first);
    await tester.pumpAndSettle();
    expect(
        client.calls,
        contains(allOf(containsPair('operation', 'rackMove'),
            containsPair('index', 0), containsPair('delta', 1))));
  });
  testWidgets('settings routes playback and first level DSP entry to new pages',
      (tester) async {
    final client = AudioDspClient();
    await host(
        tester,
        SymfoniumSettingsPage(
            client: client,
            palette: SymfoniumPalette.light,
            isDark: false,
            onToggleTheme: () {},
            homeConfig: HomeSectionConfig(),
            onHomeConfigChanged: () {},
            audioReadout: null,
            onRefreshAudioReadout: () {},
            trackCount: 0,
            albumCount: 0));
    await tester.tap(find.text('播放与音频'));
    await tester.pumpAndSettle();
    expect(find.byType(AudioSettingsPage), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DSP 与参数 EQ'));
    await tester.pumpAndSettle();
    expect(find.byType(DspPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('immersive DSP button closes overlay before opening DSP',
      (tester) async {
    final client = AudioDspClient();
    final order = <String>[];
    bool immersive = true;
    await host(
        tester,
        StatefulBuilder(
            builder: (context, update) => immersive
                ? NowPlayingOverlay(
                    palette: SymfoniumPalette.light,
                    client: client,
                    playback: const LivePlaybackState(),
                    dynamicFill: null,
                    dynamicAccent: null,
                    onClose: () => order.add('close'),
                    onTogglePlay: () {},
                    onPrevious: () {},
                    onNext: () {},
                    onToggleFavorite: () {},
                    onOpenQueue: () {},
                    onOpenAudioSettings: () => order.add('audio'),
                    onOpenDsp: () {
                      order.add('dsp');
                      update(() => immersive = false);
                    },
                    onSeekSeconds: (_) {},
                    onVolumeChanged: (_) {},
                    onCycleOrder: (_) {})
                : DspPage(client: client, palette: SymfoniumPalette.light)));
    await tester.tap(find.byTooltip('DSP / 参数 EQ'));
    await tester.pumpAndSettle();
    expect(order, ['close', 'dsp']);
    expect(find.byType(NowPlayingOverlay), findsNothing);
    expect(find.byType(DspPage), findsOneWidget);
  });
}
