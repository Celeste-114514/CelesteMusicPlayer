import 'dart:io';
import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/tag_editor_model.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/tag_editor_page.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/album_context_menu.dart';
import 'package:celeste_ui/widgets/track_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// No connect(), backend launch, library query or real audio I/O in this suite.
class TagMock extends CelestePipeClient {
  final calls = <Map<String, dynamic>>[];
  final records = <String, Map<String, dynamic>>{
    for (var i = 1; i <= 3; i++)
      't$i': {
        'id': 't$i',
        'ok': true,
        'file': '$i.flac',
        'title': 'Title $i',
        'artist': 'Artist',
        'album': 'Shared album',
        'year': '2020',
        'composer': 'Composer',
        'comment': 'Note',
        'lyrics': 'Lyrics',
        'track': '$i',
        'disc': '1',
        'cover': ''
      },
  };
  bool failWrite = false, omitResult = false;
  @override
  Future<String?> resolveCoverPath(String trackId, {int size = 240}) async =>
      null;
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    final args = extra ?? {};
    calls.add({'command': command, ...args});
    if (command != 'tags') return {'ok': true, 'data': {}};
    Object data = {};
    switch (args['operation']) {
      case 'list':
        data = {
          'rows': [for (final id in args['scopeIds'] as List) records[id]]
        };
      case 'read':
        data = {
          'tracks': [for (final id in args['ids'] as List) Map.of(records[id]!)]
        };
      case 'write':
        data = {
          'results': [
            if (!omitResult)
              for (final row in args['rows'] as List)
                {
                  'id': row['id'],
                  'ok': !failWrite,
                  'error': failWrite ? 'Fixture write failed' : ''
                }
          ]
        };
        if (!failWrite && !omitResult) {
          for (final row in args['rows'] as List) {
            records[row['id']]!
                .addAll(Map<String, dynamic>.from(row['fields']));
          }
        }
      case 'addPaths':
        data = {
          'ids': ['t3'],
          'rows': [records['t3']]
        };
    }
    return {'ok': true, 'data': data};
  }
}

TrackItem track(String id) => TrackItem.fromJson(
    {'id': id, 'title': id, 'artist': 'Artist', 'album': 'Album'});
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('single selection uses complete read tags', () async {
    final c = TagMock();
    final m = TagEditorModel(c);
    addTearDown(m.dispose);
    await m.load(['t1']);
    expect(m.common('title'), 'Title 1');
    expect(m.common('composer'), 'Composer');
    expect(m.common('lyrics'), 'Lyrics');
    expect(c.calls.last['operation'], 'read');
  });
  test('mixed title is a sentinel; only year is sent for both files', () async {
    final c = TagMock();
    final model = TagEditorModel(c);
    addTearDown(model.dispose);
    await model.load(['t1', 't2']);
    expect(model.common('title'), isNull);
    expect(model.common('album'), 'Shared album');
    model.edit('title', '<保留>');
    expect(model.drafts, isEmpty);
    model.edit('year', '2026');
    await model.save();
    final write = c.calls.singleWhere((r) => r['operation'] == 'write');
    expect(write['rows'], [
      {
        'id': 't1',
        'fields': {'year': '2026'}
      },
      {
        'id': 't2',
        'fields': {'year': '2026'}
      }
    ]);
    expect(c.records['t1']!['title'], 'Title 1');
    expect(c.records['t2']!['title'], 'Title 2');
    expect(model.drafts, isEmpty);
  });
  test(
      'shift range follows sorting and filtering, ctrl toggles, undo keeps originals',
      () async {
    final model = TagEditorModel(TagMock());
    addTearDown(model.dispose);
    await model.load(['t1', 't2', 't3']);
    await model.select('t1');
    await model.select('t3', shift: true);
    expect(model.selected, {'t1', 't2', 't3'});
    await model.select('t2', ctrl: true);
    expect(model.selected, {'t1', 't3'});
    model.sort('title');
    expect(model.visible, ['t1', 't2', 't3']);
    model.sort('title');
    expect(model.visible, ['t3', 't2', 't1']);
    model.filter('Title 2');
    expect(model.visible, ['t2']);
    model.filter('Shared album');
    expect(model.visible.length, 3);
    model.edit('year', '');
    expect(model.common('year'), '');
    model.undo();
    expect(model.common('year'), '2020');
    expect(model.drafts, isEmpty);
    await model.selectAll(invert: true);
    expect(model.selected, {'t2'});
  });
  test('failed or missing write results retain drafts for retry', () async {
    final c = TagMock();
    final m = TagEditorModel(c);
    addTearDown(m.dispose);
    await m.load(['t1']);
    m.edit('year', '2026');
    c.failWrite = true;
    await expectLater(m.save(), throwsStateError);
    expect(m.drafts['t1'], {'year': '2026'});
    c.failWrite = false;
    c.omitResult = true;
    await expectLater(m.save(), throwsStateError);
    expect(m.drafts, isNotEmpty);
    c.omitResult = false;
    await m.save();
    expect(m.drafts, isEmpty);
  });
  test('addPaths uses only an isolated temporary directory', () async {
    final directory =
        await Directory.systemTemp.createTemp('celeste-tags-stage1-');
    try {
      final fixture = File('${directory.path}/fixture.flac');
      await fixture.writeAsBytes([0, 1, 2]);
      final c = TagMock();
      final model = TagEditorModel(c);
      addTearDown(model.dispose);
      await model.addPaths([directory.path, fixture.path]);
      expect(model.selected, {'t3'});
      expect(model.common('title'), 'Title 3');
      expect(c.calls.first, {
        'command': 'tags',
        'operation': 'addPaths',
        'paths': [directory.path, fixture.path]
      });
    } finally {
      await directory.delete(recursive: true);
    }
  });
  test('read requests respect backend 60-file limit', () async {
    final c = TagMock();
    for (var i = 4; i <= 65; i++) {
      c.records['t$i'] = {...c.records['t1']!, 'id': 't$i'};
    }
    final m = TagEditorModel(c);
    addTearDown(m.dispose);
    await m.load(c.records.keys.toList());
    final reads = c.calls.where((r) => r['operation'] == 'read').toList();
    expect(reads.length, 2);
    expect((reads.first['ids'] as List).length, 60);
    expect((reads.last['ids'] as List).length, 5);
  });
  testWidgets(
      'panel shows mixed placeholder and Ctrl+S submits only edited year',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final c = TagMock();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TagEditorPage(
                client: c, initialTracks: [track('t1'), track('t2')]))));
    await tester.pumpAndSettle();
    final title =
        tester.widget<TextField>(find.byKey(const ValueKey('tag-title')));
    expect(title.controller!.text, '');
    expect(title.decoration!.hintText, '<保留>');
    expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('tag-album')))
            .controller!
            .text,
        'Shared album');
    await tester.enterText(find.byKey(const ValueKey('tag-year')), '2026');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
        (c.calls.singleWhere((r) => r['operation'] == 'write')['rows'] as List)
            .every((r) => r['fields'].toString() == '{year: 2026}'),
        isTrue);
    expect(tester.takeException(), isNull);
  });
  for (final album in [false, true]) {
    testWidgets(
        '${album ? 'album' : 'track'} context menu opens real editor and selects scope',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final c = TagMock(), tracks = [track('t1'), track('t2')];
      final palette =
          SymfoniumPalette.fromProfile(UiProfile(), Brightness.dark);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      onPressed: () {
                        if (album) {
                          showAlbumContextMenu(context,
                              position: const Offset(60, 60),
                              album: AlbumGroup(
                                  name: 'Album',
                                  artist: 'Artist',
                                  year: 2020,
                                  coverTrackId: 't1',
                                  tracks: tracks),
                              client: c,
                              palette: palette,
                              onPlay: (_) {});
                        } else {
                          showTrackContextMenu(context,
                              position: const Offset(60, 60),
                              track: tracks.first,
                              client: c,
                              palette: palette);
                        }
                      },
                      child: const Text('menu'))))));
      await tester.tap(find.text('menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(album ? '编辑专辑标签' : '编辑标签'));
      await tester.pumpAndSettle();
      expect(find.byType(TagEditorPage), findsOneWidget);
      expect(find.text('已选 ${album ? 2 : 1} / 共 ${album ? 2 : 1} 首'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  test('tags can be pinned through navigation profile', () {
    expect(
        UiProfile().copyWith({
          'navItems': ['home', 'tags', 'settings']
        }).navItems,
        contains('tags'));
  });
}
