import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/main.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/dsp_page.dart';
import 'package:celeste_ui/pages/home_page.dart';
import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/pages/tag_editor_page.dart';
import 'package:celeste_ui/widgets/auxiliary_dialogs.dart';
import 'package:celeste_ui/widgets/celeste_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _trackJson = {
  'id': 't1',
  'title': '北京故事',
  'artist': '崔健',
  'album': '红旗下的蛋',
  'duration': 301.0,
  'codec': 'flac',
  'bits': 24,
  'sampleRate': 96000,
};

/// 壳层测试用的假管道客户端：不拉起真实后台，事件可由测试主动注入。
class ShellClient extends CelestePipeClient {
  final push = StreamController<Map<String, dynamic>>.broadcast();
  final commands = <String>[];

  @override
  Stream<Map<String, dynamic>> get events => push.stream;

  @override
  bool get isConnected => true;

  @override
  Future<bool> connect(
          {String? backendExePath, bool enableEchoNative = true}) async =>
      true;

  @override
  Future<String?> resolveCoverPath(String trackId, {int size = 240}) async =>
      null;

  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    commands.add(command);
    if (command == 'ready') {
      return {
        'ok': true,
        'data': {
          'tracks': [_trackJson],
          'albums': []
        }
      };
    }
    if (command == 'audioReadout') {
      return {
        'ok': true,
        'data': {
          'mode': 'WASAPI 独占',
          'deviceFormat': '24 bit / 96 kHz',
          'bufferMs': 100
        }
      };
    }
    if (command == 'audioChain') {
      return {
        'ok': true,
        'data': {
          'nodes': [
            {
              'title': 'DSP · 31 段 EQ',
              'stateText': '处理中',
              'latencyMs': 1.5
            }
          ],
          'techTags': [
            {'text': '均衡器已启用', 'tone': 'accent'}
          ]
        }
      };
    }
    if (command == 'dsp') {
      return {
        'ok': true,
        'data': {
          'enabled': true,
          'preampDb': 0.0,
          'bands': [
            {
              'enabled': true,
              'freq': 1000.0,
              'gain': 0.0,
              'q': 1.0,
              'type': 'Peaking'
            }
          ],
          'modules': {}
        }
      };
    }
    return {'ok': true, 'data': {}};
  }

  @override
  Future<void> dispose() async {
    await push.close();
    await super.dispose();
  }
}

void main() {
  Future<void> mount(WidgetTester tester, Widget child,
      {Size size = const Size(1400, 1100)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  group('7 套内置主题预设', () {
    late Directory temp;
    late UiProfileController controller;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('celeste-pack6-');
      controller =
          UiProfileController(file: File('${temp.path}/profile.json'));
    });
    tearDown(() async {
      controller.dispose();
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    test('预设清单齐全且参数精准', () {
      expect(builtInThemePresets.length, 7);
      expect(builtInThemePresets.map((p) => p.id).toSet().length, 7);
      final byId = {for (final p in builtInThemePresets) p.id: p.profile};
      expect(byId['studioFrosted']!.surfaceMaterial, 'frosted');
      expect(byId['studioFrosted']!.seedColorValue, 0xffe2e8f0);
      expect(byId['studioFrosted']!.cornerRadius, 8);
      expect(byId['studioFrosted']!.seekBarStyle, 'basic');
      expect(byId['studioFrosted']!.miniBarLayout, 'pcStandard');
      expect(byId['studioFrosted']!.lyricMainSize, 30);
      expect(byId['studioFrosted']!.lyricBold, true);
      expect(byId['studioFrosted']!.lyricCentered, true);
      expect(byId['studioFrosted']!.lyricLineSpacing, 30);
      expect(byId['deepSeaCapsule']!.themeMode, 'amoled');
      expect(byId['deepSeaCapsule']!.seedColorValue, 0xffff6600);
      expect(byId['deepSeaCapsule']!.dynamicNowPlayingColor, true);
      expect(byId['deepSeaCapsule']!.miniBarLayout, 'symfoniumCompact');
      expect(byId['deepSeaCapsule']!.miniBarFloating, true);
      expect(byId['deepSeaCapsule']!.seekBarStyle, 'wave');
      expect(byId['deepSeaCapsule']!.lyricLineSpacing, 27);
      expect(byId['emeraldContrast']!.seedColorValue, 0xff00ff99);
      expect(byId['emeraldContrast']!.highContrast, true);
      expect(byId['emeraldContrast']!.miniBarLayout, 'pcStandard');
      expect(byId['emeraldContrast']!.seekBarStyle, 'basic');
      expect(byId['emeraldContrast']!.lyricCentered, true);
      expect(byId['emeraldContrast']!.lyricLineSpacing, 18);
      expect(byId['crimsonImmersive']!.seedColorValue, 0xffe22728);
      expect(byId['crimsonImmersive']!.surfaceMaterial, 'frosted');
      expect(byId['crimsonImmersive']!.cornerRadius, 14);
      expect(byId['crimsonImmersive']!.miniBarLayout, 'topProgress');
      expect(byId['crimsonImmersive']!.lyricCentered, false);
      expect(byId['crimsonImmersive']!.lyricBold, true);
      expect(byId['crimsonImmersive']!.lyricLineSpacing, 25);
      expect(byId['stellarWaveform']!.seedColorValue, 0xffff3300);
      expect(byId['stellarWaveform']!.highContrast, true);
      expect(byId['stellarWaveform']!.dynamicNowPlayingColor, true);
      expect(byId['stellarWaveform']!.cornerRadius, 16);
      expect(byId['stellarWaveform']!.seekBarStyle, 'waveform');
      expect(byId['stellarWaveform']!.miniBarLayout, 'symfoniumCompact');
      expect(byId['stellarWaveform']!.lyricMainSize, 30);
      expect(byId['stellarWaveform']!.lyricCentered, false);
      expect(byId['stellarWaveform']!.lyricLineSpacing, 25);
      expect(byId['ultraBlackHalo']!.themeMode, 'amoled');
      expect(byId['ultraBlackHalo']!.highContrast, true);
      expect(byId['ultraBlackHalo']!.cornerRadius, 14);
      expect(byId['ultraBlackHalo']!.nowPlayingBgBlur, 100);
      expect(byId['ultraBlackHalo']!.seekBarStyle, 'basic');
      expect(byId['ultraBlackHalo']!.lyricMainSize, 21);
      expect(byId['ultraBlackHalo']!.lyricCentered, true);
      expect(byId['ultraBlackHalo']!.lyricLineSpacing, 10);
      expect(byId['pureBlackHiFi']!.themeMode, 'amoled');
      expect(byId['pureBlackHiFi']!.seedColorValue, 0xffffffff);
      expect(byId['pureBlackHiFi']!.highContrast, true);
      expect(byId['pureBlackHiFi']!.cornerRadius, 8);
      expect(byId['pureBlackHiFi']!.miniBarLayout, 'topProgress');
      expect(byId['pureBlackHiFi']!.lyricMainSize, 30);
      expect(byId['pureBlackHiFi']!.lyricBold, true);
      expect(byId['pureBlackHiFi']!.lyricCentered, false);
      expect(byId['pureBlackHiFi']!.lyricLineSpacing, 33);
      expect(celesteDefaultPreset.profile.toJson(), UiProfile().toJson());
    });

    testWidgets('精选条一键应用全部 7 套预设，可继续微调并导出', (tester) async {
      await mount(tester,
          InterfaceCustomizerPage(controller: controller, embedded: true));
      expect(find.text('内置风格预设'), findsOneWidget);
      for (final preset in builtInThemePresets) {
        final card = find.byKey(ValueKey('preset-${preset.id}'));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(controller.profile.toJson(), preset.profile.toJson(),
            reason: '预设 ${preset.name} 应被完整应用');
        expect(find.text('已应用预设：${preset.name} · 可继续微调或导出 JSON'),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      controller.patch({'cornerRadius': 11});
      expect(controller.profile.cornerRadius, 11);
      final exported =
          jsonDecode(controller.profile.toExportJson()) as Map<String, dynamic>;
      expect(exported['format'], 'celeste-ui-profile');
      expect((exported['profile'] as Map)['cornerRadius'], 11);
      final defaultCard =
          find.byKey(ValueKey('preset-${celesteDefaultPreset.id}'));
      await tester.ensureVisible(defaultCard);
      await tester.pumpAndSettle();
      await tester.tap(defaultCard);
      await tester.pumpAndSettle();
      expect(controller.profile.toJson(), UiProfile().toJson());
    });
  });

  group('统一风格辅助窗口', () {
    testWidgets('快捷键速查窗分三组渲染且无溢出', (tester) async {
      await mount(tester, const ShortcutsGuideDialog());
      expect(find.byType(CelesteDialog), findsOneWidget);
      for (final (title, _, _) in ShortcutsGuideDialog.groups) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('播放 / 暂停'), findsOneWidget);
      expect(find.text('保存全部标签修改'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('音频链路浮窗展示读数并可跳转音效处理', (tester) async {
      var opened = false;
      await mount(
          tester,
          AudioStatusDialog(
              readout: const {
                'mode': 'WASAPI 独占',
                'deviceFormat': '24 bit / 96 kHz',
                'bufferMs': 100
              },
              chain: const {
                'nodes': [
                  {
                    'title': 'DSP · 31 段 EQ',
                    'stateText': '处理中',
                    'latencyMs': 1.5
                  }
                ]
              },
              track: TrackItem.fromJson(_trackJson),
              onOpenDsp: () => opened = true));
      expect(find.text('实时音频链路'), findsOneWidget);
      expect(find.text('FLAC'), findsOneWidget);
      expect(find.text('96 kHz'), findsOneWidget);
      expect(find.text('24 bit'), findsOneWidget);
      expect(find.text('WASAPI 独占'), findsOneWidget);
      expect(find.text('处理中'), findsOneWidget);
      expect(find.text('100 ms'), findsOneWidget);
      expect(find.text('1.5 ms'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('打开音效处理'));
      expect(opened, true);
    });

    testWidgets('音频链路浮窗缺数据时显示「—」不编数', (tester) async {
      await mount(tester, const AudioStatusDialog());
      expect(find.text('—'), findsWidgets);
      expect(find.text('未在播放'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('关于窗口展示标识版本与许可，小窗口也不溢出', (tester) async {
      await mount(tester, const AboutCelesteDialog(version: '26.12.14'),
          size: const Size(560, 460));
      expect(find.text('关于 Celeste'), findsOneWidget);
      expect(find.text('Celeste Music Player'), findsOneWidget);
      expect(find.text('版本 26.12.14'), findsOneWidget);
      expect(find.text('桌面引擎'), findsOneWidget);
      expect(find.text('开源许可'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('快捷键速查窗在小窗口内可滚动不溢出', (tester) async {
      await mount(tester, const ShortcutsGuideDialog(),
          size: const Size(560, 420));
      expect(tester.takeException(), isNull);
    });
  });

  group('托盘/后台事件联动', () {
    late ShellClient client;
    final windowCalls = <String>[];

    setUp(() {
      client = ShellClient();
      windowCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('celeste/window'),
              (call) async {
        windowCalls.add(call.method);
        if (call.method == 'isMaximized' || call.method == 'toggleMaximize') {
          return false;
        }
        return true;
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('celeste/window'), null);
    });

    Future<void> mountShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          home: SymfoniumShell(
              isDark: true, onToggleTheme: () {}, client: client)));
      await tester.pumpAndSettle();
    }

    testWidgets('ui.navigate 事件路由到 dsp / settings / tags / home',
        (tester) async {
      await mountShell(tester);
      expect(find.byType(SymfoniumHomePage), findsOneWidget);

      client.push.add(
          {'kind': 'celeste.event', 'event': 'ui.navigate', 'target': 'dsp'});
      await tester.pumpAndSettle();
      expect(find.byType(DspPage), findsOneWidget);

      client.push.add({
        'kind': 'celeste.event',
        'event': 'ui.navigate',
        'target': 'settings'
      });
      await tester.pumpAndSettle();
      expect(find.byType(SymfoniumSettingsPage), findsOneWidget);

      client.push.add(
          {'kind': 'celeste.event', 'event': 'ui.navigate', 'target': 'tags'});
      await tester.pumpAndSettle();
      expect(find.byType(TagEditorPage), findsOneWidget);

      client.push.add(
          {'kind': 'celeste.event', 'event': 'ui.navigate', 'target': 'home'});
      await tester.pumpAndSettle();
      expect(find.byType(SymfoniumHomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('window.show 置顶主窗口，app.exit 通知前端关闭', (tester) async {
      await mountShell(tester);
      client.push.add({'kind': 'celeste.event', 'event': 'window.show'});
      await tester.pumpAndSettle();
      expect(windowCalls, contains('show'));
      client.push.add({'kind': 'celeste.event', 'event': 'app.exit'});
      await tester.pumpAndSettle();
      expect(windowCalls, contains('close'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('底栏音质徽章点击弹出音频链路浮窗并可跳转音效处理', (tester) async {
      await mountShell(tester);
      client.push.add({
        'kind': 'celeste.state',
        'state': {
          'trackId': 't1',
          'title': '北京故事',
          'artist': '崔健',
          'playing': true,
          'duration': 301.0,
          'position': 10.0,
          'volume': 80.0
        }
      });
      await tester.pumpAndSettle();
      final badge = find.byKey(const ValueKey('audio_quality_badge'));
      expect(badge, findsOneWidget);
      expect(find.text('FLAC · 24-bit/96kHz'), findsOneWidget);
      await tester.tap(badge);
      await tester.pumpAndSettle();
      expect(find.byType(AudioStatusDialog), findsOneWidget);
      expect(find.text('WASAPI 独占'), findsOneWidget);
      await tester.tap(find.text('打开音效处理'));
      await tester.pumpAndSettle();
      expect(find.byType(AudioStatusDialog), findsNothing);
      expect(find.byType(DspPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('F1 打开快捷键速查窗', (tester) async {
      await mountShell(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsGuideDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsGuideDialog), findsNothing);
    });
  });
}
