import 'package:celeste_ui/models/library_models.dart';
import 'package:celeste_ui/pages/now_playing_overlay.dart';
import 'package:celeste_ui/pages/queue_drawer.dart';
import 'package:celeste_ui/pages/search_settings_pages.dart';
import 'package:celeste_ui/theme/motion_system.dart';
import 'package:celeste_ui/theme/symfonium_theme.dart';
import 'package:celeste_ui/widgets/celeste_seek_bar.dart';
import 'package:celeste_ui/widgets/symfonium_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pack2_settings_artists_test.dart' show Pack2Client;

TrackItem _track(
  String id, {
  String title = '曲目',
  String artist = '艺术家',
  String album = '专辑',
  String albumArtist = '',
  int trackNumber = 0,
  int discNumber = 0,
  int year = 2026,
  String genre = '',
  bool isFavorite = false,
}) =>
    TrackItem.fromJson({
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'albumArtist': albumArtist,
      'duration': 180.0,
      'trackNumber': trackNumber,
      'discNumber': discNumber,
      'year': year,
      'genre': genre,
      'isFavorite': isFavorite,
    });

/// 队列假后台：真实分页（offset + pageSize）、remove / clear 原地改队列并递增修订号。
class _QueueClient extends Pack2Client {
  _QueueClient({this.pageSize = 200, int total = 250})
      : ids = List.generate(total, (i) => 'q$i');

  final int pageSize;
  final List<String> ids;
  int revision = 7;

  @override
  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    commands.add({'command': command, ...?extra});
    if (command != 'queue') return {'ok': true, 'data': <String, dynamic>{}};
    final op = extra?['operation'];
    if (op == 'remove') {
      ids.removeAt(extra!['index'] as int);
      revision++;
    } else if (op == 'clear') {
      ids.clear();
      revision++;
    }
    final offset = (extra?['offset'] as int?) ?? 0;
    final page = ids.skip(offset).take(pageSize).toList();
    return {
      'ok': true,
      'data': {
        'revision': revision,
        'total': ids.length,
        'offset': offset,
        'currentIndex': ids.isEmpty ? -1 : 0,
        'order': 'Sequential',
        'summary': {
          'totalSeconds': ids.length * 180.0,
          'remainingSeconds': ids.length * 180.0,
        },
        'tracks': [
          for (var i = 0; i < page.length; i++)
            {
              'id': page[i],
              'index': offset + i,
              'title': '歌曲 ${page[i]}',
              'artist': '队列艺术家',
              'album': '队列专辑',
              'duration': 180.0,
              'format': 'FLAC',
            }
        ],
      },
    };
  }
}

LivePlaybackState _playback({
  String order = 'Sequential',
  bool shuffle = false,
  bool repeat = false,
}) =>
    LivePlaybackState(
      trackId: 't1',
      title: '测试曲目',
      artist: '测试艺术家',
      album: '测试专辑',
      positionSeconds: 30,
      durationSeconds: 200,
      playbackOrder: order,
      shuffle: shuffle,
      repeat: repeat,
    );

Widget _overlay(LivePlaybackState playback,
        {ValueChanged<String>? onOrder, Pack2Client? client}) =>
    NowPlayingOverlay(
      palette: SymfoniumPalette.dark,
      client: client ?? Pack2Client(),
      playback: playback,
      dynamicFill: const Color(0xFF2B6F8C),
      dynamicAccent: const Color(0xFF6BA6C9),
      onClose: () {},
      onTogglePlay: () {},
      onPrevious: () {},
      onNext: () {},
      onToggleFavorite: () {},
      onOpenQueue: () {},
      onOpenAudioSettings: () {},
      onSeekSeconds: (_) {},
      onVolumeChanged: (_) {},
      onCycleOrder: onOrder ?? (_) {},
    );

Future<void> _mount(WidgetTester tester, Widget child,
    {Size size = const Size(1400, 960)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 240));
}

Future<void> _flush(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  group('任务 1：碟号 / 收藏解析与专辑真实分组', () {
    test('TrackItem 解析 discNumber / disc 别名与 isFavorite / favorite 别名', () {
      expect(_track('a', discNumber: 2).discNumber, 2);
      expect(TrackItem.fromJson({'id': 'b', 'disc': 3}).discNumber, 3);
      expect(TrackItem.fromJson({'id': 'c'}).discNumber, 0);
      expect(TrackItem.fromJson({'id': 'd', 'isFavorite': true}).isFavorite,
          isTrue);
      expect(
          TrackItem.fromJson({'id': 'e', 'favorite': true}).isFavorite, isTrue);
      expect(TrackItem.fromJson({'id': 'f'}).isFavorite, isFalse);
    });

    test('后台 albums 分组：同名不同艺术家不合并，保留真实 id / artist / year', () {
      final t1 = _track('t1', album: '同名专辑', albumArtist: '甲');
      final t2 = _track('t2', album: '同名专辑', albumArtist: '乙');
      final groups = buildAlbumGroups([t1, t2], backendAlbums: [
        {
          'id': 'al-1',
          'title': '同名专辑',
          'artist': '甲',
          'year': 2020,
          'trackIds': ['t1'],
        },
        {
          'id': 'al-2',
          'title': '同名专辑',
          'artist': '乙',
          'year': 2021,
          'trackIds': ['t2'],
        },
      ]);
      expect(groups.length, 2);
      expect(groups[0].id, 'al-1');
      expect(groups[0].artist, '甲');
      expect(groups[0].year, 2020);
      expect(groups[0].tracks.single.id, 't1');
      expect(groups[1].id, 'al-2');
      expect(groups[1].artist, '乙');
      expect(groups[1].tracks.single.id, 't2');
    });

    test('无后台 albums 时按 (album, canonicalArtist) 复合键回退分组', () {
      final t1 = _track('t1', album: '同名专辑', albumArtist: '甲');
      final t2 = _track('t2', album: '同名专辑', albumArtist: '乙');
      final t3 = _track('t3', album: '同名专辑', albumArtist: '甲');
      final groups = buildAlbumGroups([t1, t2, t3]);
      expect(groups.length, 2);
      final byArtist = {for (final g in groups) g.artist: g};
      expect(byArtist['甲']!.tracks.length, 2);
      expect(byArtist['乙']!.tracks.length, 1);
    });

    test('多碟专辑按 (discNumber, trackNumber, title) 排序，后台与回退一致', () {
      final d2t1 = _track('d2t1',
          title: '碟二第一首', album: '套装', albumArtist: '甲', discNumber: 2, trackNumber: 1);
      final d1t2 = _track('d1t2',
          title: '碟一第二首', album: '套装', albumArtist: '甲', discNumber: 1, trackNumber: 2);
      final d1t1 = _track('d1t1',
          title: '碟一第一首', album: '套装', albumArtist: '甲', discNumber: 1, trackNumber: 1);
      final shuffled = [d2t1, d1t2, d1t1];
      final expected = ['d1t1', 'd1t2', 'd2t1'];

      final fallback = buildAlbumGroups(shuffled);
      expect(fallback.single.tracks.map((t) => t.id).toList(), expected);

      final backend = buildAlbumGroups(shuffled, backendAlbums: [
        {
          'id': 'box',
          'title': '套装',
          'artist': '甲',
          'trackIds': ['d2t1', 'd1t2', 'd1t1'],
        },
      ]);
      expect(backend.single.tracks.map((t) => t.id).toList(), expected);
    });
  });

  group('任务 4：播放顺序以后台快照为唯一真值源', () {
    test('LivePlaybackState.fromSnapshot 解析 playbackOrder / shuffle / repeat',
        () {
      final random = LivePlaybackState.fromSnapshot({'playbackOrder': 'Random'});
      expect(random.playbackOrder, 'Random');
      expect(random.shuffle, isTrue);
      expect(random.repeat, isFalse);

      final trackLoop =
          LivePlaybackState.fromSnapshot({'playbackOrder': 'TrackLoop'});
      expect(trackLoop.repeat, isTrue);
      expect(trackLoop.shuffle, isFalse);

      final listLoop =
          LivePlaybackState.fromSnapshot({'playbackOrder': 'ListLoop'});
      expect(listLoop.repeat, isTrue);

      final trackOnce =
          LivePlaybackState.fromSnapshot({'playbackOrder': 'TrackOnce'});
      expect(trackOnce.playbackOrder, 'TrackOnce');
      expect(trackOnce.shuffle, isFalse);
      expect(trackOnce.repeat, isFalse);

      final explicit = LivePlaybackState.fromSnapshot(
          {'playbackOrder': 'Sequential', 'shuffle': true, 'repeat': true});
      expect(explicit.shuffle, isTrue);
      expect(explicit.repeat, isTrue);

      const defaults = LivePlaybackState();
      expect(defaults.playbackOrder, 'Sequential');
      expect(defaults.shuffle, isFalse);
      expect(defaults.repeat, isFalse);
    });

    testWidgets('TrackLoop 展示 repeat_one 图标，Random 高亮随机按钮', (tester) async {
      await _mount(
          tester,
          _overlay(_playback(order: 'TrackLoop', repeat: true)));
      expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);
      expect(find.byIcon(Icons.repeat_rounded), findsNothing);
      await _flush(tester);

      const accent = Color(0xFF6BA6C9);
      await _mount(tester, _overlay(_playback(order: 'Random', shuffle: true)));
      final randomIcons =
          tester.widgetList<Icon>(find.byIcon(Icons.shuffle_rounded));
      expect(randomIcons.any((icon) => icon.color == accent), isTrue);
      await _flush(tester);

      await _mount(tester, _overlay(_playback()));
      final sequentialIcons =
          tester.widgetList<Icon>(find.byIcon(Icons.shuffle_rounded));
      expect(sequentialIcons.every((icon) => icon.color != accent), isTrue);
      await _flush(tester);
    });

    testWidgets('随机 / 循环按钮发出真实枚举名并 Toast 准确中文模式名', (tester) async {
      final orders = <String>[];
      await _mount(tester, _overlay(_playback(), onOrder: orders.add));
      await tester.tap(find.byIcon(Icons.shuffle_rounded).first);
      await tester.pump(const Duration(milliseconds: 120));
      expect(orders, ['Random']);
      expect(find.text('已切换为随机播放'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.repeat_rounded).first);
      await tester.pump(const Duration(milliseconds: 120));
      expect(orders, ['Random', 'ListLoop']);
      expect(find.text('已切换为列表循环'), findsOneWidget);
      await _flush(tester);

      orders.clear();
      await _mount(
          tester, _overlay(_playback(order: 'TrackLoop', repeat: true),
              onOrder: orders.add));
      await tester.tap(find.byIcon(Icons.repeat_one_rounded).first);
      await tester.pump(const Duration(milliseconds: 120));
      expect(orders, ['TrackOnce']);
      expect(find.text('已切换为单曲播放'), findsOneWidget);
      await _flush(tester);

      orders.clear();
      await _mount(
          tester, _overlay(_playback(order: 'Random', shuffle: true),
              onOrder: orders.add));
      await tester.tap(find.byIcon(Icons.shuffle_rounded).first);
      await tester.pump(const Duration(milliseconds: 120));
      expect(orders, ['Sequential']);
      expect(find.text('已切换为顺序播放'), findsOneWidget);
      await _flush(tester);
    });
  });

  group('任务 5：亮色主题底栏高对比度', () {
    test('亮色 barFg 为深色，深色主题保持白色', () {
      expect(SymfoniumPalette.light.barFg.computeLuminance(), lessThan(0.3));
      expect(SymfoniumPalette.dark.barFg, Colors.white);
    });

    testWidgets('亮色底栏正常渲染：标题 / 副标题用 barFg，浅底播放键自动黑图标',
        (tester) async {
      const p = SymfoniumPalette.light;
      await _mount(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: SymfoniumFloatingBar(
            palette: p,
            client: Pack2Client(),
            playback: const LivePlaybackState(
              trackId: 't1',
              title: '亮色底栏曲目',
              artist: '测试艺术家',
              positionSeconds: 12,
              durationSeconds: 240,
              isPlaying: true,
            ),
            dynamicBarFill: null,
            dynamicBarAccent: Colors.white,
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
      );
      expect(tester.takeException(), isNull);
      final title = tester.widget<Text>(find.text('亮色底栏曲目'));
      expect(title.style?.color, p.barFg);
      final subtitle = tester.widget<Text>(find.text('测试艺术家'));
      expect(subtitle.style?.color, p.barFgMuted);
      final playIcon = tester.widget<AnimatedPlayPauseIcon>(
          find.byType(AnimatedPlayPauseIcon).first);
      expect(playIcon.color, Colors.black);
      await _flush(tester);
    });
  });

  group('任务 3：队列抽屉分页与移除 / 清空', () {
    testWidgets('total > 已显示时出现「加载更多」按钮，点击按 offset 追加合并',
        (tester) async {
      final client = _QueueClient(pageSize: 3, total: 250);
      await _mount(
        tester,
        Align(
          alignment: Alignment.centerRight,
          child: QueueDrawerPanel(
            palette: SymfoniumPalette.dark,
            client: client,
            currentTrackId: 'q0',
            onClose: () {},
          ),
        ),
      );
      expect(find.text('加载更多（已显示 3 / 共 250 首）'), findsOneWidget);
      await tester.tap(find.text('加载更多（已显示 3 / 共 250 首）'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
          client.commands.any((c) =>
              c['command'] == 'queue' &&
              c['operation'] == 'get' &&
              c['offset'] == 3),
          isTrue);
      expect(find.text('加载更多（已显示 6 / 共 250 首）'), findsOneWidget);
      expect(find.text('歌曲 q4'), findsOneWidget);
      await _flush(tester);
    });

    testWidgets('200 首首页 + 滚到底自动发 offset: 200 拉取下一页并合并到 250',
        (tester) async {
      final client = _QueueClient(pageSize: 200, total: 250);
      await _mount(
        tester,
        Align(
          alignment: Alignment.centerRight,
          child: QueueDrawerPanel(
            palette: SymfoniumPalette.dark,
            client: client,
            currentTrackId: 'q0',
            onClose: () {},
          ),
        ),
      );
      expect(find.textContaining('共 250 首'), findsWidgets);
      bool fetchedSecondPage() => client.commands.any((c) =>
          c['command'] == 'queue' &&
          c['operation'] == 'get' &&
          c['offset'] == 200);
      final listFinder = find.byType(ReorderableListView);
      for (var i = 0; i < 60 && !fetchedSecondPage(); i++) {
        await tester.drag(listFinder, const Offset(0, -1200));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(fetchedSecondPage(), isTrue,
          reason: '滚到底部应自动发送 offset: 200 的下一页请求');
      for (var i = 0; i < 30; i++) {
        await tester.drag(listFinder, const Offset(0, -1200));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(find.text('歌曲 q249'), findsOneWidget);
      expect(find.textContaining('加载更多'), findsNothing);
      await _flush(tester);
    });

    testWidgets('单行移除发 remove（revision/index/trackId），清空发 clear',
        (tester) async {
      final client = _QueueClient(pageSize: 200, total: 3);
      await _mount(
        tester,
        Align(
          alignment: Alignment.centerRight,
          child: QueueDrawerPanel(
            palette: SymfoniumPalette.dark,
            client: client,
            currentTrackId: 'q0',
            onClose: () {},
          ),
        ),
      );
      expect(find.text('歌曲 q0'), findsOneWidget);
      await tester.tap(find.byTooltip('从队列移除').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
          client.commands.any((c) =>
              c['command'] == 'queue' &&
              c['operation'] == 'remove' &&
              c['revision'] == 7 &&
              c['index'] == 0 &&
              c['trackId'] == 'q0'),
          isTrue);
      expect(find.text('歌曲 q0'), findsNothing);
      expect(find.text('歌曲 q1'), findsOneWidget);

      await tester.tap(find.byTooltip('清空队列'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
          client.commands.any((c) =>
              c['command'] == 'queue' &&
              c['operation'] == 'clear' &&
              c['revision'] == 8),
          isTrue);
      expect(find.text('当前队列为空'), findsOneWidget);
      await _flush(tester);
    });
  });

  group('任务 2：搜索页真实流派 / 收藏筛选', () {
    final t1 = _track('t1',
        title: '星光落下', artist: '甲', album: '星轨', albumArtist: '甲',
        isFavorite: true, genre: '摇滚');
    final t2 = _track('t2',
        title: '星光远去', artist: '乙', album: '星轨', albumArtist: '乙', genre: '爵士');
    final t3 = _track('t3',
        title: '夜航', artist: '甲', album: '夜航船', albumArtist: '甲',
        isFavorite: true, genre: '摇滚');
    final albums = buildAlbumGroups([t1, t2, t3]);
    final artists = [
      ArtistGroup(
          name: '甲', coverTrackId: 't1', albums: const [], tracks: [t1, t3]),
      ArtistGroup(
          name: '乙', coverTrackId: 't2', albums: const [], tracks: [t2]),
    ];
    final genres = [
      GenreGroup(
          name: '摇滚',
          coverTrackIds: const ['t1'],
          albums: const [],
          tracks: [t1, t3]),
      GenreGroup(
          name: '爵士',
          coverTrackIds: const ['t2'],
          albums: const [],
          tracks: [t2]),
    ];

    Widget searchPage({ValueChanged<GenreGroup>? onOpenGenre}) =>
        SymfoniumSearchPage(
          palette: SymfoniumPalette.dark,
          client: Pack2Client(),
          tracks: [t1, t2, t3],
          albums: albums,
          artists: artists,
          genres: genres,
          currentTrackId: 't1',
          onOpenAlbum: (_) {},
          onOpenArtist: (_) {},
          onOpenGenre: onOpenGenre,
          onPlayTrack: (_) {},
        );

    testWidgets('流派芯片真实过滤并可跳转流派详情，虚假「播放列表」芯片已移除',
        (tester) async {
      GenreGroup? opened;
      await _mount(tester, searchPage(onOpenGenre: (g) => opened = g));
      expect(find.text('播放列表'), findsNothing);
      await tester.enterText(find.byType(TextField), '摇滚');
      await tester.pump();
      await tester.tap(find.text('流派'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('流派 (1)'), findsOneWidget);
      expect(find.text('摇滚 · 2 首'), findsOneWidget);
      await tester.tap(find.text('摇滚 · 2 首'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(opened?.name, '摇滚');
      await _flush(tester);
    });

    testWidgets('仅喜爱开关真实过滤曲目 / 专辑 / 艺术家', (tester) async {
      await _mount(tester, searchPage());
      await tester.enterText(find.byType(TextField), '星光');
      await tester.pump();
      expect(find.text('星光落下'), findsOneWidget);
      expect(find.text('星光远去'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('星光落下'), findsOneWidget);
      expect(find.text('星光远去'), findsNothing);

      await tester.enterText(find.byType(TextField), '星轨');
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(AlbumCoverTile), matching: find.text('星轨')),
          findsOneWidget,
          reason: '乙的同名专辑无喜爱曲目，应被过滤，只剩甲的一组');

      await tester.enterText(find.byType(TextField), '乙');
      await tester.pump();
      expect(find.text('无结果'), findsOneWidget,
          reason: '乙无喜爱曲目，仅喜爱模式下曲目 / 专辑 / 艺术家全部过滤');
      await _flush(tester);
    });
  });

  group('任务 6：无真实音频信息不编造规格', () {
    testWidgets('audio 为空时不显示 Hi-Res / 无损，波形进度条降级为 basic',
        (tester) async {
      await _mount(tester, _overlay(_playback()));
      expect(find.text('Hi-Res'), findsNothing);
      expect(find.text('无损'), findsNothing);
      expect(find.textContaining('Hi-Res'), findsNothing);
      expect(find.textContaining('无损'), findsNothing);
      final seek =
          tester.widget<CelesteSeekBar>(find.byType(CelesteSeekBar).first);
      expect(seek.style, 'basic',
          reason: '默认 waveform 样式但无真实 peaks 时应降级为干净细线');
      await _flush(tester);
    });
  });
}
