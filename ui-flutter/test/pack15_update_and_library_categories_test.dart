import 'dart:async';

import 'package:celeste_ui/bridge/pipe_client.dart';
import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/models/ui_profile.dart';
import 'package:celeste_ui/pages/library_pages.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/update_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pack 15：完整更新链路面板 + 媒体库多维分类。
/// 仅在宿主运行 flutter test；沙箱内只做静态检查。
class UpdateClient extends CelestePipeClient {
  final commands = <Map<String, dynamic>>[];
  final eventController = StreamController<Map<String, dynamic>>.broadcast();
  Map<String, dynamic> wire;

  UpdateClient(this.wire);

  @override
  Stream<Map<String, dynamic>> get events => eventController.stream;

  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    commands.add({'command': command, ...?extra});
    if (command == 'settings' && extra?['operation'] == 'update') {
      return {'ok': true, 'data': wire};
    }
    return {'ok': true, 'data': <String, dynamic>{}};
  }

  bool sent(String action) => commands.any((v) =>
      v['command'] == 'settings' &&
      v['operation'] == 'update' &&
      v['action'] == action);
}

TrackItem buildTrack({
  String id = 't1',
  String codec = 'flac',
  int bits = 16,
  int sampleRate = 44100,
  int bitrate = 0,
  int rating = 0,
  int playCount = 0,
  String lastPlayedUtc = '',
  String sourceName = '',
  bool isFavorite = false,
}) =>
    TrackItem(
      id: id,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      albumArtist: '',
      duration: 180,
      trackNumber: 1,
      year: 2026,
      genre: '',
      filePath: r'C:\Music\song.flac',
      codec: codec,
      bits: bits,
      sampleRate: sampleRate,
      bitrate: bitrate,
      rating: rating,
      playCount: playCount,
      lastPlayedUtc: lastPlayedUtc,
      sourceName: sourceName,
      isFavorite: isFavorite,
    );

void main() {
  const p = SymfoniumPalette.dark;
  const about = {'version': '26.12.15', 'variant': 'sc'};

  Future<void> mount(WidgetTester tester, Widget child,
      {Size size = const Size(900, 1400), bool scrollable = true}) async {
    tester.view.resetPhysicalSize();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
            body: scrollable ? SingleChildScrollView(child: child) : child)));
    await tester.pumpAndSettle();
  }

  group('Pack 15 B：UpdatePanel 全状态渲染与交互', () {
    testWidgets('up-to-date 态显示当前版本与检查更新按钮', (tester) async {
      final c = UpdateClient({
        'stage': 'idle',
        'current': '26.12.15',
        'checkedAt': '12:00:00',
        'architecture': 'x64',
      });
      await mount(
          tester,
          UpdatePanel(
              client: c, palette: p, about: about, initialStatus: c.wire));
      expect(find.text('当前已是最新版本'), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('v26.12.15'), findsOneWidget);
      expect(find.text('自包含版'), findsOneWidget);
      expect(find.text('x64'), findsOneWidget);
      expect(find.text('上次检查 12:00:00'), findsOneWidget);
      expect(c.sent('status'), isTrue, reason: 'initState 应同步一次后台状态');
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      expect(c.sent('check'), isTrue);
    });

    testWidgets('available 态显示新版本、更新说明与已验证标签，下载走 async', (tester) async {
      final c = UpdateClient({
        'stage': 'available',
        'current': '26.12.15',
        'latest': 'v26.12.16',
        'hasUpdate': true,
        'canDownload': true,
        'checksum': 'verified',
        'packageKind': '自包含版',
        'releaseNotes': '修复播放问题并提升音质。',
      });
      await mount(
          tester,
          UpdatePanel(
              client: c, palette: p, about: about, initialStatus: c.wire));
      expect(find.text('发现新版本 v26.12.16'), findsOneWidget);
      expect(find.text('修复播放问题并提升音质。'), findsOneWidget);
      expect(find.text('官方 SHA-256 已验证'), findsOneWidget);
      await tester.tap(find.text('下载更新'));
      await tester.pumpAndSettle();
      expect(
          c.commands.any((v) =>
              v['command'] == 'settings' &&
              v['operation'] == 'update' &&
              v['action'] == 'download' &&
              v['async'] == true),
          isTrue);
    });

    testWidgets('downloading 态实时显示进度百分比与取消下载', (tester) async {
      final c = UpdateClient({
        'stage': 'downloading',
        'latest': 'v26.12.16',
        'bytesReceived': 18000000,
        'bytesTotal': 64000000,
      });
      await mount(
          tester,
          UpdatePanel(
              client: c, palette: p, about: about, initialStatus: c.wire));
      expect(find.textContaining('28%'), findsOneWidget);
      expect(find.text('取消下载'), findsOneWidget);
      c.eventController.add({
        'kind': 'celeste.event',
        'event': 'update.status',
        'data': {
          'stage': 'downloading',
          'latest': 'v26.12.16',
          'bytesReceived': 32000000,
          'bytesTotal': 64000000,
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.textContaining('50%'), findsOneWidget, reason: '管道事件应实时刷新进度');
      await tester.tap(find.text('取消下载'));
      await tester.pump();
      expect(c.sent('cancel'), isTrue);
    });

    testWidgets('ready 态显示立即重启并安装与放弃安装包', (tester) async {
      final c = UpdateClient({
        'stage': 'ready',
        'latest': 'v26.12.16',
        'canInstallNow': true,
      });
      await mount(
          tester,
          UpdatePanel(
              client: c, palette: p, about: about, initialStatus: c.wire));
      expect(find.textContaining('已下载并校验通过'), findsOneWidget);
      expect(find.text('立即重启并安装'), findsOneWidget);
      expect(find.text('放弃安装包'), findsOneWidget);
      await tester.tap(find.text('放弃安装包'));
      await tester.pumpAndSettle();
      expect(c.sent('discard'), isTrue);
      await tester.tap(find.text('立即重启并安装'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重启并安装'));
      await tester.pumpAndSettle();
      expect(c.sent('install'), isTrue);
    });

    testWidgets('failed 态显示错误原因与上次发现的新版本', (tester) async {
      final c = UpdateClient({
        'stage': 'failed',
        'error': '网络中断或下载地址失效。',
        'stale': true,
        'lastKnownTag': 'v26.12.16',
      });
      await mount(
          tester,
          UpdatePanel(
              client: c, palette: p, about: about, initialStatus: c.wire));
      expect(find.text('网络中断或下载地址失效。'), findsOneWidget);
      expect(find.text('上次发现新版本 v26.12.16'), findsOneWidget);
      expect(find.text('重新检查'), findsOneWidget);
      expect(find.text('前往发布页'), findsOneWidget);
    });

    testWidgets('自动检查更新开关绑定 UiProfile 并持久化', (tester) async {
      final controller = UiProfileController.instance;
      final old = controller.profile;
      addTearDown(() => controller.profile = old);
      final c = UpdateClient({'stage': 'idle', 'current': '26.12.15'});
      await mount(
          tester,
          UpdatePanel(
              client: c, palette: p, about: about, initialStatus: c.wire));
      expect(controller.profile.autoCheckUpdates, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(controller.profile.autoCheckUpdates, isFalse);
    });
  });

  group('Pack 15 B：UiProfile.autoCheckUpdates 持久化', () {
    test('默认 true，copyWith / toJson / fromJson 正确保留', () {
      final profile = UiProfile();
      expect(profile.autoCheckUpdates, isTrue);
      expect(profile.toJson()['autoCheckUpdates'], isTrue);
      final off = profile.copyWith({'autoCheckUpdates': false});
      expect(off.autoCheckUpdates, isFalse);
      expect(off.toJson()['autoCheckUpdates'], isFalse);
      final restored = UiProfile.fromJson(off.toJson());
      expect(restored.autoCheckUpdates, isFalse);
      expect(UiProfile.fromJson(const {}).autoCheckUpdates, isTrue);
    });
  });

  group('Pack 15 C：TrackItem 新字段与 HiFi 分类', () {
    test('fromJson 解析 rating / playCount / lastPlayedUtc / sourceName', () {
      final t = TrackItem.fromJson({
        'id': 'x1',
        'title': 'Song',
        'rating': 5,
        'playCount': 12,
        'lastPlayedUtc': '2026-12-15T08:00:00.0000000Z',
        'sourceName': 'WebDAV 曲库',
      });
      expect(t.rating, 5);
      expect(t.playCount, 12);
      expect(t.lastPlayedUtc, '2026-12-15T08:00:00.0000000Z');
      expect(t.sourceName, 'WebDAV 曲库');
      final plain = buildTrack();
      expect(plain.rating, 0);
      expect(plain.playCount, 0);
      expect(plain.lastPlayedUtc, '');
      expect(plain.sourceName, '');
    });

    test('DSD / Hi-Res FLAC / CD FLAC / MP3 分类精确', () {
      final dsd = buildTrack(codec: 'dsf', bits: 1, sampleRate: 2822400);
      expect(dsd.isDsd, isTrue);
      expect(dsd.isLossless, isTrue);
      expect(dsd.isHiRes, isTrue);
      expect(dsd.qualityTier, 'DSD 母带');
      expect(dsd.sampleRateLabel, 'DSD');

      final hiRes = buildTrack(codec: 'flac', bits: 24, sampleRate: 96000);
      expect(hiRes.isDsd, isFalse);
      expect(hiRes.isLossless, isTrue);
      expect(hiRes.isHiRes, isTrue);
      expect(hiRes.qualityTier, 'Hi-Res 无损');
      expect(hiRes.sampleRateLabel, '96 kHz');

      final cd = buildTrack(codec: 'flac', bits: 16, sampleRate: 44100);
      expect(cd.isLossless, isTrue);
      expect(cd.isHiRes, isFalse);
      expect(cd.qualityTier, 'CD 无损');
      expect(cd.sampleRateLabel, '44.1 kHz');

      final mp3 =
          buildTrack(codec: 'mp3', bits: 0, sampleRate: 44100, bitrate: 320);
      expect(mp3.isDsd, isFalse);
      expect(mp3.isLossless, isFalse);
      expect(mp3.isHiRes, isFalse);
      expect(mp3.qualityTier, '有损音频');
      expect(mp3.sampleRateLabel, '44.1 kHz');
    });
  });

  group('Pack 15 C：LibraryHubPage 19 分类渲染与回调', () {
    testWidgets('三大分区与新分类卡片齐全，数量角标真实，回调正确', (tester) async {
      LibraryCategory? selected;
      await mount(
          tester,
          LibraryHubPage(
              palette: p,
              onSelectCategory: (cat) => selected = cat,
              counts: const {
                LibraryCategory.albums: 42,
                LibraryCategory.tracks: 128,
                LibraryCategory.favorites: 12,
                LibraryCategory.formats: 4,
              }),
          size: const Size(1200, 2000),
          scrollable: false);
      for (final section in ['核心曲库', '精选与习惯', 'HiFi 与维度']) {
        expect(find.text(section), findsOneWidget);
      }
      for (final label in [
        '专辑',
        '专辑艺术家',
        '所有艺术家',
        '曲目',
        '流派',
        '播放列表',
        '文件',
        '我喜欢的',
        '最近播放',
        '最多播放',
        '高分评分',
        '从未播放',
        'Hi-Res / 无损',
        '音频格式',
        '采样率',
        '年份',
        '年代',
        '合辑',
        '媒体来源',
      ]) {
        expect(find.text(label), findsOneWidget, reason: '$label 分类应展示');
      }
      expect(find.text('42 张'), findsOneWidget);
      expect(find.text('128 首'), findsOneWidget);
      expect(find.text('12 首'), findsOneWidget);
      expect(find.text('4 类'), findsOneWidget);
      await tester.tap(find.text('我喜欢的'));
      expect(selected, LibraryCategory.favorites);
      await tester.tap(find.text('年代'));
      expect(selected, LibraryCategory.decades);
      await tester.tap(find.text('媒体来源'));
      expect(selected, LibraryCategory.sources);
    });

    testWidgets('无 counts 时不显示数量角标', (tester) async {
      await mount(tester, LibraryHubPage(palette: p, onSelectCategory: (_) {}),
          size: const Size(1200, 2000), scrollable: false);
      expect(find.textContaining(' 首'), findsNothing);
      expect(find.textContaining(' 张'), findsNothing);
      expect(find.textContaining(' 类'), findsNothing);
    });
  });
}
