import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/artwork_generator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

class _Pack10Client extends Pack2Client {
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

void main() {
  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1280, 800),
    bool settle = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
    }
  }

  group('Pack 10 模块 A：UiProfile 新字段与预设软件风格标注', () {
    test('新字段默认值、JSON 往返、枚举校验与五层视图无损', () {
      final profile = UiProfile();
      expect(profile.nowPlayingStyle, 'appleMusic');
      expect(profile.nowPlayingLyricsSide, 'right');
      expect(profile.artistAvatarShape, 'circle');

      final json = profile.toJson();
      expect(json['nowPlayingStyle'], 'appleMusic');
      expect(json['nowPlayingLyricsSide'], 'right');
      expect(json['artistAvatarShape'], 'circle');
      expect(UiProfile.fromJson(json).toJson(), json);
      expect(profile.layoutLayer.nowPlayingStyle, 'appleMusic');
      expect(profile.layoutLayer.nowPlayingLyricsSide, 'right');
      expect(profile.shellLayer.artistAvatarShape, 'circle');

      final custom = profile.copyWith({
        'nowPlayingStyle': 'tidal',
        'nowPlayingLyricsSide': 'left',
        'artistAvatarShape': 'squircle',
      });
      expect(custom.nowPlayingStyle, 'tidal');
      expect(custom.nowPlayingLyricsSide, 'left');
      expect(custom.artistAvatarShape, 'squircle');
      expect(custom.layoutLayer.nowPlayingStyle, 'tidal');
      expect(custom.layoutLayer.nowPlayingLyricsSide, 'left');
      expect(custom.shellLayer.artistAvatarShape, 'squircle');
      expect(UiProfile.fromJson(custom.toJson()).toJson(), custom.toJson());

      for (final value in nowPlayingStyles) {
        expect(UiProfile.fromJson({'nowPlayingStyle': value}).nowPlayingStyle,
            value);
      }
      for (final value in nowPlayingLyricsSides) {
        expect(
            UiProfile.fromJson({'nowPlayingLyricsSide': value})
                .nowPlayingLyricsSide,
            value);
      }
      for (final value in artistAvatarShapes) {
        expect(
            UiProfile.fromJson({'artistAvatarShape': value}).artistAvatarShape,
            value);
      }
      expect(() => UiProfile.fromJson({'nowPlayingStyle': 'unknown'}),
          throwsA(isA<FormatException>()));
      expect(() => UiProfile.fromJson({'nowPlayingLyricsSide': 'middle'}),
          throwsA(isA<FormatException>()));
      expect(() => UiProfile.fromJson({'artistAvatarShape': 'triangle'}),
          throwsA(isA<FormatException>()));
    });

    test('7 套内置预设与默认预设 ID 保留，并明确标注软件风格', () {
      expect(builtInThemePresets.map((p) => p.id).toSet(), {
        'studioFrosted',
        'deepSeaCapsule',
        'emeraldContrast',
        'crimsonImmersive',
        'stellarWaveform',
        'ultraBlackHalo',
        'pureBlackHiFi',
      });
      final byId = {for (final p in builtInThemePresets) p.id: p};

      expect(byId['studioFrosted']!.name, 'Qobuz 风格 · 录音室磨砂');
      expect(byId['studioFrosted']!.subtitle, 'Qobuz 风格 · 深灰磨砂与居中大号歌词');
      expect(byId['studioFrosted']!.profile.nowPlayingStyle, 'qobuz');

      expect(byId['deepSeaCapsule']!.name, 'Symphi 风格 · 深海双胶囊');
      expect(byId['deepSeaCapsule']!.subtitle,
          'Symphi 风格 · AMOLED 纯黑与双胶囊波浪进度');
      expect(byId['deepSeaCapsule']!.profile.nowPlayingStyle, 'appleMusic');

      expect(byId['emeraldContrast']!.name, 'Spotie 风格 · 翡翠高对比');
      expect(byId['emeraldContrast']!.subtitle,
          'Spotie / Spotify 风格 · 亮绿歌名与方圆播放键');
      expect(byId['emeraldContrast']!.profile.nowPlayingStyle, 'spotie');
      expect(byId['emeraldContrast']!.profile.nowPlayingLyricsSide, 'right');

      expect(byId['crimsonImmersive']!.name, 'Apple Music 风格 · 绯红沉浸');
      expect(byId['crimsonImmersive']!.subtitle,
          'Apple Music 风格 · 绯红磨砂与浮动封面');
      expect(byId['crimsonImmersive']!.profile.nowPlayingStyle, 'appleMusic');

      expect(byId['stellarWaveform']!.name, 'Stellar Material 风格 · 星曜波形');
      expect(byId['stellarWaveform']!.subtitle,
          'Stellar Material 风格 · 横屏波形与 M3 非对称大播控');
      expect(byId['stellarWaveform']!.profile.nowPlayingStyle, 'stellarMaterial');
      expect(byId['stellarWaveform']!.profile.nowPlayingLyricsSide, 'right');
      expect(byId['stellarWaveform']!.profile.seekBarStyle, 'waveform');

      expect(byId['ultraBlackHalo']!.name, 'Samsung Music 风格 · 极黑光晕');
      expect(byId['ultraBlackHalo']!.subtitle,
          'Samsung Music 风格 · 左侧歌词与右侧圆角封面');
      expect(byId['ultraBlackHalo']!.profile.nowPlayingStyle, 'samsungMusic');
      expect(byId['ultraBlackHalo']!.profile.nowPlayingLyricsSide, 'left');
      expect(byId['ultraBlackHalo']!.profile.nowPlayingBgStyle, 'glow');

      expect(byId['pureBlackHiFi']!.name, 'TIDAL 风格 · 纯黑 HiFi');
      expect(byId['pureBlackHiFi']!.subtitle,
          'TIDAL 风格 · 大方封面底栏播控与左右歌词');
      expect(byId['pureBlackHiFi']!.profile.nowPlayingStyle, 'tidal');
      expect(byId['pureBlackHiFi']!.profile.nowPlayingLyricsSide, 'right');
      expect(byId['pureBlackHiFi']!.profile.nowPlayingBgStyle, 'flatAccent');

      expect(celesteDefaultPreset.id, 'celesteDefault');
      expect(celesteDefaultPreset.name, 'Celeste 默认 · Apple Music 风格');
      expect(celesteDefaultPreset.subtitle, 'Apple Music 风格 · 经典沉浸双栏');
      expect(celesteDefaultPreset.profile.nowPlayingStyle, 'appleMusic');
      expect(celesteDefaultPreset.profile.toJson(), UiProfile().toJson());
    });
  });

  group('Pack 10 模块 B：NowPlayingOverlay 专属软件风格', () {
    testWidgets('五种软件风格在多尺寸下渲染零异常、零溢出', (tester) async {
      final controller = UiProfileController.instance;
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      void noop() {}

      Widget buildOverlay() => NowPlayingOverlay(
            palette:
                SymfoniumPalette.fromProfile(controller.profile, Brightness.dark),
            client: _Pack10Client(),
            playback: const LivePlaybackState(
              trackId: 'pack10-track',
              title: '星光落在窗边',
              artist: 'Celeste 测试艺术家',
              album: 'Pack 10 验收专辑',
              positionSeconds: 64,
              durationSeconds: 306,
              volume: 72,
              isPlaying: true,
              isFavorite: true,
            ),
            dynamicFill: const Color(0xFF2B6F8C),
            dynamicAccent: const Color(0xFF6BA6C9),
            onClose: noop,
            onTogglePlay: noop,
            onPrevious: noop,
            onNext: noop,
            onToggleFavorite: noop,
            onOpenQueue: noop,
            onOpenAudioSettings: noop,
            onOpenDsp: noop,
            onSeekSeconds: (_) {},
            onVolumeChanged: (_) {},
            onCycleOrder: (_) {},
          );

      final cases = <String, Map<String, dynamic>>{
        'tidal-right': {
          'nowPlayingStyle': 'tidal',
          'nowPlayingLyricsSide': 'right',
        },
        'tidal-left': {
          'nowPlayingStyle': 'tidal',
          'nowPlayingLyricsSide': 'left',
        },
        'tidal-hidden': {
          'nowPlayingStyle': 'tidal',
          'nowPlayingLyricsSide': 'hidden',
        },
        'samsung-left': {
          'nowPlayingStyle': 'samsungMusic',
          'nowPlayingLyricsSide': 'left',
        },
        'samsung-right': {
          'nowPlayingStyle': 'samsungMusic',
          'nowPlayingLyricsSide': 'right',
        },
        'stellarMaterial': {
          'nowPlayingStyle': 'stellarMaterial',
          'nowPlayingLyricsSide': 'right',
          'seekBarStyle': 'waveform',
        },
        'spotie': {
          'nowPlayingStyle': 'spotie',
          'nowPlayingLyricsSide': 'right',
        },
        'appleMusic': {
          'nowPlayingStyle': 'appleMusic',
          'nowPlayingLyricsSide': 'right',
        },
      };

      for (final entry in cases.entries) {
        controller.profile = UiProfile().copyWith({
          ...entry.value,
          'nowPlayingCoverRotate': false,
        });
        for (final size in const [Size(1280, 800), Size(800, 640)]) {
          await mount(tester, buildOverlay(), size: size);
          expect(tester.takeException(), isNull,
              reason: '${entry.key} 在 $size 下不应发生异常或布局溢出');
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });
  });

  group('Pack 10 模块 C：艺术家头像形状与穿帮修复', () {
    testWidgets('四种头像形状均正常渲染且不存在 Padding(all: 24) 内嵌小方块',
        (tester) async {
      final controller = UiProfileController.instance;
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      final client = _Pack10Client();
      const palette = SymfoniumPalette.dark;

      for (final shape in artistAvatarShapes) {
        for (final trackIds in const [
          ['cover-track-1'],
          <String>[],
        ]) {
          controller.profile = UiProfile().copyWith({
            'artistAvatarShape': shape,
            'nowPlayingCoverRotate': false,
          });
          await mount(
            tester,
            Center(
              child: SizedBox(
                width: 180,
                height: 180,
                child: ProfileArtwork(
                  artworkId: 'artist:pack10-$shape-${trackIds.length}',
                  title: 'Celeste 艺术家',
                  trackIds: trackIds,
                  client: client,
                  palette: palette,
                  circle: true,
                ),
              ),
            ),
            size: const Size(640, 640),
          );
          expect(tester.takeException(), isNull,
              reason: '头像形状 $shape（封面数 ${trackIds.length}）应正常渲染');
          if (shape == 'circle') {
            expect(find.byType(ClipOval), findsWidgets);
          } else if (shape == 'squircle') {
            expect(find.byType(ClipPath), findsWidgets);
          } else {
            expect(find.byType(ClipRRect), findsWidgets);
          }
          final innerSquarePadding = find.descendant(
            of: find.byType(ProfileArtwork),
            matching: find.byWidgetPredicate((widget) {
              if (widget is Padding) {
                return widget.padding == const EdgeInsets.all(24);
              }
              return false;
            }),
          );
          expect(innerSquarePadding, findsNothing,
              reason: '头像形状 $shape 不应再出现居中内嵌小方块穿帮');
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.profile = old;
    });
  });
}
