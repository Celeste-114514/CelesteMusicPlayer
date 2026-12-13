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

class FakeClient extends CelestePipeClient {
  final commands = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    commands.add({'command': command, ...?extra});
    return {
      'ok': true,
      'data': {'favorite': false, 'lyricState': 'none'}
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
