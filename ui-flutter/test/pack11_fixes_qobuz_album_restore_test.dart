import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

class _Pack11Client extends Pack2Client {
  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    if (command == 'nowPlaying') {
      return {
        'ok': true,
        'data': {
          'lyricState': 'ready',
          'lines': [
            {'t': 0.0, 'text': '星光落在窗边'},
            {'t': 18.0, 'text': '微风掠过耳畔'},
            {'t': 42.0, 'text': 'Starlight by the window', 'tr': true},
            {'t': 64.0, 'text': '把此刻留在歌里'},
          ],
          'audio': {
            'codec': 'flac',
            'bitDepth': 24,
            'sampleRate': 96000,
            'kbps': 2980,
            'channels': 2,
          },
        },
      };
    }
    if (command == 'waveform') {
      return {
        'ok': true,
        'data': {
          'peaks': List<double>.generate(
              48, (i) => 0.25 + 0.65 * ((i * 7) % 11) / 10.0),
        },
      };
    }
    return super.sendCommand(command, extra);
  }
}

void _noop() {}

NowPlayingOverlay _buildOverlay({
  required UiProfile profile,
  required _Pack11Client client,
  required VoidCallback onClose,
  Color fill = const Color(0xFF2B6F8C),
  Color accent = const Color(0xFF6BA6C9),
}) {
  return NowPlayingOverlay(
    palette: SymfoniumPalette.fromProfile(profile, Brightness.dark),
    client: client,
    playback: const LivePlaybackState(
      trackId: 'pack11-track',
      title: '星光落在窗边',
      artist: 'Celeste 测试艺术家',
      album: 'Pack 11 验收专辑',
      positionSeconds: 64,
      durationSeconds: 306,
      volume: 72,
      isPlaying: true,
      isFavorite: true,
    ),
    dynamicFill: fill,
    dynamicAccent: accent,
    onClose: onClose,
    onTogglePlay: _noop,
    onPrevious: _noop,
    onNext: _noop,
    onToggleFavorite: _noop,
    onOpenQueue: _noop,
    onOpenAudioSettings: _noop,
    onOpenDsp: _noop,
    onSeekSeconds: (_) {},
    onVolumeChanged: (_) {},
    onCycleOrder: (_) {},
  );
}

Future<void> _pumpOverlay(
  WidgetTester tester, {
  required UiProfile profile,
  required _Pack11Client client,
  required VoidCallback onClose,
  Size size = const Size(1280, 800),
  Color fill = const Color(0xFF2B6F8C),
  Color accent = const Color(0xFF6BA6C9),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: _buildOverlay(
        profile: profile,
        client: client,
        onClose: onClose,
        fill: fill,
        accent: accent,
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 220));
}

UiProfileController _controller() => UiProfileController.instance;

void main() {
  group('Pack 11 修复 4：Qobuz 风格与旧存档兼容', () {
    test('nowPlayingStyles 包含 qobuz 且彻底移除 custom', () {
      expect(nowPlayingStyles, contains('qobuz'));
      expect(nowPlayingStyles, isNot(contains('custom')));
      expect(nowPlayingStyles.length, 6);
      expect(
        nowPlayingStyles,
        containsAll(<String>[
          'appleMusic',
          'tidal',
          'samsungMusic',
          'stellarMaterial',
          'spotie',
          'qobuz',
        ]),
      );
    });

    test('旧 JSON 的 custom 自动映射为 qobuz 且非法值仍被拒绝', () {
      final profile = UiProfile.fromJson({'nowPlayingStyle': 'custom'});
      expect(profile.nowPlayingStyle, 'qobuz');
      expect(profile.layoutLayer.nowPlayingStyle, 'qobuz');
      expect(nowPlayingStyles, contains(profile.nowPlayingStyle));
      final roundTrip = UiProfile.decode(profile.encode());
      expect(roundTrip.nowPlayingStyle, 'qobuz');
      expect(
        () => UiProfile.fromJson({'nowPlayingStyle': 'not-a-style'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('7 个内置预设均开启封面动态取色且不再引用 custom', () {
      expect(builtInThemePresets.length, 7);
      for (final preset in builtInThemePresets) {
        expect(preset.profile.nowPlayingStyle, isNot('custom'),
            reason: '${preset.id} 不应再使用已删除的 custom 风格');
        expect(nowPlayingStyles, contains(preset.profile.nowPlayingStyle),
            reason: '${preset.id} 风格必须合法');
        expect(preset.profile.dynamicNowPlayingColor, isTrue,
            reason: '${preset.id} 应默认开启封面动态取色');
      }
      final byId = {
        for (final preset in builtInThemePresets) preset.id: preset
      };
      expect(byId['studioFrosted']!.profile.nowPlayingStyle, 'qobuz');
      expect(byId['deepSeaCapsule']!.profile.nowPlayingStyle, 'appleMusic');
    });
  });

  group('Pack 11 修复 3/4：NowPlayingOverlay 统一外壳与不透明底座', () {
    testWidgets('六种软件风格在宽/窄屏下均有居中白条与完全不透明底座', (tester) async {
      final controller = _controller();
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = _Pack11Client();

      const styles = <String>[
        'appleMusic',
        'tidal',
        'samsungMusic',
        'stellarMaterial',
        'spotie',
        'qobuz',
      ];
      const sizes = <Size>[Size(1280, 800), Size(800, 640)];

      for (final style in styles) {
        final profile = UiProfile().copyWith({
          'nowPlayingStyle': style,
          'nowPlayingCoverRotate': false,
        });
        controller.profile = profile;
        for (final size in sizes) {
          await _pumpOverlay(
            tester,
            profile: profile,
            client: client,
            onClose: _noop,
            size: size,
          );
          expect(tester.takeException(), isNull,
              reason: '$style 在 $size 下不应出现异常或布局溢出');

          final handleFinder =
              find.byKey(const ValueKey('now-playing-drag-handle'));
          expect(handleFinder, findsOneWidget,
              reason: '$style 在 $size 下应显示统一顶部白条');
          expect(tester.getSize(handleFinder), const Size(44, 4),
              reason: '$style 白条尺寸应为 44x4');
          final handle = tester.widget<Container>(handleFinder);
          final decoration = handle.decoration;
          expect(decoration, isA<BoxDecoration>(),
              reason: '$style 白条应使用 BoxDecoration');
          final handleColor = (decoration! as BoxDecoration).color!;
          expect(handleColor.r, closeTo(1.0, 0.01));
          expect(handleColor.g, closeTo(1.0, 0.01));
          expect(handleColor.b, closeTo(1.0, 0.01));
          expect(handleColor.a, closeTo(0.78, 0.01),
              reason: '$style 白条透明度应为 0.78');

          final baseFinder =
              find.byKey(const ValueKey('now-playing-opaque-base'));
          expect(baseFinder, findsOneWidget);
          final base = tester.widget<Material>(baseFinder);
          final baseColor = base.color;
          expect(baseColor, isNotNull);
          expect(baseColor!.a, closeTo(1.0, 0.001),
              reason: '$style 外层容器必须 100% 不透明');

          final fillFinder =
              find.byKey(const ValueKey('now-playing-opaque-fill'));
          expect(fillFinder, findsOneWidget);
          final fill = tester.widget<ColoredBox>(fillFinder);
          expect(fill.color.a, closeTo(1.0, 0.001),
              reason: '$style 背景底层必须 100% 不透明');
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });

    testWidgets('顶部白条点击触发一次 onClose', (tester) async {
      final controller = _controller();
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final profile = UiProfile().copyWith({
        'nowPlayingStyle': 'qobuz',
        'nowPlayingCoverRotate': false,
      });
      controller.profile = profile;
      var closedCount = 0;

      await _pumpOverlay(
        tester,
        profile: profile,
        client: _Pack11Client(),
        onClose: () => closedCount++,
        size: const Size(800, 640),
      );
      final handleFinder =
          find.byKey(const ValueKey('now-playing-drag-handle'));
      await tester.tapAt(tester.getCenter(handleFinder));
      await tester.pump();
      expect(closedCount, 1);

      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });

    testWidgets('Qobuz 窄屏回退布局无溢出且保留统一白条与音质徽章', (tester) async {
      final controller = _controller();
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final profile = UiProfile().copyWith({
        'nowPlayingStyle': 'qobuz',
        'nowPlayingCoverRotate': false,
      });
      controller.profile = profile;

      await _pumpOverlay(
        tester,
        profile: profile,
        client: _Pack11Client(),
        onClose: _noop,
        size: const Size(540, 900),
      );
      expect(tester.takeException(), isNull,
          reason: 'Qobuz 在 540x900 窄屏回退下不应溢出');
      expect(find.byKey(const ValueKey('now-playing-drag-handle')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('qobuz-quality-badge')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });

    testWidgets('底座颜色随封面动态取色而非固定偏色', (tester) async {
      final controller = _controller();
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final profile = UiProfile().copyWith({
        'nowPlayingStyle': 'samsungMusic',
        'nowPlayingCoverRotate': false,
      });
      controller.profile = profile;
      final client = _Pack11Client();

      await _pumpOverlay(
        tester,
        profile: profile,
        client: client,
        onClose: _noop,
        size: const Size(1280, 800),
        fill: const Color(0xFFFF0000),
        accent: const Color(0xFFFF6B6B),
      );
      final redBase = tester
          .widget<Material>(
              find.byKey(const ValueKey('now-playing-opaque-base')))
          .color!;
      expect(redBase.a, closeTo(1.0, 0.001));
      expect(redBase.r, greaterThan(redBase.b));

      await _pumpOverlay(
        tester,
        profile: profile,
        client: client,
        onClose: _noop,
        size: const Size(1280, 800),
        fill: const Color(0xFF0000FF),
        accent: const Color(0xFF6B8BFF),
      );
      final blueBase = tester
          .widget<Material>(
              find.byKey(const ValueKey('now-playing-opaque-base')))
          .color!;
      expect(blueBase.a, closeTo(1.0, 0.001));
      expect(blueBase.b, greaterThan(blueBase.r));
      expect(redBase, isNot(equals(blueBase)));

      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });
  });

  group('Pack 11 修复 5：AlbumDetailPage 单列还原与底部留白', () {
    testWidgets('宽屏 1280x800 下保持单列且末项响应 MediaQuery padding.bottom',
        (tester) async {
      final controller = _controller();
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      controller.profile = UiProfile().copyWith({
        'nowPlayingCoverRotate': false,
      });

      final tracks = [
        TrackItem.fromJson({
          'id': 'pack11-t1',
          'title': '第一首',
          'artist': '测试艺术家',
          'album': 'Pack 11 验收专辑',
          'albumArtist': '测试艺术家',
          'duration': 180,
          'trackNumber': 1,
          'year': 2026,
          'genre': '电子',
          'filePath': r'C:\Music\pack11\t1.flac',
          'codec': 'flac',
          'bits': 24,
          'sampleRate': 96000,
          'bitrate': 2304,
        }),
        TrackItem.fromJson({
          'id': 'pack11-t2',
          'title': '第二首',
          'artist': '测试艺术家',
          'album': 'Pack 11 验收专辑',
          'albumArtist': '测试艺术家',
          'duration': 200,
          'trackNumber': 2,
          'year': 2026,
          'genre': '电子',
          'filePath': r'C:\Music\pack11\t2.flac',
          'codec': 'flac',
          'bits': 24,
          'sampleRate': 96000,
          'bitrate': 2304,
        }),
      ];
      final album = AlbumGroup(
        name: 'Pack 11 验收专辑',
        artist: '测试艺术家',
        year: 2026,
        coverTrackId: 'pack11-t1',
        tracks: tracks,
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      final client = _Pack11Client();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              size: Size(1280, 800),
              padding: EdgeInsets.only(bottom: 72),
            ),
            child: AlbumDetailPage(
              palette: SymfoniumPalette.dark,
              client: client,
              album: album,
              moreByArtist: const [],
              currentTrackId: 'pack11-t1',
              onBack: _noop,
              onOpenAlbum: (_) {},
              onOpenArtistName: (_) {},
              onPlayTrack: (_) {},
              onPlayTracks: (_) {},
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);

      final scrollFinder = find.byKey(const ValueKey('album-detail-scroll'));
      expect(scrollFinder, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlbumDetailPage),
          matching: find.byType(CustomScrollView),
        ),
        findsOneWidget,
        reason: '宽屏下专辑详情必须保持单列，不得拆成左右两个滚动视图',
      );
      final scroll = tester.widget<CustomScrollView>(scrollFinder);
      expect(scroll.slivers, isNotEmpty);
      expect(scroll.slivers.last.key,
          const ValueKey('album-detail-bottom-spacer'));
      final spacer = scroll.slivers.last as SliverToBoxAdapter;
      final spacerChild = spacer.child;
      expect(spacerChild, isA<SizedBox>());
      expect((spacerChild! as SizedBox).height, 88,
          reason: '底部留白应为 16 + MediaQuery.padding.bottom(72)');

      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });
  });
}
