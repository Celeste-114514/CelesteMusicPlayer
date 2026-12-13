import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/pages/settings_subpages.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Pack2Client extends CelestePipeClient {
  final commands = <Map<String, dynamic>>[];
  bool fail = false;
  @override
  Future<String?> resolveCoverPath(String trackId, {int size = 240}) async =>
      null;
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    commands.add({'command': command, ...?extra});
    if (fail) return {'ok': false, 'error': '连接已断开'};
    dynamic data = <String, dynamic>{};
    if (command == 'settings') {
      data = {
        'revision': 2,
        'groups': [
          {'id': 'lyrics', 'label': '歌词与封面'},
          {'id': 'general', 'label': '常规与启动'}
        ],
        'defs': [
          {
            'id': 'HideBlankLyricLines',
            'label': '隐藏空歌词行',
            'kind': 'bool',
            'group': 'lyrics'
          },
          {
            'id': 'EnableSmtc',
            'label': '接入系统媒体控制',
            'kind': 'bool',
            'group': 'system'
          },
          {
            'id': 'DsdCachePath',
            'label': 'DSD 预载缓存目录',
            'kind': 'folder',
            'group': 'storage'
          },
        ],
        'values': {'HideBlankLyricLines': false, 'EnableSmtc': true},
        if (extra?['operation'] == 'folders')
          'folders': [
            {'path': r'C:\Music', 'exists': true, 'tracks': 2}
          ],
        if (extra?['operation'] == 'cache') 'transcode': {'size': '1 MB'},
        'defaults': {'TogglePlay': 'Ctrl+Alt+P'},
        'registered': ['.flac'],
      };
    }
    if (command == 'sources')
      data = {
        'sources': [
          for (final p in networkProviders.keys)
            {
              'id': p,
              'provider': p,
              'name': '${networkProviders[p]} 库',
              'endpoint': 'https://music.example',
              'enabled': true,
              'job': {'running': false},
              'revision': 1
            }
        ]
      };
    if (command == 'browse')
      data = {
        'playlists': [
          {'name': '收藏歌单'}
        ]
      };
    if (command == 'trackAction') data = {'favorite': false};
    return {'ok': true, 'data': data};
  }
}

void main() {
  const p = SymfoniumPalette.dark;
  final track = TrackItem.fromJson(
      {'id': 't1', 'title': 'Song', 'artist': 'Artist', 'duration': 180});
  final album = AlbumGroup(
      name: 'Album',
      artist: 'Artist',
      year: 2026,
      coverTrackId: 't1',
      tracks: [track]);
  final artist = ArtistGroup(
      name: 'Artist', coverTrackId: 't1', albums: [album], tracks: [track]);
  Future<void> mount(WidgetTester tester, Widget child) async {
    tester.view.resetPhysicalSize();
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true), home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester tester, Finder target) async {
    await tester.tap(target, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
  }

  testWidgets('artist secondary menu cascades and sends next', (tester) async {
    final c = Pack2Client();
    await mount(
        tester,
        ArtistsGridPage(
            palette: p,
            client: c,
            artists: [artist],
            onBack: () {},
            onOpenArtist: (_) {},
            onPlayTracks: (_) {}));
    await rightClick(tester, find.text('Artist'));
    expect(find.text('复制艺术家信息'), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('更改用户评分')));
    await tester.pumpAndSettle();
    expect(find.text('5 星'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('下一首播放')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一首播放'));
    await tester.pumpAndSettle();
    expect(
        c.commands.any(
            (v) => v['command'] == 'trackAction' && v['operation'] == 'next'),
        isTrue);
    await mouse.removePointer();
  });
  testWidgets(
      'artist multi-select deduplicates tracks and dispatches batch actions',
      (tester) async {
    final c = Pack2Client();
    await mount(
        tester,
        ArtistsGridPage(
            palette: p,
            client: c,
            artists: [artist],
            onBack: () {},
            onOpenArtist: (_) => fail('should select'),
            onPlayTracks: (_) {}));
    await tester.tap(find.text('多选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artist'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 / 1'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.tap(find.text('加入队列'));
    await tester.pumpAndSettle();
    expect(c.commands.last, containsPair('operation', 'addQueue'));
    await tester.tap(find.text('播放').last);
    await tester.pumpAndSettle();
    expect(c.commands.last, containsPair('command', 'playAll'));
    expect(c.commands.last['trackIds'], ['t1']);
  });
  testWidgets('artist detail album secondary menu and overflow work',
      (tester) async {
    final c = Pack2Client();
    await mount(
        tester,
        ArtistDetailPage(
            palette: p,
            client: c,
            artist: artist,
            currentTrackId: '',
            onBack: () {},
            onOpenAlbum: (_) {},
            onPlayTrack: (_) {},
            onPlayTracks: (_) {}));
    await rightClick(tester, find.byType(AlbumCoverTile));
    expect(find.text('整张加入歌单'), findsOneWidget);
    await tester.tapAt(const Offset(1100, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('艺术家菜单'));
    await tester.pumpAndSettle();
    expect(find.text('复制艺术家信息'), findsOneWidget);
  });
  testWidgets(
      'sources show local folders and all seven providers and save commands',
      (tester) async {
    final c = Pack2Client();
    await mount(tester, MediaSourcesPage(palette: p, client: c, onBack: () {}));
    expect(find.text(r'C:\Music'), findsOneWidget);
    await tester.tap(find.text('新建网络源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebDAV').last);
    await tester.pumpAndSettle();
    for (final name in networkProviders.values) {
      expect(find.text(name), findsWidgets);
    }
    await tester.tap(find.text('Jellyfin').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '名称'), '测试库');
    await tester.enterText(find.widgetWithText(TextField, '服务器地址（http/https）'),
        'https://music.example');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
        c.commands.any((v) =>
            v['command'] == 'sources' &&
            v['operation'] == 'save' &&
            v['provider'] == 'jellyfin'),
        isTrue);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('lyrics reads and patches host settings', (tester) async {
    final c = Pack2Client();
    await mount(
        tester, LyricsSettingsPage(palette: p, client: c, onBack: () {}));
    await tester.tap(find.text('隐藏空歌词行'));
    await tester.pumpAndSettle();
    expect(
        c.commands.any((v) =>
            v['operation'] == 'patch' &&
            (v['changes'] as Map)['HideBlankLyricLines'] == true),
        isTrue);
    expect(find.textContaining('ECHO'), findsNothing);
  });
  testWidgets('cache system reads stats and patches without obsolete cache',
      (tester) async {
    final c = Pack2Client();
    await mount(tester,
        GeneralSystemSettingsPage(palette: p, client: c, onBack: () {}));
    expect(find.textContaining('DSD'), findsNothing);
    expect(find.textContaining('ECHO'), findsNothing);
    await tester.tap(find.text('接入系统媒体控制'));
    await tester.pumpAndSettle();
    expect(
        c.commands.any((v) =>
            v['operation'] == 'patch' &&
            (v['changes'] as Map)['EnableSmtc'] == false),
        isTrue);
    expect(
        c.commands
            .any((v) => v['operation'] == 'hotkeys' && v['action'] == 'get'),
        isTrue);
  });
  testWidgets('advanced reset, diagnostics and update use real commands',
      (tester) async {
    final c = Pack2Client();
    await mount(
        tester, AdvancedAboutPage(palette: p, client: c, onBack: () {}));
    await tester.tap(find.text('恢复 歌词与封面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(
        c.commands
            .any((v) => v['operation'] == 'reset' && v['group'] == 'lyrics'),
        isTrue);
    await tester.tap(find.text('连接与后台诊断信息'));
    await tester.pumpAndSettle();
    expect(c.commands.any((v) => v['command'] == 'diagnostics'), isTrue);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('在线检查更新'));
    await tester.tap(find.text('在线检查更新'));
    await tester.pumpAndSettle();
    expect(
        c.commands
            .any((v) => v['operation'] == 'update' && v['action'] == 'check'),
        isTrue);
    expect(find.textContaining('ECHO'), findsNothing);
  });
}
