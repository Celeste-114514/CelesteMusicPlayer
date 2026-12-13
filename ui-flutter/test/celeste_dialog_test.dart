import 'package:celeste_ui/pages/settings_subpages.dart';
import 'pack2_settings_artists_test.dart' show Pack2Client;
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/playlists_page.dart';
import 'package:celeste_ui/widgets/artwork_generator.dart';
import 'package:celeste_ui/widgets/celeste_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'folders_playlists_test.dart' as fixture;

void main() {
  Future<void> open(WidgetTester t, void Function(BuildContext) show) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    onPressed: () => show(c), child: const Text('打开'))))));
    await tap(t, '打开');
  }

  testWidgets('wide desktop caps the dialog and close dismisses it', (t) async {
    await t.binding.setSurfaceSize(const Size(2560, 1440));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await open(
        t, (c) => showCelesteInfoDialog(c, title: '详情', text: '内容\n' * 200));
    expect(find.text('详情'), findsOneWidget);
    expect(t.getSize(find.byType(ProfileMaterial)).width, 460);
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.pumpAndSettle();
    expect(find.byType(CelesteDialog), findsNothing);
  });
  testWidgets('destructive action uses error color and returns true',
      (t) async {
    bool? result;
    await open(t, (c) async {
      result = await showCelesteConfirmDialog(c,
          title: '确认', message: '移除记录', destructive: true, confirmLabel: '删除');
    });
    final button = find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).style!.backgroundColor!.resolve({}),
        Theme.of(t.element(button)).colorScheme.error);
    await tap(t, '删除');
    expect(result, true);
  });
  testWidgets('input validates, submits on enter and cancels', (t) async {
    String? result;
    await open(t, (c) async {
      result = await showCelesteInputDialog(c, title: '名称', initialValue: '原名');
    });
    expect(find.text('原名'), findsOneWidget);
    await t.enterText(find.byType(TextField), ' ');
    await tap(t, '保存');
    expect(find.text('内容不能为空'), findsOneWidget);
    await t.enterText(find.byType(TextField), ' 新名 ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(result, '新名');
    await tap(t, '打开');
    await tap(t, '取消');
    expect(result, isNull);
  });
  testWidgets('avatar switches sources and only saves on apply', (t) async {
    final controller = _MemoryProfile();
    addTearDown(controller.dispose);
    await open(
        t,
        (c) => showArtworkEditorDialog(c,
            artworkId: 'artist:test', title: 'test', controller: controller));
    for (final label in ['本地图片', '网络链接', '生成封面', '唱片叠层']) {
      await t.ensureVisible(find.text(label));
      await tap(t, label);
      expect(t.takeException(), isNull);
    }
    expect(controller.profile.artworkOverrides, isEmpty);
    await tap(t, '保存应用');
    expect(controller.profile.artworkOverrides['artist:test']['style'],
        'vinylFan');
  });
  testWidgets('local media removal waits for explicit confirmation', (t) async {
    final client = Pack2Client();
    await t.pumpWidget(fixture.host(MediaSourcesPage(
        palette: fixture.palette, client: client, onBack: () {})));
    await t.pumpAndSettle();
    for (final action in ['取消', '删除']) {
      await t.tap(find.byTooltip('删除媒体源'));
      await t.pumpAndSettle();
      expect(find.byType(CelesteDialog), findsOneWidget);
      expect(client.commands.where((c) => c['action'] == 'remove'), isEmpty);
      await tap(t, action);
    }
    expect(client.commands.where((c) => c['action'] == 'remove'), hasLength(1));
  });
  testWidgets('playlist create and delete use shared dialog', (t) async {
    final client = fixture.BrowseClient();
    await t.pumpWidget(fixture.host(PlaylistsHubPage(
        palette: fixture.palette,
        client: client,
        tracks: [fixture.song],
        onBack: () {})));
    await t.pumpAndSettle();
    await tap(t, '新建歌单');
    expect(find.byType(CelesteDialog), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Morning');
    await tap(t, '保存');
    await tap(t, 'Morning');
    await t.tap(find.byTooltip('删除歌单'));
    await t.pumpAndSettle();
    expect(find.byType(CelesteDialog), findsOneWidget);
    expect(client.playlists.containsKey('Morning'), true);
    await tap(t, '删除');
    expect(client.playlists.containsKey('Morning'), false);
  });
}

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

class _MemoryProfile extends UiProfileController {
  @override
  void update(UiProfile value) {
    profile = value;
    notifyListeners();
  }
}
