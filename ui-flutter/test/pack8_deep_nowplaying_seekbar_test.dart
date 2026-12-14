import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/celeste_seek_bar.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

class _Pack8Client extends Pack2Client {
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
            {'t': 10.0, 'text': 'Starlight by the window', 'tr': true},
          ],
          'audio': {
            'codec': 'flac',
            'bitDepth': 24,
            'sampleRate': 96000,
            'kbps': 2980,
            'channels': 2,
          }
        }
      };
    }
    return super.sendCommand(command, extra);
  }
}

void main() {
  Future<void> mount(WidgetTester tester, Widget child,
      {Size size = const Size(1400, 960), bool settle = false}) async {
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

  group('底栏与进度条协调性修复验收', () {
    testWidgets('topProgress 钳制大圆角并启用 edgeTrack，4 种进度条样式悬停零异常',
        (tester) async {
      final client = _Pack8Client();
      const pb = LivePlaybackState(
        trackId: 't1',
        title: 'あたしの心臓あげる',
        artist: '黒木渚',
        album: '黒キ渚',
        positionSeconds: 64,
        durationSeconds: 306,
        isPlaying: true,
      );

      // 即使传入 cornerRadius: 62，topProgress 也钳制圆角 <= 16 且使用 edgeTrack 线性进度带
      await mount(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: SymfoniumFloatingBar(
            layout: 'topProgress',
            floating: true,
            cornerRadius: 62,
            palette: SymfoniumPalette.dark,
            client: client,
            playback: pb,
            dynamicBarFill: null,
            dynamicBarAccent: const Color(0xFFD9C36A),
            onTogglePlay: () {},
            onPrevious: () {},
            onNext: () {},
            onToggleFavorite: () {},
            onOpenQueue: () {},
            onOpenNowPlaying: () {},
            onSeekSeconds: (_) {},
            onVolumeChanged: (_) {},
          ),
        ),
        settle: true,
      );
      final topSeek =
          tester.widget<CelesteSeekBar>(find.byType(CelesteSeekBar));
      expect(topSeek.edgeTrack, isTrue);
      final clip = tester.widgetList<ClipRRect>(find.byType(ClipRRect)).first;
      expect(clip.borderRadius, BorderRadius.circular(16));

      // 模拟鼠标悬停到 70% 位置：验证重绘无异常
      final mouse =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      final seekRect = tester.getRect(find.byType(CelesteSeekBar));
      await mouse.moveTo(
          Offset(seekRect.left + seekRect.width * 0.7, seekRect.center.dy));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 验证全部 4 种样式 + 声波倒影 + 空 peaks 渲染零异常
      for (final style in ['basic', 'thickCapsule', 'wave', 'waveform']) {
        await mount(
          tester,
          Center(
            child: SizedBox(
              width: 520,
              child: CelesteSeekBar(
                style: style,
                peaks: const [],
                progress: 0.35,
                height: 42,
                showReflection: true,
                activeColor: Colors.amber,
                inactiveColor: Colors.white24,
                onSeekRatioPreview: (_) {},
                onSeekRatioCommit: (_) {},
              ),
            ),
          ),
          settle: true,
        );
        expect(tester.takeException(), isNull, reason: '样式 $style 绘制不应报错');
      }
    });
  });

  group('正在播放页深度自定义与 7 套预设强差异化验收', () {
    test('7 套内置预设在分舱骨架、控制舱外壳、背景画布、主控造型与进度特性上明显区分', () {
      final byId = {for (final p in builtInThemePresets) p.id: p.profile};

      // Qobuz：磨砂控制舱卡片 + 居中排版 + 时间内联 + 圆角描边按钮
      expect(byId['studioFrosted']!.nowPlayingDeckStyle, 'frostedCard');
      expect(byId['studioFrosted']!.nowPlayingTextAlign, 'center');
      expect(byId['studioFrosted']!.nowPlayingTimeInline, isTrue);
      expect(byId['studioFrosted']!.mainControlButtonStyle, 'roundedOutline');

      // Symphi：纯黑画布 + 正宗上下双胶囊分舱容器 + 封面右上角音质角标
      expect(byId['deepSeaCapsule']!.nowPlayingBgStyle, 'pureBlack');
      expect(byId['deepSeaCapsule']!.nowPlayingDeckStyle, 'doubleCapsule');
      expect(byId['deepSeaCapsule']!.nowPlayingCoverOverlays,
          contains('qualityCorner'));

      // Spotie：顶部封面染色渐变 + 纯白高对比圆播放键
      expect(byId['emeraldContrast']!.nowPlayingBgStyle, 'topGradient');
      expect(byId['emeraldContrast']!.mainControlButtonStyle, 'whiteContrast');

      // Apple Music：高饱和真实封面模糊 + 3D 彩色长投影封面 + 超大极简无底框图标
      expect(byId['crimsonImmersive']!.nowPlayingBgStyle, 'coverBlur');
      expect(byId['crimsonImmersive']!.nowPlayingCoverStyle, 'floating3D');
      expect(byId['crimsonImmersive']!.mainControlButtonStyle, 'minimalFlat');

      // Stellar Material：默认 PC 宽屏三舱同屏 + M3 分块色卡 + 声波镜像倒影 + 宽药丸主控
      expect(byId['stellarWaveform']!.nowPlayingPaneLayout, 'threePaneStudio');
      expect(byId['stellarWaveform']!.nowPlayingDeckStyle, 'expressiveBlocks');
      expect(byId['stellarWaveform']!.nowPlayingSeekReflection, isTrue);
      expect(byId['stellarWaveform']!.mainControlButtonStyle, 'm3Expressive');

      // Samsung Music：单列竖向居中海报构图 + 中心聚光光晕 + 工具排在进度条上方
      expect(byId['ultraBlackHalo']!.nowPlayingPaneLayout, 'centeredStack');
      expect(byId['ultraBlackHalo']!.nowPlayingBgStyle, 'glow');
      expect(
        byId['ultraBlackHalo']!.nowPlayingBlockOrder.indexOf('bottomBar'),
        lessThan(
            byId['ultraBlackHalo']!.nowPlayingBlockOrder.indexOf('seekBar')),
      );

      // TIDAL：深邃封面取色纯底 + 1% 刀锋直角封面 + 10px 协调顶进度底栏圆角
      expect(byId['pureBlackHiFi']!.nowPlayingBgStyle, 'flatAccent');
      expect(byId['pureBlackHiFi']!.nowPlayingCoverRadius, 1);
      expect(byId['pureBlackHiFi']!.miniBarCornerRadius, 10);
    });

    testWidgets(
        '全部 7 套强差异化预设 + 镜像双舱 splitReversed + 黑胶唱盘 vinylRecord 在多尺寸窗口下零溢出',
        (tester) async {
      final c = UiProfileController.instance;
      final old = c.profile;
      addTearDown(() => c.profile = old);
      void noop() {}

      Widget buildOverlay() => NowPlayingOverlay(
            palette: SymfoniumPalette.fromProfile(c.profile, Brightness.dark),
            client: _Pack8Client(),
            playback: const LivePlaybackState(
              trackId: 't1',
              title: 'あたしの心臓あげる',
              artist: '黒木渚',
              album: '黒キ渚',
              positionSeconds: 64,
              durationSeconds: 306,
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
            onSeekSeconds: (_) {},
            onVolumeChanged: (_) {},
            onCycleOrder: (_) {},
          );

      for (final preset in builtInThemePresets) {
        c.profile = preset.profile;
        for (final size in const [Size(1400, 960), Size(960, 820)]) {
          await mount(tester, buildOverlay(), size: size);
          expect(tester.takeException(), isNull,
              reason: '预设 ${preset.name} 在 $size 下不应发生溢出或异常');
        }
      }

      // 额外验证镜像左控右封面 + 黑胶唱盘纹路 + 粗胶囊进度条 + 副文本公式行
      c.profile = UiProfile().copyWith({
        'nowPlayingPaneLayout': 'splitReversed',
        'nowPlayingCoverStyle': 'vinylRecord',
        'nowPlayingCoverOverlays': [
          'lyricsBtn',
          'qualityCorner',
          'favoriteCorner'
        ],
        'seekBarStyle': 'thickCapsule',
        'nowPlayingHiddenBlocks': <String>[],
      });
      await mount(tester, buildOverlay(), size: const Size(1360, 900));
      expect(tester.takeException(), isNull);

      // 验证自定义中心渲染全部新增控件无异常
      await mount(
        tester,
        InterfaceCustomizerPage(controller: c, embedded: true),
        settle: true,
      );
      await tester.tap(find.text('底栏与播放页'));
      await tester.pumpAndSettle();
      expect(find.text('控制区容器外壳'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
