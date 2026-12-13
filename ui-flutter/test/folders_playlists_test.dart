import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/pages/folders_page.dart';
import 'package:celeste_ui/pages/playlists_page.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/track_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class BrowseClient extends CelestePipeClient {
  final calls = <Map<String, dynamic>>[];
  bool emptyRoots = false, fail = false;
  final playlists = <String, List<String>>{
    'Evening': ['t1']
  };
  @override
  Future<String?> resolveCoverPath(String trackId, {int size = 240}) async =>
      null;
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    final args = extra ?? {};
    calls.add({'command': command, ...args});
    if (fail) return {'ok': false, 'error': 'Connection lost'};
    Object data = {};
    if (command == 'folders') {
      data = switch (args['operation']) {
        'roots' => {
            'nodes': emptyRoots
                ? []
                : [
                    {
                      'id': 'root',
                      'name': 'Music',
                      'path': r'D:\Music',
                      'folder': true
                    }
                  ],
            'rootCount': emptyRoots ? 0 : 1
          },
        'children' => {
            'nodes': args['nodeId'] == 'root'
                ? [
                    {
                      'id': 'album',
                      'name': 'Album',
                      'path': r'D:\Music\Album',
                      'folder': true
                    }
                  ]
                : [
                    {
                      'id': 'file',
                      'name': 'Song.flac',
                      'path': r'D:\Music\Album\Song.flac',
                      'folder': false
                    },
                    {
                      'id': 'unknown',
                      'name': 'New.flac',
                      'path': r'D:\Music\Album\New.flac',
                      'folder': false
                    }
                  ]
          },
        'songs' => {
            'tracks': [
              {'id': 'new-track', 'songTitle': 'New Song', 'duration': 42}
            ]
          },
        _ => {},
      };
    } else if (command == 'browse') {
      switch (args['operation']) {
        case 'createPlaylist':
          playlists[args['name']] = [];
        case 'renamePlaylist':
          playlists[args['newName']] = playlists.remove(args['name'])!;
        case 'deletePlaylist':
          playlists.remove(args['name']);
        case 'removeFromPlaylist':
          playlists[args['name']]!.remove(args['trackId']);
      }
      data = {
        'playlists': [
          for (final entry in playlists.entries)
            {'name': entry.key, 'trackIds': entry.value}
        ],
        'tracks': [
          {'id': 't1', 'favorite': true}
        ]
      };
    }
    return {'ok': true, 'data': data};
  }
}

final song = TrackItem.fromJson({
  'id': 't1',
  'title': 'Song',
  'artist': 'Artist',
  'album': 'Album',
  'filePath': r'D:\Music\Album\Song.flac',
  'duration': 120
});
Widget host(Widget page) => MaterialApp(home: Scaffold(body: page));
const palette = SymfoniumPalette.dark;

void main() {
  testWidgets(
      'media roots drill down, match tracks and navigate breadcrumbs and back',
      (tester) async {
    final client = BrowseClient();
    var exits = 0;
    await tester.pumpWidget(host(FoldersPage(
        palette: palette,
        client: client,
        tracks: [song],
        onBack: () => exits++)));
    await tester.pumpAndSettle();
    expect(find.text(r'D:\Music · 媒体源'), findsOneWidget);
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    expect(client.calls.last['nodeId'], 'root');
    await tester.tap(find.text('Album'));
    await tester.pumpAndSettle();
    expect(find.byType(TrackMenuRegion), findsNWidgets(2));
    expect(find.text('New Song'), findsOneWidget);
    final regions =
        tester.widgetList<TrackMenuRegion>(find.byType(TrackMenuRegion));
    expect(regions.map((r) => r.track.id), containsAll(['t1', 'new-track']));
    await tester.tap(find.text('New Song'));
    await tester.pumpAndSettle();
    expect(client.calls.last['operation'], 'play');
    expect(client.calls.last['nodeId'], 'unknown');
    await tester.tap(find.widgetWithText(TextButton, 'Music'));
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text(r'D:\Music · 媒体源'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    expect(exits, 1);
  });

  testWidgets('empty roots fall back to indexed local hierarchy and filtering',
      (tester) async {
    final client = BrowseClient()..emptyRoots = true;
    await tester.pumpWidget(host(FoldersPage(
        palette: palette, client: client, tracks: [song], onBack: () {})));
    await tester.pumpAndSettle();
    expect(find.text('未配置媒体源，正在显示曲库中的本地目录'), findsOneWidget);
    await tester.tap(find.text('D:\\'));
    await tester.pumpAndSettle();
    expect(find.text('Music'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pumpAndSettle();
    expect(find.text('Music'), findsNothing);
  });

  testWidgets(
      'playlist grid includes favorites, creates and opens managed detail',
      (tester) async {
    final client = BrowseClient();
    await tester.pumpWidget(host(PlaylistsHubPage(
        palette: palette, client: client, tracks: [song], onBack: () {})));
    await tester.pumpAndSettle();
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.text('Evening'), findsOneWidget);
    expect(find.byType(PlaylistCollage), findsNWidgets(2));
    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Morning');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('Morning'), findsOneWidget);
    expect(
        client.calls.any((c) =>
            c['operation'] == 'createPlaylist' && c['name'] == 'Morning'),
        isTrue);
    await tester.tap(find.text('Evening'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailPage), findsOneWidget);
    expect(find.byType(TrackMenuRegion), findsOneWidget);
    await tester.tap(find.byTooltip('播放'));
    await tester.pumpAndSettle();
    expect(client.calls.last['operation'], 'playPlaylist');
    await tester.tap(find.byTooltip('加入队列'));
    await tester.pumpAndSettle();
    expect(client.calls.last['operation'], 'queuePlaylist');
    await tester.tap(find.byTooltip('从本歌单移出'));
    await tester.pumpAndSettle();
    expect(find.text('歌单暂无曲目'), findsOneWidget);
    await tester.tap(find.byTooltip('重命名歌单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Night');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('Night'), findsOneWidget);
    await tester.tap(find.byTooltip('删除歌单'));
    await tester.pumpAndSettle();
    expect(client.playlists.containsKey('Night'), isTrue);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(client.playlists.containsKey('Night'), isFalse);
    expect(find.byType(PlaylistDetailPage), findsNothing);
    await tester.tap(find.text('我喜欢的音乐'));
    await tester.pumpAndSettle();
    expect(find.text('Song'), findsOneWidget);
    expect(find.byTooltip('删除歌单'), findsNothing);
    expect(find.byTooltip('从本歌单移出'), findsNothing);
  });

  testWidgets('backend errors remain visible with retry', (tester) async {
    final client = BrowseClient()..fail = true;
    await tester.pumpWidget(host(PlaylistsHubPage(
        palette: palette, client: client, tracks: [], onBack: () {})));
    await tester.pumpAndSettle();
    expect(find.textContaining('Connection lost'), findsOneWidget);
    client.fail = false;
    await tester.tap(find.textContaining('Connection lost'));
    await tester.pumpAndSettle();
    expect(find.text('我喜欢的音乐'), findsOneWidget);
  });
}
