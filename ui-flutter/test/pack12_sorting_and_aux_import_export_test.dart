import 'dart:convert';
import 'dart:io';

import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

TrackItem _makeTrack({
  required String id,
  required String title,
  required String artist,
  required String album,
  required double duration,
  required int trackNumber,
  required int year,
  String codec = '',
  int bits = 0,
  int sampleRate = 0,
  int bitrate = 0,
  bool favorite = false,
}) =>
    TrackItem(
      id: id,
      title: title,
      artist: artist,
      album: album,
      albumArtist: '',
      duration: duration,
      trackNumber: trackNumber,
      year: year,
      genre: '',
      filePath: 'C:/Pack12/$id.flac',
      codec: codec,
      bits: bits,
      sampleRate: sampleRate,
      bitrate: bitrate,
      isFavorite: favorite,
    );

final TrackItem trackAlpha = _makeTrack(
  id: 'p12-t1',
  title: 'P12 Alpha Song',
  artist: 'P12 Yuki',
  album: 'P12 Zoo',
  duration: 300.0,
  trackNumber: 3,
  year: 2021,
  codec: 'DSD',
  bits: 1,
  sampleRate: 2822400,
  bitrate: 5644,
);

final TrackItem trackBeta = _makeTrack(
  id: 'p12-t2',
  title: 'P12 beta Song',
  artist: 'P12 Alpha',
  album: 'P12 Apex',
  duration: 120.0,
  trackNumber: 1,
  year: 2019,
  codec: 'FLAC',
  bits: 24,
  sampleRate: 96000,
  bitrate: 2304,
);

final TrackItem trackGamma = _makeTrack(
  id: 'p12-t3',
  title: 'P12 Gamma Song',
  artist: 'P12 Mio',
  album: 'P12 Middle',
  duration: 240.0,
  trackNumber: 2,
  year: 2022,
  codec: 'ALAC',
  bits: 16,
  sampleRate: 44100,
  bitrate: 1411,
  favorite: true,
);

final TrackItem trackDelta = _makeTrack(
  id: 'p12-t4',
  title: 'P12 Delta Song',
  artist: 'P12 Zed',
  album: 'P12 Beta',
  duration: 180.0,
  trackNumber: 4,
  year: 0,
  codec: 'MP3',
);

final List<TrackItem> trackFixture = [
  trackGamma,
  trackAlpha,
  trackDelta,
  trackBeta,
];

final TrackItem albumTrackAlpha = _makeTrack(
  id: 'p12-a1',
  title: 'P12 Album Alpha Track',
  artist: 'P12 Zeta',
  album: 'P12 Alpha',
  duration: 100.0,
  trackNumber: 1,
  year: 2020,
  codec: 'FLAC',
  bits: 16,
  sampleRate: 44100,
  bitrate: 768,
);

final TrackItem albumTrackBetaOne = _makeTrack(
  id: 'p12-b1',
  title: 'P12 Album Beta Track 1',
  artist: 'P12 Alpha',
  album: 'P12 Beta',
  duration: 140.0,
  trackNumber: 1,
  year: 2022,
  codec: 'FLAC',
  bits: 24,
  sampleRate: 96000,
  bitrate: 2304,
);

final TrackItem albumTrackBetaTwo = _makeTrack(
  id: 'p12-b2',
  title: 'P12 Album Beta Track 2',
  artist: 'P12 Alpha',
  album: 'P12 Beta',
  duration: 100.0,
  trackNumber: 2,
  year: 2022,
  codec: 'FLAC',
  bits: 24,
  sampleRate: 96000,
  bitrate: 2304,
);

final TrackItem albumTrackGammaOne = _makeTrack(
  id: 'p12-c1',
  title: 'P12 Album Gamma Track 1',
  artist: 'P12 Middle',
  album: 'P12 Gamma',
  duration: 60.0,
  trackNumber: 1,
  year: 2018,
  codec: 'FLAC',
  bits: 16,
  sampleRate: 48000,
  bitrate: 768,
);

final TrackItem albumTrackGammaTwo = _makeTrack(
  id: 'p12-c2',
  title: 'P12 Album Gamma Track 2',
  artist: 'P12 Middle',
  album: 'P12 Gamma',
  duration: 60.0,
  trackNumber: 2,
  year: 2018,
  codec: 'FLAC',
  bits: 16,
  sampleRate: 48000,
  bitrate: 768,
);

final TrackItem albumTrackGammaThree = _makeTrack(
  id: 'p12-c3',
  title: 'P12 Album Gamma Track 3',
  artist: 'P12 Middle',
  album: 'P12 Gamma',
  duration: 60.0,
  trackNumber: 3,
  year: 2018,
  codec: 'FLAC',
  bits: 16,
  sampleRate: 48000,
  bitrate: 768,
);

AlbumGroup _makeAlbum(
  String name,
  String artist,
  int year,
  List<TrackItem> tracks,
) =>
    AlbumGroup(
      name: name,
      artist: artist,
      year: year,
      coverTrackId: tracks.first.id,
      tracks: tracks,
    );

final AlbumGroup albumAlphaFixture = _makeAlbum(
  'P12 Alpha',
  'P12 Zeta',
  2020,
  [albumTrackAlpha],
);

final AlbumGroup albumBetaFixture = _makeAlbum(
  'P12 Beta',
  'P12 Alpha',
  2022,
  [albumTrackBetaOne, albumTrackBetaTwo],
);

final AlbumGroup albumGammaFixture = _makeAlbum(
  'P12 Gamma',
  'P12 Middle',
  2018,
  [albumTrackGammaOne, albumTrackGammaTwo, albumTrackGammaThree],
);

final List<AlbumGroup> albumFixture = [
  albumBetaFixture,
  albumGammaFixture,
  albumAlphaFixture,
];

final ArtistGroup artistZetaFixture = ArtistGroup(
  name: 'P12 Zeta',
  coverTrackId: albumTrackAlpha.id,
  albums: [albumAlphaFixture],
  tracks: [albumTrackAlpha],
);

final ArtistGroup artistAlphaFixture = ArtistGroup(
  name: 'P12 Alpha',
  coverTrackId: albumTrackBetaOne.id,
  albums: [albumAlphaFixture, albumBetaFixture],
  tracks: [albumTrackBetaOne, albumTrackBetaTwo],
);

final ArtistGroup artistMiddleFixture = ArtistGroup(
  name: 'P12 Middle',
  coverTrackId: albumTrackGammaOne.id,
  albums: [albumAlphaFixture, albumBetaFixture, albumGammaFixture],
  tracks: [
    albumTrackGammaOne,
    albumTrackGammaTwo,
    albumTrackGammaThree,
  ],
);

final List<ArtistGroup> artistFixture = [
  artistZetaFixture,
  artistAlphaFixture,
  artistMiddleFixture,
];

final GenreGroup genreAmbientFixture = GenreGroup(
  name: 'Ambient',
  coverTrackIds: [albumTrackAlpha.id],
  albums: [albumAlphaFixture],
  tracks: [albumTrackAlpha],
);

final GenreGroup genreJazzFixture = GenreGroup(
  name: 'Jazz',
  coverTrackIds: [albumTrackBetaOne.id],
  albums: const [],
  tracks: [albumTrackBetaOne, albumTrackBetaTwo, albumTrackGammaOne],
);

final GenreGroup genreRockFixture = GenreGroup(
  name: 'Rock',
  coverTrackIds: [albumTrackGammaTwo.id],
  albums: [albumBetaFixture, albumGammaFixture],
  tracks: [albumTrackGammaTwo, albumTrackGammaThree],
);

final List<GenreGroup> genreFixture = [
  genreRockFixture,
  genreJazzFixture,
  genreAmbientFixture,
];

final AlbumGroup detailAlbumFixture = AlbumGroup(
  name: 'P12 Detail Album',
  artist: 'P12 Zeta',
  year: 2020,
  coverTrackId: trackAlpha.id,
  tracks: [trackAlpha, trackBeta, trackGamma, trackDelta],
);

final ArtistGroup detailArtistFixture = ArtistGroup(
  name: 'P12 Detail Artist',
  coverTrackId: trackAlpha.id,
  albums: [albumAlphaFixture, albumBetaFixture, albumGammaFixture],
  tracks: [trackAlpha, trackBeta, trackGamma, trackDelta],
);

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(1400, 1100),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: child),
  ));
  await tester.pumpAndSettle();
}

void _useFreshProfile() {
  final previous = UiProfileController.instance;
  final temp = Directory.systemTemp.createTempSync('celeste-pack12-page-');
  final controller =
      UiProfileController(file: File('${temp.path}/profile.json'));
  UiProfileController.instance = controller;
  addTearDown(() {
    UiProfileController.instance = previous;
    controller.dispose();
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });
}

List<String> _albumWidgetOrder(WidgetTester tester) => tester
    .widgetList<AlbumCoverTile>(find.byType(AlbumCoverTile))
    .map((tile) => tile.album.name)
    .toList();

List<String> _trackWidgetOrder(WidgetTester tester) =>
    tester.widgetList<ListTile>(find.byType(ListTile)).map((tile) {
      final title = tile.title;
      return title is Text ? title.data ?? '' : '$title';
    }).toList();

Future<void> _selectSort(
  WidgetTester tester,
  Finder popup,
  String optionLabel,
) async {
  await tester.tap(popup);
  await tester.pumpAndSettle();
  await tester.tap(find.text(optionLabel).last);
  await tester.pumpAndSettle();
}

void main() {
  group('Pack 12 模块 A：排序偏好持久化', () {
    test('getSort/setSort、JSON 与磁盘往返无损', () async {
      final temp =
          await Directory.systemTemp.createTemp('celeste-pack12-sort-');
      addTearDown(() async {
        try {
          await temp.delete(recursive: true);
        } catch (_) {}
      });
      final file = File('${temp.path}/profile.json');
      final controller = UiProfileController(file: file);
      addTearDown(controller.dispose);

      final defaultSort = controller.getSort('albums', 'name');
      expect(defaultSort.field, 'name');
      expect(defaultSort.asc, isTrue);
      final descendingDefault =
          controller.getSort('tracks', 'title', defaultAsc: false);
      expect(descendingDefault.field, 'title');
      expect(descendingDefault.asc, isFalse);

      controller.setSort('albums', 'year', false);
      controller.setSort('tracks', 'quality', true);
      final albumsSort = controller.getSort('albums', 'name');
      final tracksSort = controller.getSort('tracks', 'title');
      expect(albumsSort.field, 'year');
      expect(albumsSort.asc, isFalse);
      expect(tracksSort.field, 'quality');
      expect(tracksSort.asc, isTrue);
      expect(controller.profile.sortPreferences['albums'], {
        'field': 'year',
        'asc': false,
      });

      final decoded = UiProfile.decode(controller.profile.encode());
      expect(decoded.sortPreferences, controller.profile.sortPreferences);
      final exported =
          jsonDecode(controller.profile.toExportJson()) as Map<String, dynamic>;
      expect(
        (exported['profile'] as Map)['sortPreferences'],
        controller.profile.sortPreferences,
      );

      await controller.flush();
      final loaded = UiProfileController(file: file);
      addTearDown(loaded.dispose);
      await loaded.load();
      expect(
          loaded.profile.sortPreferences, controller.profile.sortPreferences);
      final loadedAlbums = loaded.getSort('albums', 'name');
      expect(loadedAlbums.field, 'year');
      expect(loadedAlbums.asc, isFalse);
    });

    test('sortPreferences 容错：只保留合法 scope 与 field/asc 项', () {
      final profile = UiProfile.fromJson(<String, dynamic>{
        'themeMode': 'dark',
        'sortPreferences': <String, dynamic>{
          'albums': {'field': 'year', 'asc': false},
          'artists': {'field': 'name'},
          'tracks': {'field': '', 'asc': true},
          'genres': {'field': 'trackCount', 'asc': 'yes'},
          'search': 'quality',
          '': {'field': 'name', 'asc': true},
          'extra': {'field': 'duration', 'asc': true, 'ignored': 123},
        },
      });
      expect(profile.sortPreferences.keys.toSet(), {'albums', 'extra'});
      expect(
          profile.sortPreferences['albums'], {'field': 'year', 'asc': false});
      expect(
        profile.sortPreferences['extra'],
        {'field': 'duration', 'asc': true},
      );
      expect(UiProfile.fromJson({'sortPreferences': 'bad'}).sortPreferences,
          isEmpty);
      expect(
          UiProfile.fromJson({
            'sortPreferences': ['albums']
          }).sortPreferences,
          isEmpty);
      expect(UiProfile.fromJson(const {}).sortPreferences, isEmpty);
    });
  });

  group('Pack 12 模块 B：零散窗口样式字段与导入导出', () {
    test('11 项字段默认值、范围校验、预设及独立/整包导出', () {
      final profile = UiProfile();
      expect(UiProfile.auxWindowKeys, hasLength(11));
      expect(UiProfile.auxWindowKeys.toSet(), hasLength(11));
      expect(profile.auxSurfaceMaterial, 'follow');
      expect(profile.auxOpacity, 94);
      expect(profile.auxFontScale, 100);
      expect(profile.auxAmbientCoverTint, isTrue);
      expect(profile.auxCornerRadius, 14);
      expect(profile.auxSeekBarStyle, 'follow');
      expect(profile.auxCoverRadiusPercent, 14);
      expect(profile.auxGlassHighlight, 75);
      expect(profile.auxAccentFollowCover, isTrue);
      expect(profile.auxTaskbarStyle, 'compact');
      expect(profile.auxTrayShowCover, isTrue);
      expect(UiProfile.auxWindowKeys.toSet(), {
        'auxSurfaceMaterial',
        'auxOpacity',
        'auxFontScale',
        'auxAmbientCoverTint',
        'auxCornerRadius',
        'auxSeekBarStyle',
        'auxCoverRadiusPercent',
        'auxGlassHighlight',
        'auxAccentFollowCover',
        'auxTaskbarStyle',
        'auxTrayShowCover',
      });
      expect(profile.resolvedAuxSeekBarStyle, profile.seekBarStyle);

      final followMain = profile.copyWith({
        'seekBarStyle': 'wave',
        'auxSeekBarStyle': 'follow',
      });
      expect(followMain.resolvedAuxSeekBarStyle, 'wave');
      final ownSeek = profile.copyWith({'auxSeekBarStyle': 'thickCapsule'});
      expect(ownSeek.resolvedAuxSeekBarStyle, 'thickCapsule');

      final clampedLow = UiProfile.fromJson(<String, dynamic>{
        'auxOpacity': 10,
        'auxFontScale': 20,
        'auxCornerRadius': 1,
        'auxCoverRadiusPercent': -5,
        'auxGlassHighlight': -10,
      });
      expect(clampedLow.auxOpacity, 65);
      expect(clampedLow.auxFontScale, 85);
      expect(clampedLow.auxCornerRadius, 4);
      expect(clampedLow.auxCoverRadiusPercent, 0);
      expect(clampedLow.auxGlassHighlight, 0);
      final clampedHigh = UiProfile.fromJson(<String, dynamic>{
        'auxOpacity': 150,
        'auxFontScale': 999,
        'auxCornerRadius': 100,
        'auxCoverRadiusPercent': 99,
        'auxGlassHighlight': 500,
      });
      expect(clampedHigh.auxOpacity, 100);
      expect(clampedHigh.auxFontScale, 125);
      expect(clampedHigh.auxCornerRadius, 24);
      expect(clampedHigh.auxCoverRadiusPercent, 50);
      expect(clampedHigh.auxGlassHighlight, 100);

      for (final bad in <Map<String, dynamic>>[
        {'auxSurfaceMaterial': 'glass'},
        {'auxSeekBarStyle': 'solid'},
        {'auxTaskbarStyle': 'rounded'},
        {'auxAmbientCoverTint': 'true'},
        {'auxAccentFollowCover': 1},
        {'auxTrayShowCover': 'false'},
        {'auxCornerRadius': '14'},
      ]) {
        expect(
          () => UiProfile.fromJson(bad),
          throwsA(isA<FormatException>()),
          reason: '非法零散窗口字段应被拒绝：$bad',
        );
      }

      expect(UiProfile.auxWindowPresets.keys.toSet(), {
        'liquidGlass',
        'frostedStudio',
        'pureSolid',
      });
      const expectedPresets = <String, Map<String, dynamic>>{
        'liquidGlass': {
          'auxSurfaceMaterial': 'liquidGlass',
          'auxOpacity': 90,
          'auxCornerRadius': 16,
          'auxGlassHighlight': 85,
          'auxAmbientCoverTint': true,
          'auxTaskbarStyle': 'capsule',
        },
        'frostedStudio': {
          'auxSurfaceMaterial': 'frosted',
          'auxOpacity': 94,
          'auxCornerRadius': 12,
          'auxGlassHighlight': 55,
          'auxAmbientCoverTint': true,
          'auxTaskbarStyle': 'compact',
        },
        'pureSolid': {
          'auxSurfaceMaterial': 'solid',
          'auxOpacity': 100,
          'auxCornerRadius': 10,
          'auxGlassHighlight': 25,
          'auxAmbientCoverTint': false,
          'auxTaskbarStyle': 'minimal',
        },
      };
      for (final entry in expectedPresets.entries) {
        final preset = UiProfile.auxWindowPresets[entry.key]!;
        expect(preset, entry.value);
        final applied = UiProfile().copyWith(preset);
        for (final field in entry.value.entries) {
          expect(applied.toAuxJson()[field.key], field.value);
        }
        expect(applied.themeMode, profile.themeMode);
        expect(applied.surfaceMaterial, profile.surfaceMaterial);
        expect(applied.cornerRadius, profile.cornerRadius);
      }

      final auxExport =
          jsonDecode(profile.toAuxExportJson()) as Map<String, dynamic>;
      expect(auxExport['format'], 'celeste-aux-style');
      expect(auxExport['version'], 1);
      expect(auxExport['name'], 'Celeste 零散窗口样式');
      expect(
        (auxExport['auxStyle'] as Map).keys.toSet(),
        UiProfile.auxWindowKeys.toSet(),
      );
      expect(profile.toAuxJson().keys.toSet(), UiProfile.auxWindowKeys.toSet());

      final full = jsonDecode(ownSeek.toExportJson(name: 'Pack12'))
          as Map<String, dynamic>;
      expect(full['format'], 'celeste-ui-profile');
      expect(full['name'], 'Pack12');
      expect(full['auxStyle'], ownSeek.toAuxJson());
      final fullProfile = full['profile'] as Map;
      for (final key in UiProfile.auxWindowKeys) {
        expect(fullProfile[key], ownSeek.toAuxJson()[key]);
      }
    });

    test('独立导入只更新零散字段并保留主界面、主题、布局与排序偏好', () async {
      final temp = await Directory.systemTemp.createTemp('celeste-pack12-aux-');
      addTearDown(() async {
        try {
          await temp.delete(recursive: true);
        } catch (_) {}
      });
      final file = File('${temp.path}/profile.json');
      final controller = UiProfileController(file: file);
      addTearDown(controller.dispose);

      final baseline = UiProfile().copyWith(<String, dynamic>{
        'themeMode': 'amoled',
        'colorSource': 'customSeed',
        'seedColorValue': 0xff123456,
        'cornerRadius': 18.0,
        'surfaceMaterial': 'liquidGlass',
        'nowPlayingStyle': 'qobuz',
        'libraryColumns': 6,
        'libraryCardDensity': 'comfortable',
        'miniBarLayout': 'topProgress',
        'sortPreferences': {
          'albums': {'field': 'year', 'asc': false},
          'tracks': {'field': 'quality', 'asc': true},
        },
      });
      controller.update(baseline);

      final auxSource = UiProfile().copyWith(<String, dynamic>{
        'auxSurfaceMaterial': 'frosted',
        'auxOpacity': 88,
        'auxFontScale': 112,
        'auxAmbientCoverTint': false,
        'auxCornerRadius': 20,
        'auxSeekBarStyle': 'wave',
        'auxCoverRadiusPercent': 35,
        'auxGlassHighlight': 60,
        'auxAccentFollowCover': false,
        'auxTaskbarStyle': 'capsule',
        'auxTrayShowCover': false,
      });
      final summary = controller.importFromJson(auxSource.toAuxExportJson());
      expect(
        summary,
        '已导入零散窗口样式（更新了 11 项设置，主界面外观保持不变）',
      );
      final imported = controller.profile;
      expect(imported.toAuxJson(), auxSource.toAuxJson());
      expect(imported.themeMode, 'amoled');
      expect(imported.colorSource, 'customSeed');
      expect(imported.seedColorValue, 0xff123456);
      expect(imported.cornerRadius, 18);
      expect(imported.surfaceMaterial, 'liquidGlass');
      expect(imported.nowPlayingStyle, 'qobuz');
      expect(imported.libraryColumns, 6);
      expect(imported.libraryCardDensity, 'comfortable');
      expect(imported.miniBarLayout, 'topProgress');
      expect(imported.sortPreferences, baseline.sortPreferences);

      await controller.flush();
      final reloaded = UiProfileController(file: file);
      await reloaded.load();
      expect(reloaded.profile.toAuxJson(), auxSource.toAuxJson());
      expect(reloaded.profile.themeMode, 'amoled');
      expect(reloaded.profile.cornerRadius, 18);
      expect(reloaded.profile.sortPreferences, baseline.sortPreferences);
      reloaded.dispose();

      final beforePartial = controller.profile;
      final partialSummary =
          controller.importFromJson(jsonEncode(<String, dynamic>{
        'format': 'celeste-aux-style',
        'version': 1,
        'auxStyle': {
          'auxCornerRadius': 22,
          'auxTrayShowCover': true,
        },
      }));
      expect(partialSummary, contains('更新了 2 项设置'));
      expect(controller.profile.auxCornerRadius, 22);
      expect(controller.profile.auxTrayShowCover, isTrue);
      expect(
        controller.profile.auxGlassHighlight,
        beforePartial.auxGlassHighlight,
      );

      final snapshot = controller.profile.toJson();
      for (final raw in [
        jsonEncode({
          'format': 'celeste-aux-style',
          'version': 2,
          'auxStyle': {'auxOpacity': 80},
        }),
        jsonEncode({
          'format': 'celeste-aux-style',
          'version': 1,
          'auxStyle': <dynamic>[],
        }),
      ]) {
        expect(() => controller.importFromJson(raw), throwsFormatException);
        expect(controller.profile.toJson(), snapshot);
      }
      expect(
        controller.importFromJson(jsonEncode({
          'format': 'celeste-aux-style',
          'version': 1,
          'auxStyle': {'themeMode': 'light'},
        })),
        '已导入零散窗口样式（更新了 0 项设置，主界面外观保持不变）',
      );
      expect(controller.profile.toJson(), snapshot);
    });
  });

  group('Pack 12 模块 A：排序纯函数', () {
    List<String> trackIds(List<TrackItem> items) =>
        items.map((item) => item.id).toList();
    List<String> albumNames(List<AlbumGroup> items) =>
        items.map((item) => item.name).toList();
    List<String> artistNames(List<ArtistGroup> items) =>
        items.map((item) => item.name).toList();
    List<String> genreNames(List<GenreGroup> items) =>
        items.map((item) => item.name).toList();

    test('自然比较大小写无关、数字按数值排序', () {
      expect(naturalCompare('P12 track 001', 'P12 TRACK 1'), 0);
      expect(naturalCompare('Track 2', 'Track 10'), lessThan(0));
      expect(naturalCompare('P12 beta', 'P12 Gamma'), lessThan(0));
      expect(naturalCompare('  Alpha  ', 'alpha'), 0);
    });

    test('曲目 9 种排序维度结果稳定且不修改源列表', () {
      final before = trackIds(trackFixture);
      List<String> sorted(String field, bool asc) =>
          trackIds(sortTracksByField(trackFixture, field, asc));

      expect(sorted('title', true), ['p12-t1', 'p12-t2', 'p12-t4', 'p12-t3']);
      expect(sorted('artist', true), ['p12-t2', 'p12-t3', 'p12-t1', 'p12-t4']);
      expect(sorted('album', true), ['p12-t2', 'p12-t4', 'p12-t3', 'p12-t1']);
      expect(sorted('trackNumber', true),
          ['p12-t2', 'p12-t3', 'p12-t1', 'p12-t4']);
      expect(sorted('year', true), ['p12-t2', 'p12-t1', 'p12-t3', 'p12-t4']);
      expect(sorted('year', false), ['p12-t3', 'p12-t1', 'p12-t2', 'p12-t4']);
      expect(
          sorted('duration', true), ['p12-t2', 'p12-t4', 'p12-t3', 'p12-t1']);
      expect(sorted('quality', true), ['p12-t3', 'p12-t2', 'p12-t1', 'p12-t4']);
      expect(
          sorted('quality', false), ['p12-t1', 'p12-t2', 'p12-t3', 'p12-t4']);
      expect(sorted('codec', true), ['p12-t3', 'p12-t1', 'p12-t2', 'p12-t4']);
      expect(
          sorted('favorite', true), ['p12-t3', 'p12-t2', 'p12-t4', 'p12-t1']);
      expect(
          sorted('favorite', false), ['p12-t2', 'p12-t4', 'p12-t1', 'p12-t3']);
      expect(sorted('default', true), ['p12-t2', 'p12-t4', 'p12-t3', 'p12-t1']);
      expect(sorted('relevance', true), before);
      expect(sorted('relevance', false), before);
      expect(trackIds(trackFixture), before);
    });

    test('专辑、艺术家与流派数值排序把缺失值放末尾且随机稳定', () {
      final albumBefore = albumNames(albumFixture);
      List<String> albums(String field, bool asc) =>
          albumNames(sortAlbumsByField(albumFixture, field, asc));
      expect(albums('name', true), ['P12 Alpha', 'P12 Beta', 'P12 Gamma']);
      expect(albums('artist', true), ['P12 Beta', 'P12 Gamma', 'P12 Alpha']);
      expect(albums('year', true), ['P12 Gamma', 'P12 Alpha', 'P12 Beta']);
      expect(albums('year', false), ['P12 Beta', 'P12 Alpha', 'P12 Gamma']);
      expect(
          albums('trackCount', true), ['P12 Alpha', 'P12 Beta', 'P12 Gamma']);
      expect(albums('duration', true), ['P12 Alpha', 'P12 Gamma', 'P12 Beta']);
      expect(albums('quality', true), ['P12 Alpha', 'P12 Gamma', 'P12 Beta']);
      expect(albums('quality', false), ['P12 Beta', 'P12 Gamma', 'P12 Alpha']);
      final albumRandom = albums('random', true);
      expect(albums('random', true), albumRandom);
      expect(albumRandom.toSet(), albumBefore.toSet());
      expect(albumNames(albumFixture), albumBefore);

      final artistBefore = artistNames(artistFixture);
      List<String> artists(String field, bool asc) =>
          artistNames(sortArtistsByField(artistFixture, field, asc));
      expect(artists('name', true), ['P12 Alpha', 'P12 Middle', 'P12 Zeta']);
      expect(
          artists('albumCount', true), ['P12 Zeta', 'P12 Alpha', 'P12 Middle']);
      expect(
          artists('trackCount', true), ['P12 Zeta', 'P12 Alpha', 'P12 Middle']);
      expect(
          artists('duration', true), ['P12 Zeta', 'P12 Middle', 'P12 Alpha']);
      final artistRandom = artists('random', true);
      expect(artists('random', true), artistRandom);
      expect(artistRandom.toSet(), artistBefore.toSet());
      expect(artistNames(artistFixture), artistBefore);

      final genreBefore = genreNames(genreFixture);
      List<String> genres(String field, bool asc) =>
          genreNames(sortGenresByField(genreFixture, field, asc));
      expect(genres('name', true), ['Ambient', 'Jazz', 'Rock']);
      expect(genres('trackCount', true), ['Ambient', 'Rock', 'Jazz']);
      expect(genres('albumCount', true), ['Ambient', 'Rock', 'Jazz']);
      expect(genres('duration', true), ['Ambient', 'Rock', 'Jazz']);
      expect(genreNames(genreFixture), genreBefore);
    });
  });

  group('Pack 12 模块 A：SymfoniumSortBar 直选菜单', () {
    const options = [
      SortOption('name', '专辑名称', icon: Icons.album_outlined),
      SortOption('year', '发行年份', icon: Icons.calendar_today_outlined),
      SortOption('duration', '总时长', icon: Icons.timer_outlined),
    ];

    testWidgets('传入 sortOptions 时直选字段并独立回调升降序', (tester) async {
      String? selected;
      var toggles = 0;
      await _mount(
        tester,
        SymfoniumSortBar(
          palette: SymfoniumPalette.dark,
          sortLabel: '专辑名称',
          ascending: true,
          onToggleSort: () => toggles++,
          sortOptions: options,
          activeSortId: 'name',
          onSelectSort: (value) => selected = value,
        ),
      );
      expect(find.byTooltip('切换升序/降序'), findsOneWidget);
      expect(find.byTooltip('切换排序字段'), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);

      await tester.tap(find.text('专辑名称'));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<String>), findsNWidgets(3));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      for (final option in options) {
        expect(find.text(option.label), findsWidgets);
      }
      await tester.tap(find.text('发行年份').last);
      await tester.pumpAndSettle();
      expect(selected, 'year');
      expect(find.byType(PopupMenuItem<String>), findsNothing);

      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      expect(toggles, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('未传 sortOptions 时旧接口行为不变', (tester) async {
      var toggles = 0;
      var switches = 0;
      await _mount(
        tester,
        SymfoniumSortBar(
          palette: SymfoniumPalette.dark,
          sortLabel: '曲目标题',
          ascending: false,
          onToggleSort: () => toggles++,
          onSwitchSortField: () => switches++,
        ),
      );
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.byTooltip('切换升序/降序'), findsNothing);
      expect(find.byTooltip('切换排序字段'), findsOneWidget);
      await tester.tap(find.text('曲目标题'));
      await tester.pumpAndSettle();
      expect(toggles, 1);
      await tester.tap(find.byTooltip('切换排序字段'));
      await tester.pumpAndSettle();
      expect(switches, 1);
      expect(toggles, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Pack 12 模块 B：界面自定义中心零散窗口工坊', () {
    Future<void> scrollTo(WidgetTester tester, Finder target) async {
      final scrollable = find
          .descendant(
            of: find.byKey(const ValueKey(0)),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        target,
        350,
        scrollable: scrollable,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(target), alignment: 0.1);
      await tester.pumpAndSettle();
    }

    testWidgets('零散窗口卡片含预设、完整控件、独立导出导入并保留主界面', (tester) async {
      String? clipboardText;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = Map<dynamic, dynamic>.from(call.arguments as Map);
          clipboardText = args['text'] as String?;
        } else if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': clipboardText};
        }
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final temp = Directory.systemTemp.createTempSync('celeste-pack12-ui-');
      final controller =
          UiProfileController(file: File('${temp.path}/profile.json'));
      addTearDown(() {
        controller.dispose();
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final baseline = UiProfile().copyWith(<String, dynamic>{
        'themeMode': 'amoled',
        'colorSource': 'customSeed',
        'seedColorValue': 0xff123456,
        'cornerRadius': 18.0,
        'surfaceMaterial': 'frosted',
        'nowPlayingStyle': 'qobuz',
        'libraryColumns': 6,
        'libraryCardDensity': 'comfortable',
        'miniBarLayout': 'topProgress',
        'sortPreferences': {
          'albums': {'field': 'year', 'asc': false},
        },
      });
      controller.update(baseline);

      void expectMainPreserved() {
        final current = controller.profile;
        expect(current.themeMode, 'amoled');
        expect(current.colorSource, 'customSeed');
        expect(current.seedColorValue, 0xff123456);
        expect(current.cornerRadius, 18);
        expect(current.surfaceMaterial, 'frosted');
        expect(current.nowPlayingStyle, 'qobuz');
        expect(current.libraryColumns, 6);
        expect(current.libraryCardDensity, 'comfortable');
        expect(current.miniBarLayout, 'topProgress');
        expect(current.sortPreferences, baseline.sortPreferences);
      }

      await _mount(
        tester,
        InterfaceCustomizerPage(controller: controller, embedded: true),
      );
      expect(tester.takeException(), isNull);

      await scrollTo(tester, find.text('零散窗口与托盘皮肤'));
      expect(find.text('零散窗口与托盘皮肤'), findsOneWidget);
      expect(find.text('一键零散窗口预设'), findsOneWidget);
      for (final label in ['液态玻璃通透', '磨砂极简', '纯色 Hi-Fi']) {
        expect(find.text(label), findsOneWidget);
      }
      for (final id in ['liquidGlass', 'frostedStudio', 'pureSolid']) {
        expect(find.byKey(ValueKey('aux-preset-$id')), findsOneWidget);
      }
      for (final label in [
        '零散窗口材质',
        '封面氛围渐层',
        '强调色跟随封面',
        '托盘显示封面卡',
        '任务栏风格',
        '独立进度条样式',
      ]) {
        expect(find.text(label), findsOneWidget, reason: '应显示控件：$label');
      }
      for (final label in [
        '零散窗口不透明度 %',
        '托盘菜单与任务栏字号 %',
        '独立圆角',
        '封面圆角 %',
        '玻璃高光 %',
      ]) {
        expect(find.textContaining(label), findsOneWidget,
            reason: '应显示控件标签：$label');
      }
      for (final key in [
        'auxOpacity',
        'auxFontScale',
        'auxCornerRadius',
        'auxCoverRadiusPercent',
        'auxGlassHighlight',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }
      for (final label in [
        '导出零散窗口样式',
        '保存零散窗口 JSON',
        '导入零散窗口 JSON',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(
        find.text('顶部『导出方案 / 导入方案』也会自动包含全部零散窗口样式'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      final liquidPreset = find.byKey(const ValueKey('aux-preset-liquidGlass'));
      await tester.ensureVisible(liquidPreset);
      await tester.pumpAndSettle();
      await tester.tap(liquidPreset);
      await tester.pumpAndSettle();
      expect(controller.profile.auxSurfaceMaterial, 'liquidGlass');
      expect(controller.profile.auxOpacity, 90);
      expect(controller.profile.auxCornerRadius, 16);
      expect(controller.profile.auxGlassHighlight, 85);
      expect(controller.profile.auxAmbientCoverTint, isTrue);
      expect(controller.profile.auxTaskbarStyle, 'capsule');
      expect(controller.profile.auxSeekBarStyle, 'follow');
      expect(controller.profile.auxFontScale, 100);
      expect(controller.profile.auxCoverRadiusPercent, 14);
      expect(controller.profile.auxAccentFollowCover, isTrue);
      expect(controller.profile.auxTrayShowCover, isTrue);
      expectMainPreserved();
      expect(tester.takeException(), isNull);

      final frostedPreset =
          find.byKey(const ValueKey('aux-preset-frostedStudio'));
      await tester.ensureVisible(frostedPreset);
      await tester.pumpAndSettle();
      await tester.tap(frostedPreset);
      await tester.pumpAndSettle();
      expect(controller.profile.auxSurfaceMaterial, 'frosted');
      expect(controller.profile.auxOpacity, 94);
      expect(controller.profile.auxCornerRadius, 12);
      expect(controller.profile.auxGlassHighlight, 55);
      expect(controller.profile.auxAmbientCoverTint, isTrue);
      expect(controller.profile.auxTaskbarStyle, 'compact');
      expectMainPreserved();

      final solidPreset = find.byKey(const ValueKey('aux-preset-pureSolid'));
      await tester.ensureVisible(solidPreset);
      await tester.pumpAndSettle();
      await tester.tap(solidPreset);
      await tester.pumpAndSettle();
      expect(controller.profile.auxSurfaceMaterial, 'solid');
      expect(controller.profile.auxOpacity, 100);
      expect(controller.profile.auxCornerRadius, 10);
      expect(controller.profile.auxGlassHighlight, 25);
      expect(controller.profile.auxAmbientCoverTint, isFalse);
      expect(controller.profile.auxTaskbarStyle, 'minimal');
      expectMainPreserved();
      expect(tester.takeException(), isNull);

      final exportButton = find.text('导出零散窗口样式');
      await tester.ensureVisible(exportButton);
      await tester.pumpAndSettle();
      await tester.tap(exportButton);
      await tester.pumpAndSettle();
      expect(clipboardText, isNotNull);
      final exported = jsonDecode(clipboardText!) as Map<String, dynamic>;
      expect(exported['format'], 'celeste-aux-style');
      expect(exported['version'], 1);
      expect(exported['name'], 'Celeste 零散窗口样式');
      expect(
        (exported['auxStyle'] as Map).keys.toSet(),
        UiProfile.auxWindowKeys.toSet(),
      );
      expect(exported['auxStyle'], controller.profile.toAuxJson());
      expectMainPreserved();

      final importButton = find.text('导入零散窗口 JSON');
      await tester.ensureVisible(importButton);
      await tester.pumpAndSettle();
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      final importField = find.widgetWithText(TextField, '粘贴零散窗口 JSON');
      expect(importField, findsOneWidget);
      final payload = jsonEncode(<String, dynamic>{
        'format': 'celeste-aux-style',
        'version': 1,
        'name': 'Pack12 独立导入',
        'auxStyle': <String, dynamic>{
          'auxSurfaceMaterial': 'liquidGlass',
          'auxOpacity': 82,
          'auxFontScale': 110,
          'auxAmbientCoverTint': false,
          'auxCornerRadius': 21,
          'auxSeekBarStyle': 'waveform',
          'auxCoverRadiusPercent': 42,
          'auxGlassHighlight': 33,
          'auxAccentFollowCover': false,
          'auxTaskbarStyle': 'capsule',
          'auxTrayShowCover': false,
        },
      });
      await tester.ensureVisible(importField);
      await tester.pumpAndSettle();
      await tester.enterText(importField, payload);
      await tester.pump();
      final applyButton = find.text('应用零散窗口样式');
      await tester.ensureVisible(applyButton);
      await tester.pumpAndSettle();
      await tester.tap(applyButton);
      await tester.pumpAndSettle();
      final imported = controller.profile;
      expect(imported.auxSurfaceMaterial, 'liquidGlass');
      expect(imported.auxOpacity, 82);
      expect(imported.auxFontScale, 110);
      expect(imported.auxAmbientCoverTint, isFalse);
      expect(imported.auxCornerRadius, 21);
      expect(imported.auxSeekBarStyle, 'waveform');
      expect(imported.auxCoverRadiusPercent, 42);
      expect(imported.auxGlassHighlight, 33);
      expect(imported.auxAccentFollowCover, isFalse);
      expect(imported.auxTaskbarStyle, 'capsule');
      expect(imported.auxTrayShowCover, isFalse);
      expectMainPreserved();
      expect(importField, findsNothing);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(importButton);
      await tester.pumpAndSettle();
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      final rawField = find.widgetWithText(TextField, '粘贴零散窗口 JSON');
      expect(rawField, findsOneWidget);
      await tester.ensureVisible(rawField);
      await tester.pumpAndSettle();
      await tester.enterText(
        rawField,
        jsonEncode(<String, dynamic>{
          'auxOpacity': 77,
          'auxTaskbarStyle': 'minimal',
          'auxTrayShowCover': true,
        }),
      );
      await tester.pump();
      final rawApply = find.text('应用零散窗口样式');
      await tester.ensureVisible(rawApply);
      await tester.pumpAndSettle();
      await tester.tap(rawApply);
      await tester.pumpAndSettle();
      expect(controller.profile.auxOpacity, 77);
      expect(controller.profile.auxTaskbarStyle, 'minimal');
      expect(controller.profile.auxTrayShowCover, isTrue);
      expect(controller.profile.auxSurfaceMaterial, 'liquidGlass');
      expect(controller.profile.auxCornerRadius, 21);
      expectMainPreserved();
      expect(rawField, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Pack 12 模块 A：页面排序接入', () {
    testWidgets('AlbumsGridPage 七维排序与升降序持久化', (tester) async {
      _useFreshProfile();
      await _mount(
        tester,
        AlbumsGridPage(
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          albums: albumFixture,
          onBack: () {},
          onOpenAlbum: (_) {},
          onPlayAlbum: (_) {},
          onPlayTracks: (_) {},
        ),
      );
      expect(_albumWidgetOrder(tester), ['P12 Alpha', 'P12 Beta', 'P12 Gamma']);
      final popup = find.byType(PopupMenuButton<String>);
      expect(popup, findsOneWidget);

      await _selectSort(tester, popup, '发行年份');
      expect(_albumWidgetOrder(tester), ['P12 Gamma', 'P12 Alpha', 'P12 Beta']);
      expect(
          UiProfileController.instance.getSort('albums', 'name').field, 'year');
      expect(
          UiProfileController.instance.getSort('albums', 'name').asc, isTrue);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      expect(_albumWidgetOrder(tester), ['P12 Beta', 'P12 Alpha', 'P12 Gamma']);
      expect(
          UiProfileController.instance.getSort('albums', 'name').asc, isFalse);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      await _selectSort(tester, popup, '曲目数量');
      expect(_albumWidgetOrder(tester), ['P12 Alpha', 'P12 Beta', 'P12 Gamma']);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '总时长');
      expect(_albumWidgetOrder(tester), ['P12 Alpha', 'P12 Gamma', 'P12 Beta']);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '音质规格');
      expect(_albumWidgetOrder(tester), ['P12 Alpha', 'P12 Gamma', 'P12 Beta']);
      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      expect(_albumWidgetOrder(tester), ['P12 Beta', 'P12 Gamma', 'P12 Alpha']);
      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '专辑艺术家');
      expect(_albumWidgetOrder(tester), ['P12 Beta', 'P12 Gamma', 'P12 Alpha']);
      expect(UiProfileController.instance.getSort('albums', 'name').field,
          'artist');
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '随机排序');
      expect(_albumWidgetOrder(tester).toSet(),
          albumFixture.map((album) => album.name).toSet());
      expect(UiProfileController.instance.getSort('albums', 'name').field,
          'random');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('TracksListPage 多维排序与升降序持久化', (tester) async {
      _useFreshProfile();
      await _mount(
        tester,
        TracksListPage(
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          tracks: trackFixture,
          currentTrackId: '',
          onBack: () {},
          onPlayTrack: (_) {},
          onPlayTracks: (_) {},
        ),
      );
      expect(_trackWidgetOrder(tester), [
        'P12 Alpha Song',
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
      ]);
      final popup = find.byType(PopupMenuButton<String>);
      expect(popup, findsOneWidget);

      await _selectSort(tester, popup, '发行年份');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Alpha Song',
        'P12 Gamma Song',
        'P12 Delta Song',
      ]);
      expect(UiProfileController.instance.getSort('tracks', 'title').field,
          'year');
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 beta Song',
        'P12 Delta Song',
      ]);
      expect(
          UiProfileController.instance.getSort('tracks', 'title').asc, isFalse);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      await _selectSort(tester, popup, '音质规格');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 beta Song',
        'P12 Alpha Song',
        'P12 Delta Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '音频格式');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 beta Song',
        'P12 Delta Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '喜欢优先');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Alpha Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '曲目号');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 Delta Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '时长');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '专辑');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
      ]);
      await tester.tap(find.byTooltip('切换升序/降序'));
      await tester.pumpAndSettle();
      expect(_trackWidgetOrder(tester), [
        'P12 Alpha Song',
        'P12 Gamma Song',
        'P12 Delta Song',
        'P12 beta Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '艺术家');
      expect(_trackWidgetOrder(tester), [
        'P12 Delta Song',
        'P12 Alpha Song',
        'P12 Gamma Song',
        'P12 beta Song',
      ]);
      final saved = UiProfileController.instance.getSort('tracks', 'title');
      expect(saved.field, 'artist');
      expect(saved.asc, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('AlbumDetailPage 五维曲目排序与单列底部留白', (tester) async {
      _useFreshProfile();
      await _mount(
        tester,
        AlbumDetailPage(
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          album: detailAlbumFixture,
          moreByArtist: const [],
          currentTrackId: '',
          onBack: () {},
          onOpenAlbum: (_) {},
          onOpenArtistName: (_) {},
          onPlayTrack: (_) {},
          onPlayTracks: (_) {},
        ),
      );
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 Delta Song',
      ]);
      final popup = find.byType(PopupMenuButton<String>);
      expect(popup, findsOneWidget);

      await _selectSort(tester, popup, '时长');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '曲目标题');
      expect(_trackWidgetOrder(tester), [
        'P12 Alpha Song',
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '喜欢优先');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Alpha Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, popup, '艺术家');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 Delta Song',
      ]);
      expect(
          UiProfileController.instance
              .getSort('albumDetail', 'trackNumber')
              .field,
          'artist');
      expect(tester.takeException(), isNull);

      final scrollFinder = find.byKey(const ValueKey('album-detail-scroll'));
      expect(scrollFinder, findsOneWidget);
      final scroll = tester.widget<CustomScrollView>(scrollFinder);
      expect(scroll.slivers, isNotEmpty);
      expect(scroll.slivers.last.key,
          const ValueKey('album-detail-bottom-spacer'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('ArtistDetailPage 专辑与曲目区块排序及持久化', (tester) async {
      _useFreshProfile();
      await _mount(
        tester,
        ArtistDetailPage(
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          artist: detailArtistFixture,
          currentTrackId: '',
          onBack: () {},
          onOpenAlbum: (_) {},
          onPlayTrack: (_) {},
          onPlayTracks: (_) {},
        ),
      );
      expect(_albumWidgetOrder(tester), ['P12 Gamma', 'P12 Alpha', 'P12 Beta']);
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
        'P12 Alpha Song',
      ]);

      final popups = find.byType(PopupMenuButton<String>);
      expect(popups, findsNWidgets(2));
      final albumPopup = popups.first;
      final trackPopup = popups.last;
      final toggleButtons = find.byTooltip('切换升序/降序');
      expect(toggleButtons, findsNWidgets(2));

      await _selectSort(tester, albumPopup, '曲目数量');
      expect(_albumWidgetOrder(tester), ['P12 Alpha', 'P12 Beta', 'P12 Gamma']);
      expect(
          UiProfileController.instance
              .getSort('artistDetailAlbums', 'year')
              .field,
          'trackCount');
      expect(tester.takeException(), isNull);

      await _selectSort(tester, albumPopup, '总时长');
      expect(_albumWidgetOrder(tester), ['P12 Alpha', 'P12 Gamma', 'P12 Beta']);
      await tester.tap(toggleButtons.first);
      await tester.pumpAndSettle();
      expect(_albumWidgetOrder(tester), ['P12 Beta', 'P12 Gamma', 'P12 Alpha']);
      await _selectSort(tester, albumPopup, '专辑名称');
      expect(_albumWidgetOrder(tester), ['P12 Gamma', 'P12 Beta', 'P12 Alpha']);
      final albumPref =
          UiProfileController.instance.getSort('artistDetailAlbums', 'year');
      expect(albumPref.field, 'name');
      expect(albumPref.asc, isFalse);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, trackPopup, '音质规格');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 beta Song',
        'P12 Alpha Song',
        'P12 Delta Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, trackPopup, '发行年份');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Alpha Song',
        'P12 Gamma Song',
        'P12 Delta Song',
      ]);
      await tester.tap(toggleButtons.last);
      await tester.pumpAndSettle();
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 beta Song',
        'P12 Delta Song',
      ]);
      await tester.tap(toggleButtons.last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await _selectSort(tester, trackPopup, '喜欢优先');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Alpha Song',
      ]);
      expect(tester.takeException(), isNull);

      await _selectSort(tester, trackPopup, '曲目标题');
      expect(_trackWidgetOrder(tester), [
        'P12 Alpha Song',
        'P12 beta Song',
        'P12 Delta Song',
        'P12 Gamma Song',
      ]);
      final trackPref =
          UiProfileController.instance.getSort('artistDetailTracks', 'default');
      expect(trackPref.field, 'title');
      expect(trackPref.asc, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('SymfoniumSearchPage 搜索结果支持多维排序并持久化', (tester) async {
      _useFreshProfile();
      await _mount(
        tester,
        SymfoniumSearchPage(
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          tracks: trackFixture,
          albums: const [],
          artists: const [],
          genres: const [],
          currentTrackId: '',
          onOpenAlbum: (_) {},
          onOpenArtist: (_) {},
          onPlayTrack: (_) {},
        ),
      );
      await tester.enterText(find.byType(TextField), 'P12');
      await tester.pumpAndSettle();
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 Alpha Song',
        'P12 Delta Song',
        'P12 beta Song',
      ]);
      final popup = find.byType(PopupMenuButton<String>);
      expect(popup, findsOneWidget);

      await _selectSort(tester, popup, '发行年份');
      expect(_trackWidgetOrder(tester), [
        'P12 beta Song',
        'P12 Alpha Song',
        'P12 Gamma Song',
        'P12 Delta Song',
      ]);
      await _selectSort(tester, popup, '音质规格');
      expect(_trackWidgetOrder(tester), [
        'P12 Gamma Song',
        'P12 beta Song',
        'P12 Alpha Song',
        'P12 Delta Song',
      ]);
      expect(UiProfileController.instance.getSort('search', 'relevance').field,
          'quality');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
