import 'package:celeste_ui/widgets/celeste_dialog.dart';
import 'dart:async';

import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/pages/home_page.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/theme/motion_system.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:celeste_ui/widgets/track_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:celeste_ui/widgets/cascading_context_menu.dart';
import 'package:celeste_ui/widgets/album_context_menu.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

class FakeClient extends CelestePipeClient {
  final commands = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    commands.add({'command': command, ...?extra});
    return {
      'ok': true,
      'data': {
        'favorite': false,
        'lyricState': 'none',
        'canDelete': true,
        'playlists': [
          {'name': 'Favorites'}
        ]
      }
    };
  }

  @override
  Future<String?> resolveCoverPath(String trackId, {int size = 240}) async =>
      null;
}

void main() {
  const p = SymfoniumPalette.dark;
  void noop() {}
  final track = TrackItem.fromJson(
      {'id': 't1', 'title': 'Song', 'artist': 'Artist', 'duration': 180});
  setUp(() {
    CelesteMotion.speedScale = 1;
    TrackViewState.instance.hidden.clear();
    TrackViewState.instance.excluded.clear();
    TrackViewState.instance.blocked.clear();
  });
  tearDown(() => CelesteMotion.speedScale = 1);

  testWidgets(
      'disc freezes at its current angle and resumes across track changes',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = FakeClient();
    Widget overlay(bool playing, {String id = 't1'}) => MaterialApp(
            home: Scaffold(
                body: NowPlayingOverlay(
          palette: p,
          client: client,
          playback: LivePlaybackState(isPlaying: playing, trackId: id),
          dynamicFill: null,
          dynamicAccent: null,
          onClose: noop,
          onTogglePlay: noop,
          onPrevious: noop,
          onNext: noop,
          onToggleFavorite: noop,
          onOpenQueue: noop,
          onOpenAudioSettings: noop,
          onSeekSeconds: (_) {},
          onVolumeChanged: (_) {},
          onCycleOrder: (_) {},
        )));
    Animation<double> turns() => tester
        .widget<RotationTransition>(find.byKey(const ValueKey('rotating-disc')))
        .turns;
    await tester.pumpWidget(overlay(true));
    await tester.pump(const Duration(seconds: 3));
    expect(turns().value, greaterThan(0));
    await tester.pumpWidget(overlay(false));
    final frozen = turns().value;
    await tester.pump(const Duration(seconds: 2));
    expect(turns().value, frozen);
    await tester.pumpWidget(overlay(true, id: 't2'));
    await tester.pump(const Duration(milliseconds: 500));
    // The outgoing track's switcher has completed by now.
    expect(turns().value, greaterThan(frozen));
    CelesteMotion.speedScale = 0;
    await tester.pumpWidget(overlay(true, id: 't2'));
    final reduced = turns().value;
    await tester.pump(const Duration(seconds: 1));
    expect(turns().value, reduced);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('horizontal shelf exposes arrows only where content remains',
      (tester) async {
    final client = FakeClient();
    final albums = List.generate(
        10,
        (i) => AlbumGroup(
            name: 'Album $i',
            artist: 'Artist',
            year: 2026,
            coverTrackId: '',
            tracks: [track]));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SymfoniumHomePage(
      palette: p,
      client: client,
      config: HomeSectionConfig(
          showHero: false,
          showMixes: false,
          showRecentAlbums: false,
          showLastPlayed: false,
          showRandomArtists: false,
          showRandomAlbums: false,
          showContinuePlaying: false,
          showMostPlayedTracks: false),
      recentAlbums: const [],
      rediscoverAlbums: albums,
      lastPlayedAlbums: const [],
      randomArtists: const [],
      randomAlbums: const [],
      mostPlayedTracks: const [],
      currentTrackId: '',
      playback: const LivePlaybackState(),
      heroTrack: null,
      artistCount: 0,
      albumCount: 10,
      trackCount: 1,
      folderCount: 0,
      onOpenFolders: noop,
      onOpenNowPlaying: noop,
      onResume: noop,
      onAlbumSubset: (_, __) {},
      onArtistSubset: (_, __) {},
      onTrackSubset: (_, __) {},
      onOpenLibrary: noop,
      onOpenAudioSettings: noop,
      onOpenInterfaceSettings: noop,
      onShuffleTracks: noop,
      onShuffleAlbum: noop,
      onYearMix: noop,
      onOpenAllAlbums: noop,
      onOpenAllArtists: noop,
      onOpenAllTracks: noop,
      onOpenAlbum: (_) {},
      onPlayAlbum: (_) {},
      onOpenArtist: (_) {},
      onPlayTrack: (_) {},
    ))));
    await tester.pumpAndSettle();
    AnimatedOpacity arrow(String tooltip) => tester.widget<AnimatedOpacity>(find
        .ancestor(
            of: find.byTooltip(tooltip), matching: find.byType(AnimatedOpacity))
        .first);
    final scrollable = tester.state<ScrollableState>(find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first);
    expect(arrow('向左翻页').opacity, 0);
    expect(arrow('向右翻页').opacity, 1);
    await tester.tap(find.byTooltip('向右翻页'));
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(0));
    expect(arrow('向左翻页').opacity, 1);
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(arrow('向右翻页').opacity, 0);
    scrollable.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(arrow('向左翻页').opacity, 0);
    tester.view.physicalSize = const Size(6000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    expect(arrow('向右翻页').opacity, 0);
  });

  testWidgets('circle cover without explicit size fills its square parent',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: 124,
                height: 124,
                child: CoverImage(
                    client: FakeClient(),
                    trackId: '',
                    circle: true,
                    palette: p)))));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ClipOval)), const Size(124, 124));
    final switcher = find.descendant(
        of: find.byType(CoverImage), matching: find.byType(AnimatedSwitcher));
    expect(tester.getSize(switcher), const Size(124, 124));
    final placeholder = find.descendant(
        of: find.byType(CoverImage), matching: find.byType(Container));
    expect(tester.getSize(placeholder), const Size(124, 124));
  });

  testWidgets('overflow menu sends next operation for the selected track',
      (tester) async {
    final client = FakeClient();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TrackMenuRegion(
                track: track,
                client: client,
                palette: p,
                child: const ListTile(title: Text('Song'))))));
    await tester.tap(find.byTooltip('歌曲菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一首播放'));
    await tester.pumpAndSettle();
    expect(client.commands.last, {
      'command': 'trackAction',
      'operation': 'next',
      'trackIds': ['t1']
    });
  });

  Future<void> trackMenu(WidgetTester tester, FakeClient client) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TrackMenuRegion(
      track: track,
      client: client,
      palette: p,
      child: const ListTile(title: Text('Song')),
    ))));
    await tester.tap(find.byTooltip('歌曲菜单'));
    await tester.pumpAndSettle();
  }

  testWidgets('hover opens track actions in overlay and leaf closes all levels',
      (tester) async {
    final client = FakeClient();
    await trackMenu(tester, client);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('管理歌曲')));
    await tester.pumpAndSettle();
    expect(find.text('标记为已播放'), findsOneWidget);
    expect(find.byType(SimpleDialog), findsNothing);
    expect(
        find.ancestor(of: find.text('标记为已播放'), matching: find.byType(Overlay)),
        findsWidgets);
    await tester.tap(find.text('标记为已播放'));
    await tester.pumpAndSettle();
    expect(client.commands.last, {
      'command': 'trackAction',
      'operation': 'markPlayed',
      'trackIds': ['t1']
    });
    expect(find.text('管理歌曲'), findsNothing);
    expect(find.text('标记为已播放'), findsNothing);
  });

  testWidgets('track submenu supports tap, direct rating and existing playlist',
      (tester) async {
    final client = FakeClient();
    await trackMenu(tester, client);
    await tester.tap(find.text('更改用户评分'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 星'));
    await tester.pumpAndSettle();
    expect(client.commands.last['operation'], 'rating');
    expect(client.commands.last['value'], 4);
    await tester.tap(find.byTooltip('歌曲菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入歌单'));
    await tester.pumpAndSettle();
    expect(find.text('新建歌单...'), findsOneWidget);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(client.commands.last, {
      'command': 'albumPlaylist',
      'name': 'Favorites',
      'trackIds': ['t1']
    });
    expect(find.byType(CelesteDialog), findsNothing);
    expect(find.text('加入歌单'), findsNothing);
  });

  testWidgets('Escape and outside click dismiss every track menu level',
      (tester) async {
    await trackMenu(tester, FakeClient());
    await tester.tap(find.text('查看与查找'));
    await tester.pumpAndSettle();
    expect(find.text('收在哪些歌单'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('查看与查找'), findsNothing);
    expect(find.text('收在哪些歌单'), findsNothing);
    await tester.tap(find.byTooltip('歌曲菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看与查找'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1190, 990));
    await tester.pumpAndSettle();
    expect(find.text('收在哪些歌单'), findsNothing);
    expect(find.text('查看与查找'), findsNothing);
  });

  testWidgets('delete leaf retains confirmation before recycling',
      (tester) async {
    final client = FakeClient();
    await trackMenu(tester, client);
    await tester.tap(find.text('管理歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除文件（移入回收站）'));
    await tester.pumpAndSettle();
    expect(find.byType(CelesteDialog), findsOneWidget);
    expect(find.text('管理歌曲'), findsNothing);
    expect(client.commands.where((c) => c['operation'] == 'recycle'), isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(client.commands.where((c) => c['operation'] == 'recycle'), isEmpty);
  });

  testWidgets('album playlist, rating, copy and management are cascading',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = FakeClient();
    final album = AlbumGroup(
        name: 'Album',
        artist: 'Artist',
        year: 2026,
        coverTrackId: track.id,
        tracks: [track]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showAlbumContextMenu(context,
                        position: const Offset(20, 20),
                        album: album,
                        client: client,
                        palette: p,
                        onPlay: (_) {}),
                    child: const Text('open'))))));
    for (final pair in [
      ['整张加入歌单', 'Favorites'],
      ['更改用户评分', '5 星'],
      ['复制专辑信息', '复制完整曲目清单'],
      ['更多操作', '隐藏专辑'],
    ]) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(pair[0]));
      await tester.pumpAndSettle();
      expect(find.text(pair[1]), findsOneWidget);
      expect(find.byType(SimpleDialog), findsNothing);
      if (pair[0] == '整张加入歌单' || pair[0] == '更改用户评分') {
        await tester.tap(find.text(pair[1]));
        await tester.pumpAndSettle();
        expect(client.commands.last[pair[0] == '更改用户评分' ? 'value' : 'name'],
            pair[0] == '更改用户评分' ? 5 : 'Favorites');
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      expect(find.text(pair[0]), findsNothing);
    }
  });

  Future<void> genericMenu(
      WidgetTester tester, List<ContextMenuEntry<String>> items,
      {Offset position = const Offset(20, 20),
      ValueChanged<String?>? onSelected}) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      final result = await showCascadingContextMenu<String>(
                          context,
                          position: position,
                          palette: p,
                          items: items);
                      onSelected?.call(result);
                    },
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'diagonal crossing keeps child open and cancels pending close on entry',
      (tester) async {
    await genericMenu(tester, const [
      ContextMenuSubmenu(
          label: 'parent',
          items: [ContextMenuAction(label: 'leaf', value: 'leaf')]),
      ContextMenuAction(label: 'other', value: 'other'),
    ]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('parent')));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.text('other')));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('leaf'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('leaf')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('leaf'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('other')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('leaf'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('leaf'), findsNothing);
    // Dispose with a close timer pending.
    await mouse.moveTo(tester.getCenter(find.text('parent')));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.text('other')));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('submenus flip left and clamp to the viewport', (tester) async {
    await genericMenu(
        tester,
        [
          ContextMenuSubmenu(label: 'parent', items: [
            for (var i = 0; i < 8; i++)
              ContextMenuAction(label: 'leaf $i', value: '$i'),
          ]),
        ],
        position: const Offset(790, 590));
    final parent = tester.getRect(find.text('parent'));
    await tester.tap(find.text('parent'));
    await tester.pumpAndSettle();
    final child = tester.getRect(find.text('leaf 0'));
    expect(child.left, lessThan(parent.left));
    expect(child.top, greaterThanOrEqualTo(8));
    expect(tester.getRect(find.text('leaf 7')).bottom, lessThanOrEqualTo(592));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('async child returns the selected value and closes the cascade',
      (tester) async {
    final completer = Completer<List<ContextMenuEntry<String>>>();
    String? selected;
    await genericMenu(
        tester,
        [
          ContextMenuSubmenu(label: 'async', loadItems: () => completer.future),
        ],
        onSelected: (value) => selected = value);
    await tester.tap(find.text('async'));
    await tester.pump();
    completer
        .complete(const [ContextMenuAction(label: 'loaded', value: 'result')]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('loaded'));
    await tester.pumpAndSettle();
    expect(selected, 'result');
    expect(find.text('async'), findsNothing);
    expect(find.text('loaded'), findsNothing);
  });

  testWidgets('async children ignore completion after menu disposal',
      (tester) async {
    final completer = Completer<List<ContextMenuEntry<String>>>();
    await genericMenu(tester, [
      ContextMenuSubmenu(label: 'async', loadItems: () => completer.future)
    ]);
    await tester.tap(find.text('async'));
    await tester.pump();
    expect(find.text('正在加载...'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    completer.complete(const [ContextMenuAction(label: 'late', value: 'late')]);
    await tester.pumpAndSettle();
    expect(find.text('late'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('session hiding, undo and mix exclusions share track identity', () {
    final state = TrackViewState.instance;
    state.hide(track);
    expect(state.canMix(track), false);
    state.restore(track);
    expect(state.canMix(track), true);
    state.toggleMix(track);
    expect(state.canMix(track), false);
    state.toggleMix(track);
    state.toggleMix(track, block: true);
    expect(state.canMix(track), false);
  });
}
