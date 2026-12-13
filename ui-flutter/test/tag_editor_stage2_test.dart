import 'package:celeste_ui/models/tag_editor_model.dart';
import 'package:celeste_ui/pages/tag_editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'tag_editor_stage1_test.dart' show TagMock, track;

class MockTools extends TagMock {
  bool running = false;
  int polls = 0;
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    expect(command, 'tags');
    final a = extra!;
    final op = a['operation'];
    if (['list', 'read', 'write'].contains(op))
      return super.sendCommand(command, a);
    calls.add(a);
    final hit = {
      'title': 'New song',
      'artist': 'Singer',
      'index': 3,
      'track': 5,
      'year': 2026,
      'genre': 'Rock',
      'album': 'New album'
    };
    Map data = {};
    switch (op) {
      case 'rename':
        for (final row in a['rows']) {
          records[row['id']]!['file'] = row['file'];
        }
        records['next'] = {...records.remove('t1')!, 'id': 'next'};
        data = {
          'remap': {'t1': 'next'}
        };
      case 'batchTransform':
        data = {
          'rows': [
            {
              'id': 'next',
              'fields': {'title': 'TITLE 1'}
            }
          ]
        };
      case 'searchOnline':
      case 'searchLyrics':
        data = {
          'searchId': 's',
          'candidates': [hit]
        };
      case 'onlineDetail':
      case 'lyricPreview':
      case 'lyricSave':
      case 'coverOnline':
        expect(a['searchId'], 's');
        expect(a['index'], 3);
        data = {
          'candidate': hit,
          'text': 'mock lyrics',
          'results': [
            {'ok': true}
          ]
        };
      case 'lyricBatchStart':
        running = true;
      case 'lyricBatchStop':
        running = false;
      case 'lyricBatchStatus':
        polls++;
        data = {
          'running': running,
          'progress': {'total': 2, 'done': 1, 'saved': 1}
        };
      default:
        fail('Unexpected $op');
    }
    return {'ok': true, 'data': data};
  }
}

void main() {
  test('disc numbering follows descending display order without writing',
      () async {
    final c = MockTools();
    c.records['t2']!['disc'] = '2';
    final m = TagEditorModel(c);
    addTearDown(m.dispose);
    await m.load(['t1', 't2', 't3']);
    m.sort('file');
    m.number(1, 2, true, true);
    expect(m.drafts['t3'], {'track': '01', 'trackCount': '2'});
    expect(m.drafts['t2'], {'track': '01', 'trackCount': '1'});
    expect(m.drafts['t1'], {'track': '02', 'trackCount': '2'});
    expect(c.calls.last['operation'], 'read');
  });
  for (final name in ['自动编号', '模板互转', '在线匹配', '歌词搜索', '批量下载歌词']) {
    testWidgets(name, (tester) async {
      await tester.binding.setSurfaceSize(const Size(1700, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final c = MockTools();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: TagEditorPage(client: c, initialTracks: [
        track('t1'),
        if (['自动编号', '批量下载歌词'].contains(name)) track('t2')
      ]))));
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.textContaining(text).first;
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Iterable<Map> calls(String op) =>
          c.calls.where((e) => e['operation'] == op);
      await tap(name == '批量下载歌词' ? '歌词搜索' : name);
      switch (name) {
        case '自动编号':
          await tap('写入总轨数');
          await tap('应用到选中');
          expect(find.text('4 项待写变更'), findsOneWidget);
          expect(find.text('01'), findsWidgets);
          expect(
              find.byWidgetPredicate((w) =>
                  w is Text &&
                  w.data == '1' &&
                  w.style?.decoration == TextDecoration.lineThrough),
              findsOneWidget);
          await tap('撤销此项');
          expect(find.text('3 项待写变更'), findsOneWidget);
          expect(calls('write'), isEmpty);
          await tap('全部写入');
          expect(calls('write').single['rows'], [
            {
              'id': 't1',
              'fields': {'trackCount': '2'}
            },
            {
              'id': 't2',
              'fields': {'track': '02', 'trackCount': '2'}
            }
          ]);
        case '模板互转':
          await tester.enterText(
              find.byKey(const ValueKey('文件名模板')), '%artist% - %title%');
          await tester.pump();
          expect(find.text('1.flac → Artist - Title 1.flac'), findsOneWidget);
          await tap('执行重命名');
          expect(calls('rename').single['rows'], [
            {'id': 't1', 'file': 'Artist - Title 1.flac'}
          ]);
          await tap('大写');
          expect(calls('batchTransform').single['ids'], ['next']);
          expect(calls('batchTransform').single['mode'], 'upper');
          expect(find.text('TITLE 1'), findsWidgets);
          expect(calls('write'), isEmpty);
        case '在线匹配':
          await tap('搜索发行版');
          expect(calls('searchOnline').single['title'], 'Title 1');
          await tap('New song');
          expect(calls('onlineDetail'), hasLength(1));
          await tap('应用标签到草稿');
          expect(find.text('6 项待写变更'), findsOneWidget);
          await tap('应用在线封面');
          expect(calls('coverOnline').single['ids'], ['t1']);
          expect(c.calls.last['operation'], 'read');
          expect(calls('write'), isEmpty);
        case '歌词搜索':
          await tap('搜索歌词');
          await tap('New song');
          expect(find.text('mock lyrics'), findsOneWidget);
          await tap('保存歌词');
          expect(calls('lyricSave').single['ids'], ['t1']);
        case '批量下载歌词':
          await tap(name);
          expect(calls('lyricBatchStart').single['ids'], ['t1', 't2']);
          await tester.pump(const Duration(seconds: 1));
          expect(c.polls, greaterThan(1));
          expect(find.textContaining('成功 1'), findsOneWidget);
          await tap('停止');
          expect(c.running, isFalse);
          await tap(name);
          await tester.pumpWidget(const SizedBox());
          final before = c.polls;
          await tester.pump(const Duration(seconds: 3));
          expect(c.polls, before);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
