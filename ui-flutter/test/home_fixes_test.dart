import 'dart:convert';
import 'package:celeste_ui/main.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/theme/smooth_scroll.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('vertical wheel over horizontal shelf animates the outer list',
      (tester) async {
    final outer = ScrollController();
    final inner = ScrollController();
    await tester.pumpWidget(MaterialApp(
        scrollBehavior: const CelesteSmoothScrollBehavior(),
        home: Scaffold(
            body: ListView(controller: outer, children: [
          SizedBox(
              height: 180,
              child: ListView(
                  controller: inner,
                  scrollDirection: Axis.horizontal,
                  children: const [
                    SizedBox(width: 2000, child: Text('shelf'))
                  ])),
          const SizedBox(height: 2000),
        ]))));
    await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(100, 100), scrollDelta: Offset(0, 100)));
    expect(outer.offset, 0); // No native one-frame jump.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(outer.offset, greaterThan(0));
    expect(outer.offset, lessThan(118));
    expect(inner.offset, 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.down(const Offset(100, 100));
    final stopped = outer.offset;
    await tester.pump(const Duration(milliseconds: 200));
    expect(outer.offset, stopped);
    await mouse.up();
    await tester.pumpWidget(const SizedBox());
    outer.dispose();
    inner.dispose();
  });

  for (final playing in [false, true]) {
    testWidgets('now playing opens and closes with playback=$playing',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('celeste/pipe');
      Future<void> incoming(Map<String, dynamic> payload) async {
        tester.binding.channelBuffers.push(
            channel.name,
            const StandardMethodCodec()
                .encodeMethodCall(MethodCall('onLine', jsonEncode(payload))),
            (_) {});
      }

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
          (call) async {
        if (call.method == 'connect') return true;
        if (call.method == 'sendLine') {
          final request = jsonDecode(call.arguments as String) as Map;
          await incoming({
            'kind': 'celeste.reply',
            'requestId': request['requestId'],
            'ok': true,
            'data': request['command'] == 'ready'
                ? {'tracks': [], 'albums': []}
                : {}
          });
          return true;
        }
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const CelesteFlutterApp());
      await tester.pumpAndSettle();
      if (playing) {
        await incoming({
          'kind': 'celeste.state',
          'state': {'trackId': 't1', 'title': 'Test song', 'isPlaying': true}
        });
        await tester.pumpAndSettle();
      }
      final bar = find.byType(SymfoniumFloatingBar);
      await tester.tapAt(tester.getTopLeft(bar) + const Offset(80, 35));
      // Playback now has a continuously ticking disc; wait only for entry.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(NowPlayingOverlay), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingOverlay), findsNothing);
      await tester.tapAt(tester.getTopLeft(bar) + const Offset(80, 35));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(const Offset(600, 25));
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingOverlay), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
