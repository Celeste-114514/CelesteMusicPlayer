import 'package:celeste_ui/pages/interface_customizer_page.dart';
import 'package:celeste_ui/pages/settings_subpages.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/pages/audio_settings_page.dart';
import 'package:celeste_ui/pages/home_page.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'audio_dsp_test.dart' show AudioDspClient;

Future<void> mount(WidgetTester tester, double width, [String? initial]) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SymfoniumSettingsPage(
              initialSubPage: initial,
              client: AudioDspClient(),
              palette: SymfoniumPalette.light,
              isDark: false,
              onToggleTheme: () {},
              homeConfig: HomeSectionConfig(),
              onHomeConfigChanged: () {},
              audioReadout: null,
              onRefreshAudioReadout: () {},
              trackCount: 0,
              albumCount: 0))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('desktop directory and live results switch detail',
      (tester) async {
    await mount(tester, 1280);
    expect(find.byType(InterfaceCustomizerPage), findsOneWidget);
    await tester.tap(find.text('播放与音频输出'));
    await tester.pumpAndSettle();
    expect(find.byType(AudioSettingsPage), findsOneWidget);
    for (final (query, item, page) in [
      ('热键', '全局热键', GeneralSystemSettingsPage),
      ('WASAPI', '输出设备与模式', AudioSettingsPage),
      ('WebDAV', '新建网络源', MediaSourcesPage),
      ('AMOLED', '主题、配色与材质', InterfaceCustomizerPage)
    ]) {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item).first);
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      expect(find.text('定位到「$item」'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      await tester.tap(find.byTooltip('关闭定位提示'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('narrow navigation returns to directory', (tester) async {
    await mount(tester, 640);
    await tester.tap(find.text('播放与音频输出'));
    await tester.pumpAndSettle();
    expect(find.byType(AudioSettingsPage), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('自定义与外观'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('external sources route at breakpoint', (tester) async {
    await mount(tester, 760, 'sources');
    expect(find.byType(MediaSourcesPage), findsOneWidget);
    expect(
        tester
            .widget<ListTile>(find.ancestor(
                of: find.text('媒体源与曲库').first, matching: find.byType(ListTile)))
            .selected,
        isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
