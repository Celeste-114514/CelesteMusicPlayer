import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/fluid_eq_workbench.dart';
import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/artwork_generator.dart';
import 'package:celeste_ui/widgets/celeste_seek_bar.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fluideq_studio_test.dart' show FakeStudio;

class _StubClient extends CelestePipeClient {
  @override
  Future<String?> resolveCoverPath(String trackId, {int size = 240}) async =>
      null;
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
          [Map<String, dynamic>? extra]) async =>
      {'ok': true, 'data': <String, dynamic>{}};
}

void main() {
  const p = SymfoniumPalette.dark;
  Future<void> sized(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets('EQ 精调四组选项自动换行、零裁切，耳机校正可恢复默认，UI 无 FluidEQ', (t) async {
    await sized(t, const Size(2400, 960));
    final client = FakeStudio();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: FluidEqWorkbench(client, SymfoniumPalette.light, null, false))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));

    final details = find.byKey(const ValueKey('details'));
    expect(details, findsOneWidget);
    expect(
        find.descendant(of: details, matching: find.byType(Wrap)),
        findsWidgets);
    for (final label in [
      '普通',
      '录音室 ×0.5',
      '强力 ×2',
      '恒定',
      '比例',
      '非对称',
      '最小相位',
      '线性相位',
      '极致 Matched',
      '经典'
    ]) {
      expect(find.text(label), findsOneWidget, reason: '缺少选项 $label');
      expect(
          t.getRect(find.text(label)).right <= t.getRect(details).right,
          isTrue,
          reason: '$label 被裁切');
    }
    expect(t.takeException(), isNull);

    await t.tap(find.text('耳机校正与卷积'));
    await t.pump(const Duration(milliseconds: 150));
    expect(find.byTooltip('清除耳机校正曲线并恢复平坦默认'), findsOneWidget);
    await t.tap(find.text('恢复默认'));
    await t.pump(const Duration(milliseconds: 150));
    expect(find.text('已恢复默认（未使用耳机校正曲线）'), findsOneWidget);
    expect(
        client.calls.any((c) =>
            c['command'] == 'fluidEq' && c['operation'] == 'reset'),
        isTrue);

    await t.tap(find.text('方案与链路'));
    await t.pump(const Duration(milliseconds: 150));
    expect(find.textContaining('参数均衡器'), findsOneWidget);
    expect(find.textContaining('FluidEQ'), findsNothing);
    expect(find.textContaining('ECHO'), findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('艺术家头像默认圆形 ClipOval', (t) async {
    await sized(t, const Size(1200, 1100));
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
    final c = _StubClient();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ArtistsGridPage(
                palette: p,
                client: c,
                artists: [artist],
                onBack: () {},
                onOpenArtist: (_) {},
                onPlayTracks: (_) {}))));
    await t.pumpAndSettle();
    expect(
        t.widget<ProfileArtwork>(find.byType(ProfileArtwork)).circle, isTrue);
    expect(find.byType(ClipOval), findsOneWidget);

    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ArtistDetailPage(
                palette: p,
                client: c,
                artist: artist,
                currentTrackId: '',
                onBack: () {},
                onOpenAlbum: (_) {},
                onPlayTrack: (_) {},
                onPlayTracks: (_) {}))));
    await t.pumpAndSettle();
    expect(
        t.widget<ProfileArtwork>(find.byType(ProfileArtwork)).circle, isTrue);
    expect(find.byType(ClipOval), findsWidgets);
  });

  testWidgets('三种底栏布局切换与进度条拖拽解耦', (t) async {
    await sized(t, const Size(1600, 900));
    final c = _StubClient();
    final seeks = <double>[];
    final orders = <String>[];
    const pb = LivePlaybackState(
        isPlaying: true,
        title: '歌曲',
        artist: '艺术家',
        trackId: 't1',
        positionSeconds: 30,
        durationSeconds: 180,
        volume: 80);
    Widget bar(String layout) => MaterialApp(
        home: Scaffold(
            body: Align(
                alignment: Alignment.bottomCenter,
                child: SymfoniumFloatingBar(
                  layout: layout,
                  palette: p,
                  client: c,
                  playback: pb,
                  dynamicBarFill: null,
                  dynamicBarAccent: null,
                  onTogglePlay: () {},
                  onPrevious: () {},
                  onNext: () {},
                  onToggleFavorite: () {},
                  onOpenQueue: () {},
                  onOpenNowPlaying: () {},
                  onSeekSeconds: seeks.add,
                  onVolumeChanged: (_) {},
                  onCycleOrder: orders.add,
                  onOpenDsp: () {},
                ))));

    await t.pumpWidget(bar('pcStandard'));
    await t.pumpAndSettle();
    for (final tooltip in ['随机播放', '列表循环', '音效处理', '播放队列', '静音', '歌词 / 沉浸播放页']) {
      expect(find.byTooltip(tooltip), findsOneWidget, reason: '缺少 $tooltip');
    }
    expect(find.byType(CelesteSeekBar), findsOneWidget);
    expect(find.text('00:30'), findsOneWidget);
    expect(find.text('03:00'), findsOneWidget);
    await t.tap(find.byTooltip('随机播放'));
    expect(orders, ['Shuffle']);
    final drag = await t
        .startGesture(t.getCenter(find.byType(CelesteSeekBar)));
    await drag.moveBy(const Offset(150, 0));
    await t.pump();
    await drag.up();
    await t.pumpAndSettle();
    expect(seeks, isNotEmpty);
    expect(seeks.last, greaterThan(30));
    expect(seeks.last, lessThanOrEqualTo(180));
    expect(t.takeException(), isNull);

    await t.pumpWidget(bar('topProgress'));
    await t.pumpAndSettle();
    expect(find.byType(CelesteSeekBar), findsOneWidget);
    expect(find.byTooltip('随机播放'), findsNothing);
    expect(find.textContaining('00:30 / 03:00'), findsOneWidget);
    final topBar = t.getRect(find.byType(CelesteSeekBar));
    expect(topBar.width, greaterThan(1500));
    seeks.clear();
    final topDrag = await t
        .startGesture(t.getCenter(find.byType(CelesteSeekBar)));
    await topDrag.moveBy(const Offset(-200, 0));
    await t.pump();
    await topDrag.up();
    await t.pumpAndSettle();
    expect(seeks, isNotEmpty);
    expect(t.takeException(), isNull);

    await t.pumpWidget(bar('symfoniumCompact'));
    await t.pumpAndSettle();
    expect(find.byType(CelesteSeekBar), findsNothing);
    expect(find.byTooltip('播放队列'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('miniBarLayout 持久化、导入导出与校验', () {
    expect(UiProfile().miniBarLayout, 'pcStandard');
    final profile = UiProfile.fromJson({'miniBarLayout': 'topProgress'});
    expect(profile.miniBarLayout, 'topProgress');
    expect(profile.toJson()['miniBarLayout'], 'topProgress');
    expect(
        UiProfile.fromJson(profile.toJson()).miniBarLayout, 'topProgress');
    expect(
        () => UiProfile.fromJson({'miniBarLayout': 'bogus'}),
        throwsFormatException);
    expect(
        UiProfile().copyWith({'miniBarLayout': 'symfoniumCompact'})
            .miniBarLayout,
        'symfoniumCompact');
  });

  testWidgets('自定义中心提供底栏布局三选一', (t) async {
    Finder optionTile(String label) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == label);
    await sized(t, const Size(1400, 1000));
    final controller = UiProfileController();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: InterfaceCustomizerPage(
                embedded: true, controller: controller))));
    await t.pumpAndSettle();
    await t.tap(find.text('底栏与播放页'));
    await t.pumpAndSettle();
    expect(find.text('底栏布局模式'), findsOneWidget);
    await t.tap(find.text('底栏布局模式'));
    await t.pumpAndSettle();
    for (final label in ['PC 标准三段式', '顶部通栏进度条', 'Symfonium 极简胶囊']) {
      expect(optionTile(label), findsOneWidget);
    }
    await t.tap(optionTile('顶部通栏进度条'));
    await t.pumpAndSettle();
    expect(controller.profile.miniBarLayout, 'topProgress');
    await t.tap(find.text('底栏布局模式'));
    await t.pumpAndSettle();
    await t.tap(optionTile('Symfonium 极简胶囊'));
    await t.pumpAndSettle();
    expect(controller.profile.miniBarLayout, 'symfoniumCompact');
  });
}
