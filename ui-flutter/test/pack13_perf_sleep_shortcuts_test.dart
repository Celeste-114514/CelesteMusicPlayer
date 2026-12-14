import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/theme/motion_system.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/celeste_seek_bar.dart';
import 'package:celeste_ui/widgets/profile_material.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

void main() {
  final controller = UiProfileController.instance;
  late UiProfile originalProfile;
  late double originalSpeedScale;

  setUp(() {
    originalProfile = controller.profile;
    originalSpeedScale = CelesteMotion.speedScale;
  });

  tearDown(() {
    controller.profile = originalProfile;
    CelesteMotion.speedScale = originalSpeedScale;
  });

  Future<void> mount(WidgetTester tester, Widget child,
      {Size size = const Size(1400, 960)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true), home: Scaffold(body: child)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
  }

  TrackItem buildTrack(int index) => TrackItem.fromJson({
        'id': 'p13-$index',
        'title': 'P13 曲目 $index',
        'artist': '测试艺术家',
        'album': '测试专辑',
        'duration': 180.0 + index % 60,
      });

  Widget buildOverlay({
    VoidCallback? onOpenSleepTimer,
    DateTime? sleepEndTime,
    bool sleepAfterCurrentTrack = false,
  }) {
    return NowPlayingOverlay(
      palette: SymfoniumPalette.dark,
      client: Pack2Client(),
      playback: const LivePlaybackState(
        trackId: 'p13-1',
        title: '星光落在窗边',
        artist: '测试艺术家',
        album: '测试专辑',
        positionSeconds: 30,
        durationSeconds: 200,
        volume: 70,
        isPlaying: true,
      ),
      dynamicFill: null,
      dynamicAccent: null,
      onClose: () {},
      onTogglePlay: () {},
      onPrevious: () {},
      onNext: () {},
      onToggleFavorite: () {},
      onOpenQueue: () {},
      onOpenAudioSettings: () {},
      onSeekSeconds: (_) {},
      onVolumeChanged: (_) {},
      onCycleOrder: (_) {},
      sleepEndTime: sleepEndTime,
      sleepAfterCurrentTrack: sleepAfterCurrentTrack,
      onOpenSleepTimer: onOpenSleepTimer,
    );
  }

  group('Pack 13 P1-2：重绘隔离与动效开关', () {
    testWidgets('CelesteSeekBar 包含 RepaintBoundary，减弱动态时零时长零异常',
        (tester) async {
      CelesteMotion.speedScale = 0.0;
      expect(CelesteMotion.reduced, isTrue);
      await mount(
        tester,
        Center(
          child: SizedBox(
            width: 520,
            child: CelesteSeekBar(
              style: 'waveform',
              peaks: const [],
              progress: 0.4,
              height: 42,
              activeColor: Colors.amber,
              inactiveColor: Colors.white24,
              onSeekRatioPreview: (_) {},
              onSeekRatioCommit: (_) {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
          find.descendant(
              of: find.byType(CelesteSeekBar),
              matching: find.byType(RepaintBoundary)),
          findsWidgets);
      final tween = tester.widget<TweenAnimationBuilder<double>>(
          find.descendant(
              of: find.byType(CelesteSeekBar),
              matching: find.byType(TweenAnimationBuilder<double>)));
      expect(tween.duration, Duration.zero);
    });

    testWidgets('ProfileMaterial 玻璃/磨砂模式包含 RepaintBoundary 与 BackdropFilter',
        (tester) async {
      for (final mode in ['liquidGlass', 'frosted']) {
        controller.profile = UiProfile().copyWith({'surfaceMaterial': mode});
        await mount(
            tester,
            Center(
                child: SizedBox(
                    width: 320,
                    height: 120,
                    child: ProfileMaterial(
                        color: const Color(0xFF282B33),
                        child: const Center(child: Text('玻璃面板'))))));
        expect(tester.takeException(), isNull, reason: '模式 $mode 渲染异常');
        expect(
            find.descendant(
                of: find.byType(ProfileMaterial),
                matching: find.byType(RepaintBoundary)),
            findsWidgets,
            reason: '模式 $mode 缺少 RepaintBoundary 重绘隔离');
        expect(
            find.descendant(
                of: find.byType(ProfileMaterial),
                matching: find.byType(BackdropFilter)),
            findsOneWidget,
            reason: '模式 $mode 缺少 BackdropFilter');
      }
    });
  });

  group('Pack 13 P2-2：曲库占位分类隐藏', () {
    testWidgets('LibraryHubPage 隐藏网络收音机/作曲家/音乐厂牌，保留核心入口', (tester) async {
      await mount(
          tester,
          LibraryHubPage(
              palette: SymfoniumPalette.dark, onSelectCategory: (_) {}));
      for (final label in ['网络收音机', '作曲家', '音乐厂牌']) {
        expect(find.text(label), findsNothing, reason: '$label 占位入口应被隐藏');
      }
      for (final label in [
        '专辑',
        '专辑艺术家',
        '曲目',
        '流派',
        '年份',
        '文件',
        '播放列表',
        '所有艺术家',
        '合辑'
      ]) {
        expect(find.text(label), findsOneWidget, reason: '$label 核心入口应保留');
      }
    });
  });

  group('Pack 13 P1-1：搜索页大列表懒加载', () {
    testWidgets(
        'SymfoniumSearchPage 用 CustomScrollView + SliverFixedExtentList 懒加载',
        (tester) async {
      final tracks = List.generate(3000, buildTrack);
      await mount(
          tester,
          SymfoniumSearchPage(
            palette: SymfoniumPalette.dark,
            client: Pack2Client(),
            tracks: tracks,
            albums: const [],
            artists: const [],
            genres: const [],
            currentTrackId: '',
            onOpenAlbum: (_) {},
            onOpenArtist: (_) {},
            onPlayTrack: (_) {},
          ));
      await tester.enterText(find.byType(TextField), 'P13');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(tester.takeException(), isNull, reason: '3000 首结果不应溢出或报错');
      expect(find.byType(CustomScrollView), findsOneWidget);
      final sliver = tester
          .widget<SliverFixedExtentList>(find.byType(SliverFixedExtentList));
      expect(sliver.itemExtent, 58);
      expect(find.text('曲目 (3000)'), findsOneWidget);
      expect(tester.widgetList(find.byType(ListTile)).length, lessThan(120),
          reason: '懒加载只应构建视口附近的少量曲目行');
    });
  });

  group('Pack 13 P2-1：睡眠定时接通', () {
    testWidgets('点击睡眠定时按钮触发 onOpenSleepTimer 回调，不再显示占位文案', (tester) async {
      controller.profile =
          UiProfile().copyWith({'nowPlayingCoverRotate': false});
      var opened = 0;
      await mount(tester, buildOverlay(onOpenSleepTimer: () => opened++));
      expect(find.textContaining('将在设置页接入'), findsNothing);
      await tester.tap(find.byTooltip('睡眠定时'));
      await tester.pump();
      expect(opened, 1);
    });

    testWidgets('睡眠定时激活时按钮高亮为强调色', (tester) async {
      controller.profile =
          UiProfile().copyWith({'nowPlayingCoverRotate': false});
      await mount(
          tester,
          buildOverlay(
              sleepEndTime: DateTime.now().add(const Duration(minutes: 30)),
              onOpenSleepTimer: () {}));
      expect(find.byTooltip('睡眠定时（已开启）'), findsOneWidget);
      final icon = tester.widget<Icon>(find.byIcon(Icons.bedtime_outlined));
      expect(icon.color, SymfoniumPalette.dark.accent);
    });

    testWidgets('未传回调时弹出内置轻量定时对话框并可设定', (tester) async {
      controller.profile =
          UiProfile().copyWith({'nowPlayingCoverRotate': false});
      await mount(tester, buildOverlay());
      await tester.tap(find.byTooltip('睡眠定时'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('15 分钟后暂停'), findsOneWidget);
      expect(find.text('90 分钟后暂停'), findsOneWidget);
      await tester.tap(find.text('15 分钟后暂停'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('睡眠定时：15 分钟后暂停'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
