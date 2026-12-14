import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/celeste_dialog.dart';
import 'package:celeste_ui/widgets/compact_search_field.dart';
import 'package:celeste_ui/widgets/profile_material.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

void main() {
  final controller = UiProfileController.instance;
  late UiProfile original;

  setUp(() {
    original = controller.profile;
  });
  tearDown(() {
    controller.profile = original;
  });

  void useMaterial(String mode) {
    controller.profile = UiProfile().copyWith({'surfaceMaterial': mode});
  }

  Future<void> mount(WidgetTester tester, Widget child,
      {Size size = const Size(1400, 960)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: Scaffold(body: child)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
  }

  group('ProfileMaterial BiliPai 光学模型', () {
    testWidgets('solid / frosted / liquidGlass 三种模式渲染无异常', (tester) async {
      for (final mode in ['solid', 'frosted', 'liquidGlass']) {
        useMaterial(mode);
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
        expect(find.text('玻璃面板'), findsOneWidget);
        expect(find.byType(BackdropFilter),
            mode == 'solid' ? findsNothing : findsOneWidget,
            reason: '模式 $mode 的 BackdropFilter 数量不符');
      }
    });

    testWidgets('elevated 悬浮阴影只在非 solid 模式生效', (tester) async {
      Finder shadowBoxes() => find.byWidgetPredicate((widget) {
            if (widget is! DecoratedBox) return false;
            final decoration = widget.decoration;
            return decoration is BoxDecoration &&
                (decoration.boxShadow?.isNotEmpty ?? false);
          });

      useMaterial('liquidGlass');
      await mount(
          tester,
          Center(
              child: SizedBox(
                  width: 300,
                  height: 100,
                  child: ProfileMaterial(
                      color: const Color(0xFF282B33),
                      elevated: true,
                      child: const SizedBox.expand()))));
      expect(shadowBoxes(), findsWidgets);
      expect(tester.takeException(), isNull);

      useMaterial('solid');
      await mount(
          tester,
          Center(
              child: SizedBox(
                  width: 300,
                  height: 100,
                  child: ProfileMaterial(
                      color: const Color(0xFF282B33),
                      elevated: true,
                      child: const SizedBox.expand()))));
      expect(shadowBoxes(), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('SymfoniumFloatingBar liquidGlass 悬浮透视', () {
    const pb = LivePlaybackState(
        isPlaying: true,
        title: '星光落在窗边',
        artist: 'Celeste',
        trackId: 't9',
        positionSeconds: 64,
        durationSeconds: 306,
        volume: 80);

    Widget bar(String layout,
            {VoidCallback? onPlay, VoidCallback? onQueue}) =>
        SymfoniumFloatingBar(
          layout: layout,
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          playback: pb,
          dynamicBarFill: null,
          dynamicBarAccent: const Color(0xFFD9C36A),
          onTogglePlay: onPlay ?? () {},
          onPrevious: () {},
          onNext: () {},
          onToggleFavorite: () {},
          onOpenQueue: onQueue ?? () {},
          onOpenNowPlaying: () {},
          onSeekSeconds: (_) {},
          onVolumeChanged: (_) {},
        );

    for (final layout in ['pcStandard', 'topProgress', 'symfoniumCompact']) {
      testWidgets('$layout 玻璃浮条渲染不溢出且点击回调正常', (tester) async {
        useMaterial('liquidGlass');
        var plays = 0;
        var queues = 0;
        await mount(
            tester,
            Align(
                alignment: Alignment.bottomCenter,
                child: bar(layout,
                    onPlay: () => plays++, onQueue: () => queues++)),
            size: const Size(1600, 900));
        expect(tester.takeException(), isNull, reason: '$layout 渲染异常');
        expect(find.byType(ProfileMaterial), findsWidgets,
            reason: '$layout 应使用统一玻璃材质');
        await tester.tap(find.byTooltip('暂停'));
        await tester.pumpAndSettle();
        expect(plays, 1, reason: '$layout 播放回调失效');
        await tester.tap(find.byTooltip('播放队列'));
        await tester.pumpAndSettle();
        expect(queues, 1, reason: '$layout 队列回调失效');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('全域材质覆盖', () {
    testWidgets('CompactSearchField liquidGlass 玻璃胶囊且输入正常', (tester) async {
      useMaterial('liquidGlass');
      String? changed;
      await mount(
          tester,
          Center(
              child: SizedBox(
                  width: 320,
                  child: CompactSearchField(
                      hint: '搜索歌曲', onChanged: (v) => changed = v))));
      expect(find.byType(ProfileMaterial), findsOneWidget);
      await tester.enterText(find.byType(TextField), '星光');
      expect(changed, '星光');
      expect(tester.takeException(), isNull);

      useMaterial('solid');
      await mount(
          tester,
          const Center(
              child: SizedBox(
                  width: 320, child: CompactSearchField(hint: '搜索歌曲'))));
      expect(find.byType(ProfileMaterial), findsNothing,
          reason: 'solid 模式必须保持原样纯净 Material 3');
      expect(tester.takeException(), isNull);
    });

    testWidgets('CelesteDialog liquidGlass 悬浮阴影且无死灰边框', (tester) async {
      useMaterial('liquidGlass');
      await mount(
          tester,
          const CelesteDialog(title: '玻璃对话框', content: Text('内容')));
      final material =
          tester.widget<ProfileMaterial>(find.byType(ProfileMaterial));
      expect(material.elevated, isTrue);
      expect(find.text('玻璃对话框'), findsOneWidget);
      expect(find.text('内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
