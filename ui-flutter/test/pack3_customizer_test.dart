import 'dart:io';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/pages/home_page.dart';
import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/pages/settings_subpages.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/artwork_generator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'pack2_settings_artists_test.dart' show Pack2Client;

void main() {
  late Directory temp;
  late UiProfileController controller;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('celeste-pack3-');
    controller = UiProfileController(file: File('${temp.path}/profile.json'));
  });
  tearDown(() async {
    controller.dispose();
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });
  test('all preferences and image overrides survive disk and JSON round trips',
      () async {
    controller.patch({
      'navItems': ['settings', 'albums', 'home'],
      'navOnRight': true,
      'libraryColumns': 6,
      'surfaceMaterial': 'liquidGlass',
      'generatedArtStyle': 'vinylFan',
      'motionSpeed': 1.5
    });
    controller.setArtwork('artist:Example', {
      'source': 'file',
      'location': 'C:/art.png',
      'zoom': 1.5,
      'x': 0.2,
      'y': -0.3
    });
    await controller.flush();
    final loaded = UiProfileController(file: controller.file);
    await loaded.load();
    expect(loaded.profile.toJson(), controller.profile.toJson());
    expect(UiProfile.decode(loaded.profile.encode()).toJson(),
        loaded.profile.toJson());
    loaded.setArtwork('artist:Example', null);
    await loaded.flush();
    expect(loaded.profile.artworkOverrides, isEmpty);
    loaded.dispose();
  });
  test(
      'presets, AMOLED, seed, variants, contrast and cover seed produce palettes',
      () {
    for (final profile in UiProfile.presets.values) {
      controller.update(profile);
      expect(UiProfile.decode(profile.encode()).themeMode, profile.themeMode);
    }
    expect(
        SymfoniumPalette.fromProfile(
                UiProfile.presets['纯黑 AMOLED']!, Brightness.light)
            .bg,
        Colors.black);
    final a = UiProfile()
        .copyWith({'colorSource': 'customSeed', 'seedColorValue': 0xffcc3333});
    final b = a.copyWith({'seedColorValue': 0xff22aa66});
    expect(SymfoniumPalette.fromProfile(a, Brightness.dark).accent,
        isNot(SymfoniumPalette.fromProfile(b, Brightness.dark).accent));
    for (final variant in [
      'tonalSpot',
      'neutral',
      'vibrant',
      'expressive',
      'monochrome'
    ]) {
      expect(
          SymfoniumPalette.fromProfile(
                  a.copyWith({'paletteStyle': variant}), Brightness.light)
              .bg
              .a,
          1);
    }
    final d = a.copyWith({'colorSource': 'dynamicCover'});
    expect(
        SymfoniumPalette.fromProfile(d, Brightness.dark,
                dynamicCoverSeed: Colors.red)
            .accent,
        isNot(SymfoniumPalette.fromProfile(d, Brightness.dark,
                dynamicCoverSeed: Colors.green)
            .accent));
    controller.reset();
    expect(controller.profile.toJson(), UiProfile().toJson());
    expect(() => controller.importJson('{"themeMode":"invalid"}'),
        throwsFormatException);
    expect(controller.profile.themeMode, 'dark');
  });
  test(
      'navigation protects home/settings, removes duplicates, permits pinning and removal',
      () {
    controller.patch({
      'navItems': ['albums', 'albums', 'search']
    });
    expect(
        controller.profile.navItems, ['home', 'albums', 'search', 'settings']);
    controller.patch({
      'navItems': ['settings', 'home', 'folders']
    });
    expect(controller.profile.navItems, ['settings', 'home', 'folders']);
  });
  Future<void> mount(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'seven root settings entries and cache/system pages stay separate',
      (tester) async {
    final client = Pack2Client();
    await mount(
        tester,
        SymfoniumSettingsPage(
            palette: SymfoniumPalette.dark,
            isDark: true,
            onToggleTheme: () {},
            homeConfig: HomeSectionConfig(),
            onHomeConfigChanged: () {},
            audioReadout: null,
            onRefreshAudioReadout: () {},
            trackCount: 0,
            albumCount: 0,
            client: client));
    for (final label in [
      '自定义与外观',
      '播放与音频输出',
      '歌词与封面',
      '媒体源与曲库',
      '缓存与在线服务',
      '常规、快捷键与系统',
      '备份、诊断与关于'
    ]) {
      expect(
          find.descendant(
              of: find.byType(ListTile), matching: find.text(label)),
          findsWidgets);
    }
    await mount(
        tester,
        CacheOnlineSettingsPage(
            client: client, palette: SymfoniumPalette.dark, onBack: () {}));
    expect(find.text('全局热键'), findsNothing);
    expect(find.text('接入系统媒体控制'), findsNothing);
    expect(find.text('清理封面缓存'), findsOneWidget);
    await mount(
        tester,
        GeneralSystemSettingsPage(
            client: client, palette: SymfoniumPalette.dark, onBack: () {}));
    expect(find.text('全局热键'), findsOneWidget);
    expect(find.text('接入系统媒体控制'), findsOneWidget);
    expect(find.text('清理封面缓存'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'console reorder callback and visibility controls persist configuration',
      (tester) async {
    await mount(
        tester, InterfaceCustomizerPage(controller: controller, onBack: () {}));
    final nav = tester
        .widgetList<ReorderableListView>(find.byType(ReorderableListView))
        .first;
    nav.onReorder!(1, 3);
    await tester.pump();
    expect(
        controller.profile.navItems, ['home', 'search', 'library', 'settings']);
    await tester.scrollUntilVisible(find.byTooltip('显隐 最近添加的专辑'), 300,
        scrollable: find.byType(Scrollable).first);
    final home = tester
        .widgetList<ReorderableListView>(find.byType(ReorderableListView))
        .last;
    home.onReorder!(0, 3);
    await tester.pump();
    expect(controller.profile.homeSections[2].id, 'recent');
    final eye = find.byTooltip('显隐 最近添加的专辑');
    await tester.ensureVisible(eye);
    await tester.tap(eye);
    await tester.pump();
    expect(
        controller.profile.homeSections
            .firstWhere((s) => s.id == 'recent')
            .visible,
        isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('home consumes ordered visible sections and per-section styles',
      (tester) async {
    final profile = UiProfile().copyWith({
      'showHero': false,
      'showStats': false,
      'homeSections': [
        ...defaultHomeSections.reversed.map((s) =>
            s.copyWith(visible: s.id != 'recent', style: 'list').toJson())
      ]
    });
    await mount(
        tester,
        SymfoniumHomePage(
            profile: profile,
            palette: SymfoniumPalette.dark,
            client: Pack2Client(),
            config: HomeSectionConfig(),
            recentAlbums: const [],
            rediscoverAlbums: const [],
            lastPlayedAlbums: const [],
            randomArtists: const [],
            randomAlbums: const [],
            mostPlayedTracks: const [],
            currentTrackId: '',
            playback: const LivePlaybackState(),
            heroTrack: null,
            artistCount: 0,
            albumCount: 0,
            trackCount: 0,
            folderCount: 0,
            onOpenFolders: () {},
            onOpenNowPlaying: () {},
            onResume: () {},
            onAlbumSubset: (_, __) {},
            onArtistSubset: (_, __) {},
            onTrackSubset: (_, __) {},
            onOpenLibrary: () {},
            onOpenAudioSettings: () {},
            onOpenInterfaceSettings: () {},
            onShuffleTracks: () {},
            onShuffleAlbum: () {},
            onYearMix: () {},
            onOpenAllAlbums: () {},
            onOpenAllArtists: () {},
            onOpenAllTracks: () {},
            onOpenAlbum: (_) {},
            onPlayAlbum: (_) {},
            onOpenArtist: (_) {},
            onPlayTrack: (_) {}));
    expect(
        find.byKey(const ValueKey('home-section-recent-list')), findsNothing);
    expect(tester.getTopLeft(find.text('最常播放曲目')).dy,
        lessThan(tester.getTopLeft(find.text('继续播放专辑')).dy));
    expect(tester.takeException(), isNull);
  });
  testWidgets('all four generated artwork styles render with 0/1/4 covers',
      (tester) async {
    for (final style in generatedArtStyles) {
      for (final count in [0, 1, 4]) {
        await mount(
            tester,
            Center(
                child: SizedBox(
                    width: 240,
                    height: 240,
                    child: GeneratedArtwork(
                        style: style,
                        images: List.generate(count,
                            (i) => ColoredBox(color: Colors.primaries[i])),
                        title: 'Example'))));
        expect(tester.takeException(), isNull);
      }
    }
  });
  testWidgets(
      'artwork editor switches all four sources and applies/removes local preference',
      (tester) async {
    await mount(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () => showArtworkEditorDialog(context,
                    artworkId: 'artist:Test',
                    title: 'Test',
                    controller: controller),
                child: const Text('编辑'))));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    for (final label in ['本地图片', '图片 URL', '在线搜索', '从歌曲生成']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('唱片叠层'));
    await tester.pumpAndSettle();
    expect(controller.profile.artworkOverrides['artist:Test']['style'],
        'vinylFan');
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除自定义图像'));
    await tester.pumpAndSettle();
    expect(controller.profile.artworkOverrides, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
