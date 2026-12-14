import 'package:celeste_ui/pages/desktop_lrc_editor.dart';
import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/pages/desktop_lyrics_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Client extends CelestePipeClient {
  final calls = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    expect(command, 'desktop');
    calls.add(extra!);
    return {
      'ok': true,
      'data': {
        'trackId': 'demo',
        'title': '深蓝时刻',
        'offset': extra['offset'] ?? 0,
        'highlight': 'word',
        'secondary': 'translation',
        'desktopLyrics': true,
        'desktopLyricsLocked': extra['action'] == 'lyricState',
        'screens': 2,
        'monitor': -1
      }
    };
  }
}

void main() {
  test('Retiming preserves word and additional line stamps', () {
    expect(retimeDesktopLine('[00:01.00][00:08.00]星<00:00.50>光', 0, 2.5),
        '[00:02.50][00:08.00]星<00:00.50>光');
  });
  testWidgets('One stamp advances past translation and undo restores both',
      (tester) async {
    const original = '[00:01.00]星光\n[00:01.00]Starlight\n[00:03.00]海里';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => editDesktopLrc(context,
                        initialText: original,
                        readPosition: () async => 2.5,
                        seek: (t) async {},
                        togglePlay: () async {}),
                    child: const Text('编辑'))))));
    for (final action in ['编辑', '打点并下一句']) {
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    String value() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(value(), original.replaceAll('00:01.00', '00:02.50'));
    expect(find.text('第 2/2 句'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(value(), original);
  });

  testWidgets(
      'Desktop lyrics unlock, per-track timing, source and screen controls',
      (tester) async {
    final client = _Client();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: DesktopLyricsSettings(
                    client: client,
                    defs: const [],
                    field: (_) => const SizedBox(),
                    reload: () async {})))));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tap('解锁桌面歌词');
    expect(client.calls.last['action'], 'unlockLyrics');
    await tap('同步');
    await tap('提前 0.1 秒');
    expect(client.calls.last, containsPair('trackId', 'demo'));
    expect(client.calls.last['offset'], -100);
    await tap('排版');
    await tap('音译');
    expect(client.calls.last['Secondary'], 'roman');
    await tap('歌词源');
    expect(find.text('选择 LRC'), findsOneWidget);
    await tap('窗口');
    await tap('显示器 2');
    expect(client.calls.last['Monitor'], 1);
  });
}
