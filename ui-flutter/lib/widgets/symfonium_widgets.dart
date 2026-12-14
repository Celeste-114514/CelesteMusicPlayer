import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../models/ui_profile.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import 'artwork_generator.dart';
import 'celeste_seek_bar.dart';
import 'compact_search_field.dart';

/// 异步解析并渲染本地缩略图封面，支持圆角或圆形裁切。
class CoverImage extends StatefulWidget {
  final CelestePipeClient client;
  final String trackId;
  final String? artworkId;
  final double? size;
  final double radius;
  final bool circle;
  final int decodeSize;
  final SymfoniumPalette palette;
  final IconData fallbackIcon;

  const CoverImage({
    super.key,
    required this.client,
    required this.trackId,
    this.artworkId,
    this.size,
    this.radius = 6,
    this.circle = false,
    this.decodeSize = 240,
    required this.palette,
    this.fallbackIcon = Icons.album_rounded,
  });

  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  String? _path;
  String _loadedId = '';
  int _loadRevision = 0;

  @override
  void initState() {
    super.initState();
    _path = widget.client
        .peekCachedCoverPath(widget.trackId, preferredSize: widget.decodeSize);
    widget.client.coverChanges.addListener(_reloadCover);
    _load();
    UiProfileController.instance.addListener(_profileChanged);
  }

  void _profileChanged() {
    if (mounted) setState(() {});
  }

  void _reloadCover() {
    _loadedId = "";
    _load();
  }

  @override
  void dispose() {
    UiProfileController.instance.removeListener(_profileChanged);
    widget.client.coverChanges.removeListener(_reloadCover);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client != widget.client) {
      oldWidget.client.coverChanges.removeListener(_reloadCover);
      widget.client.coverChanges.addListener(_reloadCover);
    }
    if (oldWidget.trackId != widget.trackId ||
        oldWidget.decodeSize != widget.decodeSize ||
        oldWidget.client != widget.client) {
      _loadedId = '';
      final cached = widget.client.peekCachedCoverPath(widget.trackId,
          preferredSize: widget.decodeSize);
      if (cached != null) _path = cached;
      _load();
    }
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    if (widget.trackId.isEmpty) {
      if (mounted && _path != null) setState(() => _path = null);
      return;
    }
    if (_loadedId == widget.trackId && _path != null) return;
    _loadedId = widget.trackId;
    final p = await widget.client
        .resolveCoverPath(widget.trackId, size: widget.decodeSize);
    if (mounted && revision == _loadRevision) {
      setState(() => _path = p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final override = UiProfileController
        .instance.profile.artworkOverrides[widget.artworkId] as Map?;
    if (override != null && override['source'] != 'generated') {
      final content = SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomArtworkImage(data: override));
      return widget.circle
          ? ClipOval(child: content)
          : ClipRRect(
              borderRadius: BorderRadius.circular(widget.radius),
              child: content);
    }
    if (override?['source'] == 'generated')
      return SizedBox(
          width: widget.size,
          height: widget.size,
          child: GeneratedArtwork(style: override!['style'], images: [
            CoverImage(
                client: widget.client,
                trackId: widget.trackId,
                palette: widget.palette)
          ]));
    Widget content;
    if (_path != null && File(_path!).existsSync()) {
      content = Image.file(
        File(_path!),
        width: widget.size ?? double.infinity,
        height: widget.size ?? double.infinity,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: widget.decodeSize,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else {
      content = KeyedSubtree(
        key: ValueKey<String>('ph_${widget.trackId}'),
        child: _placeholder(),
      );
    }

    final animated = AnimatedSwitcher(
      layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.passthrough,
          alignment: Alignment.center,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild
          ]),
      duration: CelesteMotion.fast,
      switchInCurve: CelesteMotion.standardCurve,
      switchOutCurve: CelesteMotion.standardCurve,
      child: content,
    );

    if (widget.circle) {
      return ClipOval(child: animated);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: animated,
    );
  }

  Widget _placeholder() {
    return Container(
      width: widget.size ?? double.infinity,
      height: widget.size ?? double.infinity,
      color: widget.palette.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(
        widget.fallbackIcon,
        color: widget.palette.muted.withValues(alpha: 0.45),
        size:
            widget.size != null ? (widget.size! * 0.42).clamp(16.0, 48.0) : 34,
      ),
    );
  }
}

/// Symfonium 标志性无外框专辑封面块（悬停浮现 PC 端播放键）。
class AlbumCoverTile extends StatefulWidget {
  final AlbumGroup album;
  final CelestePipeClient client;
  final SymfoniumPalette palette;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final GestureTapDownCallback? onSecondaryTapDown;
  final bool centerText;
  final bool showYear;

  const AlbumCoverTile({
    super.key,
    required this.album,
    required this.client,
    required this.palette,
    required this.onOpen,
    required this.onPlay,
    this.onSecondaryTapDown,
    this.centerText = false,
    this.showYear = false,
  });

  @override
  State<AlbumCoverTile> createState() => _AlbumCoverTileState();
}

class _AlbumCoverTileState extends State<AlbumCoverTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final sub = widget.showYear
        ? (widget.album.year > 0 ? '${widget.album.year}' : widget.album.artist)
        : widget.album.artist;
    return GestureDetector(
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: TactilePress(
            onTap: widget.onOpen,
            pressedScale: 0.96,
            child: Column(
              crossAxisAlignment: widget.centerText
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedScale(
                          scale:
                              (_hovered && !CelesteMotion.reduced) ? 1.04 : 1.0,
                          duration: CelesteMotion.fast,
                          curve: CelesteMotion.standardCurve,
                          child: CoverImage(
                            client: widget.client,
                            trackId: widget.album.coverTrackId,
                            artworkId: 'album:${widget.album.name}',
                            radius: 8,
                            decodeSize: 240,
                            palette: p,
                          ),
                        ),
                        IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: _hovered ? 1.0 : 0.0,
                            duration: CelesteMotion.micro,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.24),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            ignoring: !_hovered,
                            child: AnimatedOpacity(
                              opacity: _hovered ? 1.0 : 0.0,
                              duration: CelesteMotion.fast,
                              child: AnimatedScale(
                                scale: _hovered ? 1.0 : 0.72,
                                duration: CelesteMotion.fast,
                                curve: CelesteMotion.gentleSpring,
                                child: TactilePress(
                                  onTap: widget.onPlay,
                                  pressedScale: 0.9,
                                  child: Material(
                                    color: p.accent,
                                    shape: const CircleBorder(),
                                    elevation: 4,
                                    child: const Padding(
                                      padding: EdgeInsets.all(7),
                                      child: Icon(Icons.play_arrow_rounded,
                                          color: Colors.white, size: 20),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.album.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: (widget.centerText ||
                          UiProfileController.instance.profile.centerGridText)
                      ? TextAlign.center
                      : TextAlign.start,
                  style: TextStyle(
                      color: p.onBg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 1),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: (widget.centerText ||
                          UiProfileController.instance.profile.centerGridText)
                      ? TextAlign.center
                      : TextAlign.start,
                  style: TextStyle(color: p.muted, fontSize: 11),
                ),
              ],
            ),
          ),
        ));
  }
}

/// Symfonium 标志性顶部返回与页面标题栏。
class SymfoniumSubHeader extends StatelessWidget {
  final SymfoniumPalette palette;
  final String title;
  final IconData? icon;
  final VoidCallback? onBack;
  final Widget? trailing;

  const SymfoniumSubHeader({
    super.key,
    required this.palette,
    required this.title,
    this.icon,
    this.onBack,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onBack != null)
            Row(
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: onBack,
                  icon: Icon(Icons.arrow_back_rounded,
                      color: palette.onBg, size: 21),
                ),
                const Spacer(),
                if (trailing != null) trailing!,
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: palette.onBg, size: 20),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                        color: palette.onBg,
                        fontSize: 18,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                if (onBack == null && trailing != null) trailing!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Symfonium 标志性 5 按钮等距操作栏（播放 / 随机 / 循环队列 / 加队列 / 混播）。
class SymfoniumActionBar extends StatelessWidget {
  final SymfoniumPalette palette;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback? onQueueNext;
  final VoidCallback? onAddQueue;
  final VoidCallback? onMix;
  final bool compactLeft;
  final Widget? rightActions;

  const SymfoniumActionBar({
    super.key,
    required this.palette,
    required this.onPlay,
    required this.onShuffle,
    this.onQueueNext,
    this.onAddQueue,
    this.onMix,
    this.compactLeft = false,
    this.rightActions,
  });

  @override
  Widget build(BuildContext context) {
    final btns = <Widget>[
      IconButton(
        tooltip: '顺序播放',
        onPressed: onPlay,
        icon: Icon(Icons.play_circle_outline_rounded,
            color: palette.accent, size: 22),
      ),
      IconButton(
        tooltip: '随机播放',
        onPressed: onShuffle,
        icon: Icon(Icons.shuffle_rounded,
            color: palette.onBg.withValues(alpha: 0.85), size: 20),
      ),
      IconButton(
        tooltip: '下一首播放',
        onPressed: onQueueNext ?? onPlay,
        icon: Icon(Icons.replay_rounded,
            color: palette.onBg.withValues(alpha: 0.85), size: 20),
      ),
      IconButton(
        tooltip: '加入队列',
        onPressed: onAddQueue ?? onPlay,
        icon: Icon(Icons.playlist_add_rounded,
            color: palette.onBg.withValues(alpha: 0.85), size: 21),
      ),
      IconButton(
        tooltip: '即时混播',
        onPressed: onMix ?? onShuffle,
        icon: Icon(Icons.auto_awesome_rounded,
            color: palette.onBg.withValues(alpha: 0.85), size: 19),
      ),
    ];

    if (compactLeft) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            ...btns,
            const Spacer(),
            if (rightActions != null) rightActions!,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: btns,
      ),
    );
  }
}

class SortOption {
  final String id;
  final String label;
  final IconData? icon;
  const SortOption(this.id, this.label, {this.icon});
}

/// Symfonium 列表/网格排序与页内过滤工具行。
class SymfoniumSortBar extends StatelessWidget {
  final SymfoniumPalette palette;
  final String sortLabel;
  final bool ascending;
  final VoidCallback onToggleSort;
  final VoidCallback? onSwitchSortField;
  final String? rightCountText;
  final TextEditingController? searchController;
  final bool showSearch;
  final VoidCallback? onToggleSearch;
  final ValueChanged<String>? onSearchChanged;
  final List<SortOption>? sortOptions;
  final String? activeSortId;
  final ValueChanged<String>? onSelectSort;

  const SymfoniumSortBar({
    super.key,
    required this.palette,
    required this.sortLabel,
    required this.ascending,
    required this.onToggleSort,
    this.onSwitchSortField,
    this.rightCountText,
    this.searchController,
    this.showSearch = false,
    this.onToggleSearch,
    this.onSearchChanged,
    this.sortOptions,
    this.activeSortId,
    this.onSelectSort,
  });

  @override
  Widget build(BuildContext context) {
    final directSort =
        sortOptions != null && sortOptions!.isNotEmpty && onSelectSort != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 16, 10),
      child: Row(
        children: [
          if (directSort) ...[
            PopupMenuButton<String>(
              tooltip: '选择排序字段',
              padding: EdgeInsets.zero,
              color: palette.surfaceHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: palette.border),
              ),
              onSelected: onSelectSort,
              itemBuilder: (context) => [
                for (final option in sortOptions!)
                  PopupMenuItem<String>(
                    value: option.id,
                    height: 36,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 20,
                          child: option.id == activeSortId
                              ? Icon(Icons.check_rounded,
                                  size: 17, color: palette.accent)
                              : option.icon == null
                                  ? null
                                  : Icon(option.icon!,
                                      size: 17, color: palette.muted),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          option.label,
                          style: TextStyle(
                            color: option.id == activeSortId
                                ? palette.accent
                                : palette.onBg,
                            fontSize: 13,
                            fontWeight: option.id == activeSortId
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(sortLabel,
                        style: TextStyle(color: palette.muted, fontSize: 12.5)),
                    const SizedBox(width: 3),
                    Icon(Icons.expand_more_rounded,
                        size: 16, color: palette.muted),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: '切换升序/降序',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: onToggleSort,
              icon: AnimatedRotation(
                turns: ascending ? 0.0 : 0.5,
                duration: CelesteMotion.fast,
                curve: CelesteMotion.standardCurve,
                child: Icon(Icons.arrow_upward_rounded,
                    size: 16, color: palette.muted),
              ),
            ),
          ] else ...[
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: onToggleSort,
              onSecondaryTap: onSwitchSortField,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(sortLabel,
                        style: TextStyle(color: palette.muted, fontSize: 12.5)),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: ascending ? 0.0 : 0.5,
                      duration: CelesteMotion.fast,
                      curve: CelesteMotion.standardCurve,
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        size: 14,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (onSwitchSortField != null)
              IconButton(
                tooltip: '切换排序字段',
                visualDensity: VisualDensity.compact,
                onPressed: onSwitchSortField,
                icon: Icon(Icons.sort_rounded, size: 17, color: palette.muted),
              ),
          ],
          const Spacer(),
          if (rightCountText != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(rightCountText!,
                  style: TextStyle(color: palette.muted, fontSize: 12)),
            ),
          AnimatedSize(
            duration: CelesteMotion.fast,
            curve: CelesteMotion.emphasizedDecel,
            child: (showSearch && searchController != null)
                ? SizedBox(
                    width: 220,
                    child: CompactSearchField(
                      height: 30,
                      controller: searchController,
                      autofocus: true,
                      onChanged: onSearchChanged,
                      hint: '页内筛选…',
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (onToggleSearch != null)
            IconButton(
              tooltip: '页内筛选',
              visualDensity: VisualDensity.compact,
              onPressed: onToggleSearch,
              icon: Icon(
                  showSearch ? Icons.close_rounded : Icons.search_rounded,
                  size: 18,
                  color: palette.muted),
            ),
        ],
      ),
    );
  }
}

/// Symfonium 底部标志性「封面动态取色进度填充」悬浮播放条。
class SymfoniumFloatingBar extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final LivePlaybackState playback;
  final Color? dynamicBarFill;
  final Color? dynamicBarAccent;
  final VoidCallback onTogglePlay;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggleFavorite;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenNowPlaying;
  final ValueChanged<double> onSeekSeconds;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<String>? onCycleOrder;
  final VoidCallback? onOpenDsp;
  final String? qualityLabel;
  final VoidCallback? onOpenAudioStatus;

  final bool floating;
  final double cornerRadius;
  final String layout;
  final double marginH;
  final String progressStyle;
  const SymfoniumFloatingBar({
    this.floating = true,
    this.cornerRadius = 14,
    this.layout = 'pcStandard',
    this.marginH = 10,
    this.progressStyle = 'fill',
    super.key,
    required this.palette,
    required this.client,
    required this.playback,
    required this.dynamicBarFill,
    required this.dynamicBarAccent,
    required this.onTogglePlay,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleFavorite,
    required this.onOpenQueue,
    required this.onOpenNowPlaying,
    required this.onSeekSeconds,
    required this.onVolumeChanged,
    this.onCycleOrder,
    this.onOpenDsp,
    this.qualityLabel,
    this.onOpenAudioStatus,
  });

  @override
  State<SymfoniumFloatingBar> createState() => _SymfoniumFloatingBarState();
}

class _SymfoniumFloatingBarState extends State<SymfoniumFloatingBar> {
  bool _hovered = false;
  bool _seekHovered = false;
  double? _seekHoverRatio;
  double? _dragRatio;
  double? _volumeBeforeMute;
  String? _peaksTrackId;
  List<double> _peaksCache = const [];

  @override
  void initState() {
    super.initState();
    _fetchBarPeaks(widget.playback.trackId);
  }

  @override
  void didUpdateWidget(covariant SymfoniumFloatingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback.trackId != widget.playback.trackId) {
      _fetchBarPeaks(widget.playback.trackId);
    }
  }

  void _toggleMute() {
    if (widget.playback.volume > 0) {
      _volumeBeforeMute = widget.playback.volume;
      widget.onVolumeChanged(0);
    } else {
      widget.onVolumeChanged(_volumeBeforeMute ?? 80);
      _volumeBeforeMute = null;
    }
  }

  /// 底栏波形只消费后台真实 peaks；拿不到时降级为干净细线，不再编造随机柱。
  Future<void> _fetchBarPeaks(String trackId) async {
    if (trackId.isEmpty) {
      if (_peaksCache.isNotEmpty && mounted) {
        setState(() {
          _peaksTrackId = trackId;
          _peaksCache = const [];
        });
      }
      return;
    }
    final res =
        await widget.client.sendCommand('waveform', {'trackId': trackId});
    if (!mounted || trackId != widget.playback.trackId) return;
    if (res['ok'] == true && res['data'] is Map) {
      final raw = (res['data']['peaks'] as List?) ?? const [];
      final sampled = _resampleBarPeaks(
          raw.whereType<num>().map((e) => e.toDouble().abs()).toList(), 96);
      setState(() {
        _peaksTrackId = trackId;
        _peaksCache = sampled;
      });
    }
  }

  List<double> _resampleBarPeaks(List<double> src, int count) {
    if (src.isEmpty) return const [];
    final maxVal = src.fold<double>(0.01, math.max);
    return List<double>.generate(count, (i) {
      final start = (i * src.length / count).floor();
      final end = math
          .max(start + 1, ((i + 1) * src.length / count).floor())
          .clamp(1, src.length);
      double peak = 0;
      for (int j = start; j < end; j++) {
        if (src[j] > peak) peak = src[j];
      }
      return (peak / maxVal).clamp(0.10, 1.0);
    });
  }

  List<double> _barPeaks() =>
      _peaksTrackId == widget.playback.trackId ? _peaksCache : const [];

  Widget _barSeekBar(Color accentColor,
          {double height = 22,
          bool edgeTrack = false,
          List<double> peaks = const []}) =>
      CelesteSeekBar(
        style: peaks.isEmpty &&
                UiProfileController.instance.profile.seekBarStyle == 'waveform'
            ? 'basic'
            : null,
        peaks: peaks,
        edgeTrack: edgeTrack,
        progress: (_dragRatio ?? widget.playback.progress).clamp(0.0, 1.0),
        activeColor: accentColor,
        inactiveColor: widget.palette.barFg.withValues(alpha: 0.18),
        height: height,
        onSeekRatioPreview: (ratio) => setState(() => _dragRatio = ratio),
        onSeekRatioCommit: (ratio) {
          setState(() => _dragRatio = null);
          if (widget.playback.durationSeconds > 0) {
            widget.onSeekSeconds(ratio * widget.playback.durationSeconds);
          }
        },
      );

  Widget _barInsets(Widget child) {
    if (!widget.floating) return child;
    return LayoutBuilder(builder: (context, constraints) {
      final available = constraints.maxWidth;
      final maxMargin = available.isFinite
          ? math.max(0.0, (available - 320) / 2)
          : widget.marginH;
      final margin = math.min(widget.marginH, maxMargin);
      return Padding(
          padding: EdgeInsets.fromLTRB(margin, 4, margin, 8), child: child);
    });
  }

  double get _shellRadius {
    if (!widget.floating) return 0;
    final maxRadius = switch (widget.layout) {
      'topProgress' => 16.0,
      'pcStandard' => 24.0,
      _ => 64.0
    };
    return math.min(widget.cornerRadius, maxRadius);
  }

  Widget _barShell({required double height, required Widget child}) {
    final radius = BorderRadius.circular(_shellRadius);
    final material = UiProfileController.instance.profile.surfaceMaterial;
    if (material != 'solid') {
      return _barInsets(SizedBox(
        height: height,
        child: ProfileMaterial(
          color: widget.palette.surfaceHigh,
          borderRadius: radius,
          interactive: true,
          elevated: true,
          child: child,
        ),
      ));
    }
    return _barInsets(ClipRRect(
      borderRadius: radius,
      child: AnimatedContainer(
        duration: CelesteMotion.standard,
        curve: CelesteMotion.standardCurve,
        height: height,
        decoration: BoxDecoration(
          color: widget.palette.barBg,
          boxShadow: _hovered
              ? [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 16,
                      offset: const Offset(0, 4))
                ]
              : const [],
        ),
        child: child,
      ),
    ));
  }

  /// symfoniumCompact 布局的玻璃外壳：非 solid 模式下让整条胶囊真正悬浮透视在页面内容上方。
  Widget _compactShell(Widget child) {
    final material = UiProfileController.instance.profile.surfaceMaterial;
    if (material == 'solid') return child;
    return ProfileMaterial(
      color: widget.palette.surfaceHigh,
      borderRadius:
          BorderRadius.circular(widget.floating ? widget.cornerRadius : 0),
      interactive: true,
      elevated: true,
      child: child,
    );
  }

  Widget _barTrackInfo(CoverImage cover, {bool showTime = false}) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpenNowPlaying,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Row(children: [
            cover,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.playback.title.isEmpty
                        ? '未在播放'
                        : widget.playback.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: widget.palette.barFg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    showTime
                        ? '${widget.playback.artist.isEmpty ? '未知艺术家' : widget.playback.artist} · ${fmtDuration(widget.playback.positionSeconds)} / ${fmtDuration(widget.playback.durationSeconds)}'
                        : (widget.playback.artist.isEmpty
                            ? '未知艺术家'
                            : widget.playback.artist),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: widget.palette.barFgMuted,
                        fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ]),
        ),
      );

  Widget _barPlayButton(Color accentColor, {double size = 38}) => TactilePress(
        onTap: widget.onTogglePlay,
        pressedScale: 0.9,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: accentColor,
            shape: BoxShape.circle,
          ),
          child: IconButton(
            tooltip: widget.playback.isPlaying ? '暂停' : '播放',
            onPressed: widget.onTogglePlay,
            icon: AnimatedPlayPauseIcon(
                isPlaying: widget.playback.isPlaying,
                color: accentColor.computeLuminance() > 0.55
                    ? Colors.black
                    : Colors.white,
                size: size * 0.55),
          ),
        ),
      );

  Widget _barVolume(Color accentColor, {double width = 90}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: widget.playback.volume > 0 ? '静音' : '取消静音',
            onPressed: _toggleMute,
            icon: Icon(
                widget.playback.volume > 0
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                color: widget.palette.barFg.withValues(alpha: 0.82),
                size: 19),
          ),
          SizedBox(
            width: width,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                value: widget.playback.volume.clamp(0, 100),
                min: 0,
                max: 100,
                activeColor: accentColor,
                inactiveColor: widget.palette.barFg.withValues(alpha: 0.24),
                onChanged: widget.onVolumeChanged,
              ),
            ),
          ),
        ],
      );

  Widget _qualityBadge() => Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
          message: '实时音频链路',
          child: GestureDetector(
              key: const ValueKey('audio_quality_badge'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenAudioStatus,
              child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: widget.palette.barFg.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: widget.palette.barFg.withValues(alpha: 0.18),
                          width: UiProfileController
                                      .instance.profile.surfaceMaterial ==
                                  'solid'
                              ? 1.0
                              : 0.7)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.high_quality_rounded,
                        color: widget.palette.barFg.withValues(alpha: 0.8),
                        size: 13),
                    const SizedBox(width: 4),
                    Text(widget.qualityLabel!,
                        style: TextStyle(
                            color: widget.palette.barFg.withValues(alpha: 0.85),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600))
                  ])))));

  bool get _showQualityBadge =>
      widget.qualityLabel != null &&
      widget.qualityLabel!.isNotEmpty &&
      widget.onOpenAudioStatus != null;

  Widget _pcStandardBar(Color accentColor) {
    final position = _dragRatio != null
        ? _dragRatio! * widget.playback.durationSeconds
        : widget.playback.positionSeconds;
    return _barShell(
      height: 86,
      child: Row(children: [
        const SizedBox(width: 12),
        SizedBox(
          width: 230,
          child: Row(children: [
            Expanded(
              child: _barTrackInfo(CoverImage(
                client: widget.client,
                trackId: widget.playback.trackId,
                size: 48,
                radius: 8,
                palette: widget.palette,
              )),
            ),
            AnimatedFavoriteButton(
              isFavorite: widget.playback.isFavorite,
              activeColor: const Color(0xFFFF6B81),
              inactiveColor: widget.palette.barFgMuted,
              size: 19,
              onPressed: widget.onToggleFavorite,
            ),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: '随机播放',
                    onPressed: widget.onCycleOrder == null
                        ? null
                        : () => widget.onCycleOrder!('Shuffle'),
                    icon: Icon(Icons.shuffle_rounded,
                        color: widget.playback.shuffle
                            ? widget.palette.accent
                            : widget.palette.barFg.withValues(alpha: 0.78),
                        size: 18),
                  ),
                  IconButton(
                    tooltip: '上一曲',
                    onPressed: widget.onPrevious,
                    icon: Icon(Icons.skip_previous_rounded,
                        color: widget.palette.barFg, size: 24),
                  ),
                  _barPlayButton(accentColor),
                  IconButton(
                    tooltip: '下一曲',
                    onPressed: widget.onNext,
                    icon: Icon(Icons.skip_next_rounded,
                        color: widget.palette.barFg, size: 24),
                  ),
                  IconButton(
                    tooltip: switch (widget.playback.playbackOrder) {
                      'TrackLoop' => '单曲循环',
                      'TrackOnce' => '单曲播放',
                      _ => '列表循环',
                    },
                    onPressed: widget.onCycleOrder == null
                        ? null
                        : () => widget.onCycleOrder!('RepeatAll'),
                    icon: Icon(
                        switch (widget.playback.playbackOrder) {
                          'TrackLoop' => Icons.repeat_one_rounded,
                          'TrackOnce' => Icons.repeat_one_on_rounded,
                          _ => Icons.repeat_rounded,
                        },
                        color: widget.playback.repeat ||
                                widget.playback.playbackOrder == 'TrackOnce'
                            ? widget.palette.accent
                            : widget.palette.barFg.withValues(alpha: 0.78),
                        size: 18),
                  ),
                ],
              ),
              Row(children: [
                Text(fmtDuration(position),
                    style: TextStyle(
                        color: widget.palette.barFgMuted,
                        fontSize: 11)),
                const SizedBox(width: 8),
                Expanded(
                    child: _barSeekBar(accentColor,
                        height: 18, peaks: _barPeaks())),
                const SizedBox(width: 8),
                Text(fmtDuration(widget.playback.durationSeconds),
                    style: TextStyle(
                        color: widget.palette.barFgMuted,
                        fontSize: 11)),
              ]),
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (_showQualityBadge) _qualityBadge(),
        IconButton(
          tooltip: '歌词 / 沉浸播放页',
          onPressed: widget.onOpenNowPlaying,
          icon: Icon(Icons.lyrics_outlined,
              color: widget.palette.barFg.withValues(alpha: 0.86), size: 20),
        ),
        IconButton(
          tooltip: '音效处理',
          onPressed: widget.onOpenDsp,
          icon: Icon(Icons.graphic_eq_rounded,
              color: widget.palette.barFg.withValues(alpha: 0.86), size: 20),
        ),
        _barVolume(accentColor),
        IconButton(
          tooltip: '播放队列',
          onPressed: widget.onOpenQueue,
          icon: Icon(Icons.queue_music_rounded,
              color: widget.palette.barFg.withValues(alpha: 0.86), size: 20),
        ),
        const SizedBox(width: 8),
      ]),
    );
  }

  Widget _topProgressBar(Color accentColor) => _barShell(
        height: 74,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _barSeekBar(accentColor, height: 14, edgeTrack: true),
            Expanded(
              child: Row(children: [
                const SizedBox(width: 12),
                SizedBox(
                  width: 300,
                  child: _barTrackInfo(
                    CoverImage(
                      client: widget.client,
                      trackId: widget.playback.trackId,
                      size: 40,
                      radius: 7,
                      palette: widget.palette,
                    ),
                    showTime: true,
                  ),
                ),
                const Spacer(),
                if (_showQualityBadge) _qualityBadge(),
                IconButton(
                  tooltip: '上一曲',
                  onPressed: widget.onPrevious,
                  icon: Icon(Icons.skip_previous_rounded,
                      color: widget.palette.barFg, size: 24),
                ),
                _barPlayButton(accentColor),
                IconButton(
                  tooltip: '下一曲',
                  onPressed: widget.onNext,
                  icon: Icon(Icons.skip_next_rounded,
                      color: widget.palette.barFg, size: 24),
                ),
                _barVolume(accentColor),
                IconButton(
                  tooltip: '音效处理',
                  onPressed: widget.onOpenDsp,
                  icon: Icon(Icons.graphic_eq_rounded,
                      color: widget.palette.barFg.withValues(alpha: 0.86),
                      size: 20),
                ),
                IconButton(
                  tooltip: '播放队列',
                  onPressed: widget.onOpenQueue,
                  icon: Icon(Icons.queue_music_rounded,
                      color: widget.palette.barFg.withValues(alpha: 0.86),
                      size: 20),
                ),
                const SizedBox(width: 8),
              ]),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final accentColor = widget.dynamicBarAccent ?? p.defaultBarAccent;
    final hasTrack = widget.playback.title.isNotEmpty;
    final progress = _dragRatio ?? widget.playback.progress;
    final material = UiProfileController.instance.profile.surfaceMaterial;

    if (widget.layout == 'pcStandard' || widget.layout == 'topProgress') {
      return MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: widget.layout == 'pcStandard'
            ? _pcStandardBar(accentColor)
            : _topProgressBar(accentColor),
      );
    }

    return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpenNowPlaying,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _seekHovered = false;
            _seekHoverRatio = null;
          }),
          child: _barInsets(LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth =
                  constraints.maxWidth.clamp(1.0, double.infinity);
              double ratioFrom(Offset local) =>
                  (local.dx / totalWidth).clamp(0.0, 1.0);

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // 悬停在顶部进度热区时浮现的时间气泡（零误触、精准读数）
                  if (hasTrack &&
                      (_seekHovered || _dragRatio != null) &&
                      _seekHoverRatio != null)
                    Positioned(
                      left: (_seekHoverRatio! * totalWidth - 26)
                          .clamp(4.0, totalWidth - 56),
                      top: -26,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF151920).withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Text(
                          fmtDuration(_seekHoverRatio! *
                              widget.playback.durationSeconds),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  _compactShell(ClipRRect(
                    borderRadius: BorderRadius.circular(
                        widget.floating ? widget.cornerRadius : 0),
                    child: AnimatedContainer(
                      duration: CelesteMotion.standard,
                      curve: CelesteMotion.standardCurve,
                      height: 58,
                      decoration: BoxDecoration(
                        color:
                            material == 'solid' ? p.barBg : Colors.transparent,
                        boxShadow: material == 'solid' && _hovered
                            ? [
                                BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.28),
                                    blurRadius: 16,
                                    offset: const Offset(0, 4))
                              ]
                            : const [],
                      ),
                      child: Stack(
                        children: [
                          // 1. 标志性动态取色进度背景填充（纯视觉，不抢点击）
                          if (widget.progressStyle == 'fill')
                            AnimatedFractionallySizedBox(
                              duration: _dragRatio != null
                                  ? Duration.zero
                                  : CelesteMotion.fast,
                              curve: CelesteMotion.standardCurve,
                              alignment: Alignment.centerLeft,
                              widthFactor:
                                  hasTrack ? progress.clamp(0.02, 1.0) : 0.0,
                              heightFactor: 1.0,
                              child: AnimatedContainer(
                                duration: CelesteMotion.emphasized,
                                curve: CelesteMotion.standardCurve,
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(
                                      alpha: material == 'solid' ? 0.24 : 0.16),
                                  borderRadius: const BorderRadius.horizontal(
                                      right: Radius.circular(10)),
                                ),
                              ),
                            ),
                          if (widget.progressStyle == 'bottomLine' && hasTrack)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 3,
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: progress.clamp(0.0, 1.0),
                                child: Container(color: accentColor),
                              ),
                            ),
                          // 2. 主体内容区：点击任意空白/封面/歌名 → 纯粹打开全屏「正在播放」页
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Row(
                              children: [
                                const SizedBox(width: 8),
                                Expanded(
                                  child: MouseRegion(
                                    cursor: hasTrack
                                        ? SystemMouseCursors.click
                                        : MouseCursor.defer,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: widget.onOpenNowPlaying,
                                      child: Row(
                                        children: [
                                          Hero(
                                            tag: 'now_playing_cover',
                                            child: CoverImage(
                                              client: widget.client,
                                              trackId: widget.playback.trackId,
                                              size: 40,
                                              radius: 7,
                                              palette: p,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: AnimatedSwitcher(
                                              duration: CelesteMotion.fast,
                                              switchInCurve:
                                                  CelesteMotion.emphasizedDecel,
                                              layoutBuilder: (current, prev) =>
                                                  Stack(
                                                alignment: Alignment.centerLeft,
                                                children: [
                                                  ...prev,
                                                  if (current != null) current
                                                ],
                                              ),
                                              child: Column(
                                                key: ValueKey<String>(
                                                    widget.playback.trackId),
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    hasTrack
                                                        ? widget.playback.title
                                                        : 'Celeste Music Player',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: p.barFg,
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    hasTrack
                                                        ? '${widget.playback.artist} · ${fmtDuration(widget.playback.positionSeconds)} / ${fmtDuration(widget.playback.durationSeconds)}'
                                                        : '点击任意专辑或混播按钮开始播放',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: p.barFg
                                                          .withValues(
                                                              alpha: 0.78),
                                                      fontSize: 11.5,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                // 悬停平滑展开的高级控制组
                                AnimatedSize(
                                  duration: CelesteMotion.fast,
                                  curve: CelesteMotion.emphasizedDecel,
                                  child: _hovered
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (hasTrack)
                                              AnimatedFavoriteButton(
                                                isFavorite:
                                                    widget.playback.isFavorite,
                                                activeColor:
                                                    const Color(0xFFFF6B81),
                                                inactiveColor: p.barFgMuted,
                                                size: 19,
                                                onPressed:
                                                    widget.onToggleFavorite,
                                              ),
                                            IconButton(
                                              tooltip: '上一曲',
                                              onPressed: widget.onPrevious,
                                              icon: Icon(
                                                  Icons.skip_previous_rounded,
                                                  color: p.barFg,
                                                  size: 22),
                                            ),
                                            IconButton(
                                              tooltip: '下一曲',
                                              onPressed: widget.onNext,
                                              icon: Icon(
                                                  Icons.skip_next_rounded,
                                                  color: p.barFg,
                                                  size: 22),
                                            ),
                                            SizedBox(
                                              width: 82,
                                              child: SliderTheme(
                                                data: SliderTheme.of(context)
                                                    .copyWith(
                                                  trackHeight: 2.5,
                                                  thumbShape:
                                                      const RoundSliderThumbShape(
                                                          enabledThumbRadius:
                                                              5),
                                                  overlayShape:
                                                      const RoundSliderOverlayShape(
                                                          overlayRadius: 10),
                                                ),
                                                child: Slider(
                                                  value: widget.playback.volume
                                                      .clamp(0, 100),
                                                  min: 0,
                                                  max: 100,
                                                  activeColor: accentColor,
                                                  inactiveColor: p.barFg
                                                      .withValues(alpha: 0.24),
                                                  onChanged:
                                                      widget.onVolumeChanged,
                                                ),
                                              ),
                                            ),
                                          ],
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                IconButton(
                                  tooltip: '播放队列',
                                  onPressed: widget.onOpenQueue,
                                  icon: Icon(Icons.queue_music_rounded,
                                      color:
                                          p.barFg.withValues(alpha: 0.86),
                                      size: 20),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: TactilePress(
                                    onTap: widget.onTogglePlay,
                                    pressedScale: 0.88,
                                    child: IconButton(
                                      tooltip: widget.playback.isPlaying
                                          ? '暂停'
                                          : '播放',
                                      onPressed: widget.onTogglePlay,
                                      icon: AnimatedPlayPauseIcon(
                                        isPlaying: widget.playback.isPlaying,
                                        color: accentColor,
                                        size: 28,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // 3. 顶部专属精准进度拖动热区条（悬停变粗 + 亮色进度线，与下方打开详情彻底零冲突）
                          if (hasTrack)
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 0,
                              height: 10,
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                onEnter: (_) =>
                                    setState(() => _seekHovered = true),
                                onHover: (e) => setState(() => _seekHoverRatio =
                                    ratioFrom(e.localPosition)),
                                onExit: (_) => setState(() {
                                  _seekHovered = false;
                                  if (_dragRatio == null)
                                    _seekHoverRatio = null;
                                }),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (d) {
                                    if (widget.playback.durationSeconds <= 0)
                                      return;
                                    final r = ratioFrom(d.localPosition);
                                    widget.onSeekSeconds(
                                        r * widget.playback.durationSeconds);
                                  },
                                  onHorizontalDragStart: (d) {
                                    if (widget.playback.durationSeconds <= 0)
                                      return;
                                    final r = ratioFrom(d.localPosition);
                                    setState(() {
                                      _dragRatio = r;
                                      _seekHoverRatio = r;
                                    });
                                  },
                                  onHorizontalDragUpdate: (d) {
                                    if (widget.playback.durationSeconds <= 0)
                                      return;
                                    final r = ratioFrom(d.localPosition);
                                    setState(() {
                                      _dragRatio = r;
                                      _seekHoverRatio = r;
                                    });
                                  },
                                  onHorizontalDragEnd: (_) {
                                    final r = _dragRatio;
                                    setState(() => _dragRatio = null);
                                    if (r != null &&
                                        widget.playback.durationSeconds > 0) {
                                      widget.onSeekSeconds(
                                          r * widget.playback.durationSeconds);
                                    }
                                  },
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    child: AnimatedContainer(
                                      duration: CelesteMotion.micro,
                                      height:
                                          (_seekHovered || _dragRatio != null)
                                              ? 4.0
                                              : 2.5,
                                      width: double.infinity,
                                      color: (_seekHovered ||
                                              _dragRatio != null)
                                          ? p.barFg.withValues(alpha: 0.16)
                                          : Colors.transparent,
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: progress.clamp(0.0, 1.0),
                                        heightFactor: 1.0,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: widget.progressStyle ==
                                                        'fill' ||
                                                    widget.progressStyle ==
                                                        'topLine'
                                                ? accentColor
                                                : Colors.transparent,
                                            borderRadius:
                                                const BorderRadius.horizontal(
                                                    right: Radius.circular(3)),
                                            boxShadow: widget.progressStyle ==
                                                        'fill' ||
                                                    widget.progressStyle ==
                                                        'topLine'
                                                ? [
                                                    BoxShadow(
                                                        color: accentColor
                                                            .withValues(
                                                                alpha: 0.55),
                                                        blurRadius: 6)
                                                  ]
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  )),
                ],
              );
            },
          )),
        ));
  }
}
