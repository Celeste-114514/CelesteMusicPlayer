import 'settings_subpages.dart';
import 'audio_settings_page.dart';
import 'dsp_page.dart';
import '../widgets/track_context_menu.dart';
import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/symfonium_widgets.dart';
import 'home_page.dart';

/// 严格还原 Symfonium 搜索页（顶部圆角搜索栏 + 多选 FilterChips + 仅喜爱的项目开关）。
class SymfoniumSearchPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final List<TrackItem> tracks;
  final List<AlbumGroup> albums;
  final List<ArtistGroup> artists;
  final List<GenreGroup> genres;
  final String currentTrackId;
  final ValueChanged<AlbumGroup> onOpenAlbum;
  final ValueChanged<ArtistGroup> onOpenArtist;
  final ValueChanged<TrackItem> onPlayTrack;

  const SymfoniumSearchPage({
    super.key,
    required this.palette,
    required this.client,
    required this.tracks,
    required this.albums,
    required this.artists,
    required this.genres,
    required this.currentTrackId,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onPlayTrack,
  });

  @override
  State<SymfoniumSearchPage> createState() => _SymfoniumSearchPageState();
}

class _SymfoniumSearchPageState extends State<SymfoniumSearchPage> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';
  bool _favoritesOnly = false;
  final Set<String> _filters = {'albumArtists', 'albums', 'tracks'};

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleFilter(String key) {
    setState(() {
      if (key == 'all') {
        if (_filters.length >= 6) {
          _filters
            ..clear()
            ..addAll(['albumArtists', 'albums', 'tracks']);
        } else {
          _filters.addAll([
            'albumArtists',
            'albums',
            'tracks',
            'allArtists',
            'genres',
            'playlists'
          ]);
        }
        return;
      }
      if (_filters.contains(key)) {
        if (_filters.length > 1) _filters.remove(key);
      } else {
        _filters.add(key);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final q = _query.trim().toLowerCase();

    final matchedArtists = q.isEmpty ||
            (!_filters.contains('albumArtists') &&
                !_filters.contains('allArtists'))
        ? const <ArtistGroup>[]
        : widget.artists
            .where((a) => a.name.toLowerCase().contains(q))
            .take(20)
            .toList();

    final matchedAlbums = q.isEmpty || !_filters.contains('albums')
        ? const <AlbumGroup>[]
        : widget.albums
            .where((a) =>
                a.name.toLowerCase().contains(q) ||
                a.artist.toLowerCase().contains(q))
            .take(24)
            .toList();

    final matchedTracks = q.isEmpty || !_filters.contains('tracks')
        ? const <TrackItem>[]
        : widget.tracks
            .where((t) {
              if (_favoritesOnly && !t.isFavorite) return false;
              return t.title.toLowerCase().contains(q) ||
                  t.artist.toLowerCase().contains(q) ||
                  t.album.toLowerCase().contains(q);
            })
            .take(80)
            .toList();

    final hasResults = matchedArtists.isNotEmpty ||
        matchedAlbums.isNotEmpty ||
        matchedTracks.isNotEmpty;

    return Column(
      children: [
        // 顶部深色筛选面板区（与真机图 6 一致）
        Container(
          color: p.rail.withValues(alpha: 0.7),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(color: p.onBg, fontSize: 14),
                decoration: InputDecoration(
                  hintText: '搜索一下',
                  hintStyle: TextStyle(color: p.muted, fontSize: 14),
                  filled: true,
                  fillColor: p.surfaceHigh,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _controller.clear();
                            setState(() => _query = '');
                          },
                          icon: Icon(Icons.close_rounded,
                              color: p.muted, size: 18),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _chip(
                      p, 'all', '全部', Icons.apps_rounded, _filters.length >= 6),
                  _chip(p, 'albumArtists', '专辑艺术家', Icons.groups_outlined,
                      _filters.contains('albumArtists')),
                  _chip(p, 'albums', '专辑', Icons.album_outlined,
                      _filters.contains('albums')),
                  _chip(p, 'tracks', '曲目', Icons.music_note_rounded,
                      _filters.contains('tracks')),
                  _chip(p, 'allArtists', '所有艺术家', Icons.people_outline_rounded,
                      _filters.contains('allArtists')),
                  _chip(p, 'genres', '流派', Icons.style_outlined,
                      _filters.contains('genres')),
                  _chip(p, 'playlists', '播放列表', Icons.queue_music_rounded,
                      _filters.contains('playlists')),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    height: 30,
                    child: FittedBox(
                      child: Switch(
                        value: _favoritesOnly,
                        onChanged: (v) => setState(() => _favoritesOnly = v),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('仅喜爱的项目',
                      style: TextStyle(
                          color: p.onBg.withValues(alpha: 0.88), fontSize: 13)),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: !hasResults
              ? Align(
                  alignment: const Alignment(0, -0.78),
                  child: Text('无结果',
                      style: TextStyle(color: p.muted, fontSize: 13.5)),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  children: [
                    if (matchedArtists.isNotEmpty) ...[
                      Text('艺术家 (${matchedArtists.length})',
                          style: TextStyle(
                              color: p.accent,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 120,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: matchedArtists.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 14),
                          itemBuilder: (_, i) {
                            final a = matchedArtists[i];
                            return GestureDetector(
                              onTap: () => widget.onOpenArtist(a),
                              child: SizedBox(
                                width: 88,
                                child: Column(
                                  children: [
                                    CoverImage(
                                      client: widget.client,
                                      trackId: a.coverTrackId,
                                      size: 82,
                                      circle: true,
                                      palette: p,
                                      fallbackIcon:
                                          Icons.person_outline_rounded,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      a.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: p.onBg, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (matchedAlbums.isNotEmpty) ...[
                      Text('专辑 (${matchedAlbums.length})',
                          style: TextStyle(
                              color: p.accent,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 174,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: matchedAlbums.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (_, i) {
                            final al = matchedAlbums[i];
                            return SizedBox(
                              width: 128,
                              child: AlbumCoverTile(
                                album: al,
                                client: widget.client,
                                palette: p,
                                onOpen: () => widget.onOpenAlbum(al),
                                onPlay: () => widget.onOpenAlbum(al),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (matchedTracks.isNotEmpty) ...[
                      Text('曲目 (${matchedTracks.length})',
                          style: TextStyle(
                              color: p.accent,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      ...matchedTracks.map((t) {
                        final active = t.id == widget.currentTrackId;
                        return TrackMenuRegion(
                            track: t,
                            client: widget.client,
                            palette: p,
                            child: ListTile(
                              dense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              leading: CoverImage(
                                  client: widget.client,
                                  trackId: t.id,
                                  size: 40,
                                  radius: 6,
                                  palette: p),
                              title: Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: active ? p.accent : p.onBg,
                                    fontSize: 13.5),
                              ),
                              subtitle: Text(
                                '${t.artist} · ${t.album}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.muted, fontSize: 12),
                              ),
                              trailing: Text(fmtDuration(t.duration),
                                  style:
                                      TextStyle(color: p.muted, fontSize: 12)),
                              onTap: () => widget.onPlayTrack(t),
                            ));
                      }),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _chip(SymfoniumPalette p, String key, String label, IconData icon,
      bool selected) {
    return TactilePress(
      onTap: () => _toggleFilter(key),
      pressedScale: 0.94,
      child: AnimatedContainer(
        duration: CelesteMotion.fast,
        curve: CelesteMotion.standardCurve,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? p.tonal.withValues(alpha: 0.72)
              : p.surfaceHigh.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? p.accent.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected && key != 'all' ? Icons.check_rounded : icon,
              size: 14,
              color: selected ? p.tonalText : p.accent,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? p.tonalText : p.onBg.withValues(alpha: 0.82),
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 严格还原 Symfonium 分组圆角卡片设置页（图 5）+ 真实可用的「界面」和「播放」二级设置页。
class SymfoniumSettingsPage extends StatefulWidget {
  final SymfoniumPalette palette;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final HomeSectionConfig homeConfig;
  final VoidCallback onHomeConfigChanged;
  final Map<String, dynamic>? audioReadout;
  final VoidCallback onRefreshAudioReadout;
  final int trackCount;
  final int albumCount;
  final String? initialSubPage;
  final CelestePipeClient? client;

  const SymfoniumSettingsPage({
    super.key,
    required this.palette,
    required this.isDark,
    required this.onToggleTheme,
    required this.homeConfig,
    required this.onHomeConfigChanged,
    required this.audioReadout,
    required this.onRefreshAudioReadout,
    required this.trackCount,
    required this.albumCount,
    this.initialSubPage,
    this.client,
  });

  @override
  State<SymfoniumSettingsPage> createState() => _SymfoniumSettingsPageState();
}

class _SymfoniumSettingsPageState extends State<SymfoniumSettingsPage> {
  String? _subPage;

  @override
  void initState() {
    super.initState();
    _subPage = widget.initialSubPage;
  }

  @override
  void didUpdateWidget(covariant SymfoniumSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSubPage != oldWidget.initialSubPage &&
        widget.initialSubPage != null) {
      _subPage = widget.initialSubPage;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final Widget page = switch (_subPage) {
      'lyrics' ||
      'sources' ||
      'cache' ||
      'dsp' when widget.client == null =>
        Column(children: [
          SymfoniumSubHeader(
              palette: p,
              title: '设置',
              icon: Icons.settings_outlined,
              onBack: () => setState(() => _subPage = null)),
          const Material(child: ListTile(title: Text('后台尚未连接，请连接后重试'))),
        ]),
      'interface' => KeyedSubtree(
          key: const ValueKey('settings_interface'),
          child: _buildInterfaceSubPage(p)),
      'playback' => KeyedSubtree(
          key: const ValueKey('settings_playback'),
          child: widget.client == null
              ? _buildPlaybackSubPage(p)
              : AudioSettingsPage(
                  client: widget.client!,
                  palette: p,
                  onBack: () => setState(() => _subPage = null),
                  onOpenDsp: () => setState(() => _subPage = 'dsp'))),
      'dsp' => DspPage(
          client: widget.client!,
          palette: p,
          onBack: () => setState(() => _subPage = null)),
      'lyrics' => LyricsSettingsPage(
          client: widget.client!,
          palette: p,
          onBack: () => setState(() => _subPage = null)),
      'sources' => MediaSourcesPage(
          client: widget.client!,
          palette: p,
          onBack: () => setState(() => _subPage = null)),
      'cache' => CacheSystemSettingsPage(
          client: widget.client!,
          palette: p,
          onBack: () => setState(() => _subPage = null)),
      'about' || 'advanced' => widget.client == null
          ? _buildAboutSubPage(p)
          : AdvancedAboutPage(
              client: widget.client!,
              palette: p,
              onBack: () => setState(() => _subPage = null)),
      _ => KeyedSubtree(
          key: const ValueKey('settings_root'), child: _buildSettingsRoot(p)),
    };

    return CelestePageSwitcher(
      kind: _subPage == null ? PageTransitionKind.pop : PageTransitionKind.push,
      child: page,
    );
  }

  Widget _buildSettingsRoot(SymfoniumPalette p) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
      children: [
        Row(
          children: [
            Text('Celeste',
                style: TextStyle(
                    color: p.onBg, fontSize: 18, fontWeight: FontWeight.w600)),
            const Spacer(),
            IconButton(
              tooltip: '关于',
              onPressed: () => setState(() => _subPage = 'about'),
              icon: Icon(Icons.help_outline_rounded, color: p.muted, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _groupTitle(p, '设置'),
        _groupedCard(p, [
          _SettingRowData(Icons.touch_app_outlined, '界面', '深浅主题与主页 7 大区块编排',
              () => setState(() => _subPage = 'interface')),
          _SettingRowData(Icons.radio_outlined, '播放', '原生音频引擎与输出链路状态', () {
            widget.onRefreshAudioReadout();
            setState(() => _subPage = 'playback');
          }),
          _SettingRowData(Icons.graphic_eq, 'DSP 与参数 EQ', '12 项模块、听音方案与参数均衡器',
              () => setState(() => _subPage = 'dsp')),
          _SettingRowData(Icons.arrow_circle_down_outlined, '离线、缓存和下载',
              '缓存、在线服务与 Windows 集成', () => setState(() => _subPage = 'cache')),
          _SettingRowData(Icons.tune_rounded, '高级', '恢复默认、诊断与版本更新',
              () => setState(() => _subPage = 'advanced')),
        ]),
        const SizedBox(height: 18),
        _groupedCard(p, [
          _SettingRowData(Icons.lyrics_outlined, '歌词与封面', '歌词、桌面歌词与封面获取',
              () => setState(() => _subPage = 'lyrics'))
        ]),
        _groupTitle(p, '杂项'),
        _groupedCard(p, [
          _SettingRowData(
              Icons.devices_outlined,
              '管理媒体源',
              '本地音乐库（${widget.trackCount} 首曲目 / ${widget.albumCount} 张专辑）',
              () => setState(() => _subPage = 'sources')),
          _SettingRowData(Icons.sync_rounded, '同步管理器', '实时监听 C# 后台曲库索引',
              () => setState(() => _subPage = 'sources')),
          _SettingRowData(Icons.history_rounded, '备份与还原', '偏好导入、导出与恢复默认',
              () => setState(() => _subPage = 'advanced')),
        ]),
        const SizedBox(height: 18),
        _groupTitle(p, '关于'),
        _groupedCard(p, [
          _SettingRowData(
              Icons.article_outlined,
              '更新日志',
              'Flutter Windows 原生界面 + C# 命名管道桥接',
              () => setState(() => _subPage = 'about')),
          _SettingRowData(
              Icons.info_outline_rounded,
              '关于',
              'Celeste Music Player (Symfonium M3)',
              () => setState(() => _subPage = 'about')),
        ]),
      ],
    );
  }

  Widget _buildInterfaceSubPage(SymfoniumPalette p) {
    final c = widget.homeConfig;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 18, 24),
      children: [
        SymfoniumSubHeader(
          palette: p,
          title: '界面与主页自定义',
          onBack: () => setState(() => _subPage = null),
        ),
        _groupTitle(p, '外观与动效'),
        _cardContainer(
          p,
          Column(
            children: [
              SwitchListTile(
                title: Text('深色主题（Symfonium Dark）',
                    style: TextStyle(color: p.onBg, fontSize: 14)),
                subtitle: Text('切换 Material 3 深色 / 浅色模式',
                    style: TextStyle(color: p.muted, fontSize: 12)),
                value: widget.isDark,
                onChanged: (_) => widget.onToggleTheme(),
              ),
              _divider(p),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('全局动效速度',
                              style: TextStyle(color: p.onBg, fontSize: 14)),
                          const SizedBox(height: 2),
                          Text('控制页面转场、悬停缩放、播放页展开与微交互速度',
                              style: TextStyle(color: p.muted, fontSize: 12)),
                        ],
                      ),
                    ),
                    SegmentedButton<double>(
                      segments: const [
                        ButtonSegment(value: 1.0, label: Text('标准')),
                        ButtonSegment(value: 0.7, label: Text('疾速')),
                        ButtonSegment(value: 0.0, label: Text('减弱')),
                      ],
                      selected: {CelesteMotion.speedScale},
                      onSelectionChanged: (vals) {
                        setState(() => CelesteMotion.speedScale = vals.first);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _groupTitle(p, '主页区块开关'),
        _cardContainer(
          p,
          Column(
            children: [
              _homeSwitch(p, '顶部徽标与快捷工具条', c.showHero, (v) => c.showHero = v),
              _divider(p),
              _homeSwitch(p, '三枚 Tonal 混播按钮（曲目/专辑/年代）', c.showMixes,
                  (v) => c.showMixes = v),
              _divider(p),
              _homeSwitch(p, '最近添加的专辑（8 列高密度封面墙）', c.showRecentAlbums,
                  (v) => c.showRecentAlbums = v),
              _divider(p),
              _homeSwitch(p, '重新发现专辑（横向沉浸大卡）', c.showRediscoverAlbums,
                  (v) => c.showRediscoverAlbums = v),
              _divider(p),
              _homeSwitch(p, '最后播放的专辑（宽幅横幅）', c.showLastPlayed,
                  (v) => c.showLastPlayed = v),
              _divider(p),
              _homeSwitch(p, '随机艺术家（圆形头像）', c.showRandomArtists,
                  (v) => c.showRandomArtists = v),
              _divider(p),
              _homeSwitch(p, '随机专辑（扁平宽条）', c.showRandomAlbums,
                  (v) => c.showRandomAlbums = v),
              _divider(p),
              _homeSwitch(p, '继续播放专辑', c.showContinuePlaying,
                  (v) => c.showContinuePlaying = v),
              _divider(p),
              _homeSwitch(p, '最常播放的歌曲', c.showMostPlayedTracks,
                  (v) => c.showMostPlayedTracks = v),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlaybackSubPage(SymfoniumPalette p) {
    final r = widget.audioReadout;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 18, 24),
      children: [
        SymfoniumSubHeader(
          palette: p,
          title: '播放与 音频链路',
          onBack: () => setState(() => _subPage = null),
          trailing: FilledButton.tonalIcon(
            onPressed: widget.onRefreshAudioReadout,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('刷新状态'),
          ),
        ),
        _groupTitle(p, '当前输出读数'),
        _cardContainer(
          p,
          Padding(
            padding: const EdgeInsets.all(16),
            child: r == null
                ? Text('暂无实时音频读数（开始播放后将展示完整 原生解码与输出参数）',
                    style: TextStyle(color: p.muted, fontSize: 13))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: r.entries
                        .map((e) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 170,
                                    child: Text(e.key,
                                        style: TextStyle(
                                            color: p.muted, fontSize: 13)),
                                  ),
                                  Expanded(
                                    child: Text('${e.value}',
                                        style: TextStyle(
                                            color: p.onBg,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500)),
                                  ),
                                ],
                              ),
                            ))
                        .toList(),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutSubPage(SymfoniumPalette p) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 18, 24),
      children: [
        SymfoniumSubHeader(
            palette: p,
            title: '关于 Celeste',
            onBack: () => setState(() => _subPage = null)),
        _cardContainer(
          p,
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Celeste Music Player · Flutter Windows 原生界面',
                    style: TextStyle(
                        color: p.onBg,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(
                  '设计语言：Symfonium Material Design 3\n'
                  '架构：Flutter Windows 原生前端 + Win32 C++ OVERLAPPED 命名管道桥接 + C# 无窗口后台（P2 SQLite 统一元数据 + 原生音频宿主）\n'
                  '当前曲库：${widget.trackCount} 首曲目 · ${widget.albumCount} 张专辑',
                  style: TextStyle(color: p.muted, fontSize: 13, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _homeSwitch(
      SymfoniumPalette p, String title, bool val, ValueChanged<bool> setter) {
    return SwitchListTile(
      dense: true,
      title: Text(title, style: TextStyle(color: p.onBg, fontSize: 13.5)),
      value: val,
      onChanged: (v) {
        setter(v);
        widget.onHomeConfigChanged();
        setState(() {});
      },
    );
  }

  Widget _groupTitle(SymfoniumPalette p, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      child: Text(text,
          style: TextStyle(
              color: p.accent, fontSize: 13, fontWeight: FontWeight.w600)),
    );
  }

  Widget _groupedCard(SymfoniumPalette p, List<_SettingRowData> items) {
    return _cardContainer(
      p,
      Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) _divider(p),
            ListTile(
              leading: Icon(items[i].icon,
                  color: p.onBg.withValues(alpha: 0.82), size: 20),
              title: Text(items[i].title,
                  style: TextStyle(color: p.onBg, fontSize: 14)),
              subtitle: items[i].subtitle != null
                  ? Text(items[i].subtitle!,
                      style: TextStyle(color: p.muted, fontSize: 12))
                  : null,
              onTap: items[i].onTap,
            ),
          ],
        ],
      ),
    );
  }

  Widget _cardContainer(SymfoniumPalette p, Widget child) {
    return Material(
      color: widget.isDark
          ? const Color(0xFF182234)
          : p.surfaceHigh.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _divider(SymfoniumPalette p) =>
      Divider(height: 1, color: p.bg.withValues(alpha: 0.55));
}

class _SettingRowData {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  const _SettingRowData(this.icon, this.title, this.subtitle, this.onTap);
}
