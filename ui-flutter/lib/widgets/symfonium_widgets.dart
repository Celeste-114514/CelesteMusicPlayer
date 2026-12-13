import 'dart:io';

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';

/// 异步解析并渲染本地缩略图封面，支持圆角或圆形裁切。
class CoverImage extends StatefulWidget {
  final CelestePipeClient client;
  final String trackId;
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackId != widget.trackId || oldWidget.decodeSize != widget.decodeSize) {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.trackId.isEmpty) {
      if (mounted && _path != null) setState(() => _path = null);
      return;
    }
    if (_loadedId == widget.trackId && _path != null) return;
    _loadedId = widget.trackId;
    final p = await widget.client.resolveCoverPath(widget.trackId, size: widget.decodeSize);
    if (mounted && _loadedId == widget.trackId) {
      setState(() => _path = p);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_path != null && File(_path!).existsSync()) {
      content = Image.file(
        File(_path!),
        key: ValueKey<String>(_path!),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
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
      width: widget.size,
      height: widget.size,
      color: widget.palette.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(
        widget.fallbackIcon,
        color: widget.palette.muted.withValues(alpha: 0.45),
        size: widget.size != null ? (widget.size! * 0.42).clamp(16.0, 48.0) : 34,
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
  final bool centerText;
  final bool showYear;

  const AlbumCoverTile({
    super.key,
    required this.album,
    required this.client,
    required this.palette,
    required this.onOpen,
    required this.onPlay,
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
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TactilePress(
        onTap: widget.onOpen,
        pressedScale: 0.96,
        child: Column(
          crossAxisAlignment: widget.centerText ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedScale(
                      scale: (_hovered && !CelesteMotion.reduced) ? 1.04 : 1.0,
                      duration: CelesteMotion.fast,
                      curve: CelesteMotion.standardCurve,
                      child: CoverImage(
                        client: widget.client,
                        trackId: widget.album.coverTrackId,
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
                                  child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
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
              textAlign: widget.centerText ? TextAlign.center : TextAlign.start,
              style: TextStyle(color: p.onBg, fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 1),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: widget.centerText ? TextAlign.center : TextAlign.start,
              style: TextStyle(color: p.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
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
                  icon: Icon(Icons.arrow_back_rounded, color: palette.onBg, size: 21),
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
                    style: TextStyle(color: palette.onBg, fontSize: 18, fontWeight: FontWeight.w600),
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
        icon: Icon(Icons.play_circle_outline_rounded, color: palette.accent, size: 22),
      ),
      IconButton(
        tooltip: '随机播放',
        onPressed: onShuffle,
        icon: Icon(Icons.shuffle_rounded, color: palette.onBg.withValues(alpha: 0.85), size: 20),
      ),
      IconButton(
        tooltip: '下一首播放',
        onPressed: onQueueNext ?? onPlay,
        icon: Icon(Icons.replay_rounded, color: palette.onBg.withValues(alpha: 0.85), size: 20),
      ),
      IconButton(
        tooltip: '加入队列',
        onPressed: onAddQueue ?? onPlay,
        icon: Icon(Icons.playlist_add_rounded, color: palette.onBg.withValues(alpha: 0.85), size: 21),
      ),
      IconButton(
        tooltip: '即时混播',
        onPressed: onMix ?? onShuffle,
        icon: Icon(Icons.auto_awesome_rounded, color: palette.onBg.withValues(alpha: 0.85), size: 19),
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
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 16, 10),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onToggleSort,
            onSecondaryTap: onSwitchSortField,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(sortLabel, style: TextStyle(color: palette.muted, fontSize: 12.5)),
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
          const Spacer(),
          if (rightCountText != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(rightCountText!, style: TextStyle(color: palette.muted, fontSize: 12)),
            ),
          AnimatedSize(
            duration: CelesteMotion.fast,
            curve: CelesteMotion.emphasizedDecel,
            child: (showSearch && searchController != null)
                ? SizedBox(
                    width: 220,
                    height: 30,
                    child: TextField(
                      controller: searchController,
                      autofocus: true,
                      onChanged: onSearchChanged,
                      style: TextStyle(color: palette.onBg, fontSize: 12.5),
                      decoration: InputDecoration(
                        hintText: '页内筛选…',
                        hintStyle: TextStyle(color: palette.muted, fontSize: 12),
                        filled: true,
                        fillColor: palette.surfaceHigh,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (onToggleSearch != null)
            IconButton(
              tooltip: '页内筛选',
              visualDensity: VisualDensity.compact,
              onPressed: onToggleSearch,
              icon: Icon(showSearch ? Icons.close_rounded : Icons.search_rounded, size: 18, color: palette.muted),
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

  const SymfoniumFloatingBar({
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
  });

  @override
  State<SymfoniumFloatingBar> createState() => _SymfoniumFloatingBarState();
}

class _SymfoniumFloatingBarState extends State<SymfoniumFloatingBar> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final fillColor = widget.dynamicBarFill ?? p.defaultBarFill;
    final accentColor = widget.dynamicBarAccent ?? p.defaultBarAccent;
    final hasTrack = widget.playback.title.isNotEmpty;
    final progress = widget.playback.progress;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            return GestureDetector(
              onTapDown: (details) {
                if (widget.playback.durationSeconds <= 0) return;
                final ratio = (details.localPosition.dx / totalWidth).clamp(0.0, 1.0);
                widget.onSeekSeconds(ratio * widget.playback.durationSeconds);
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: CelesteMotion.standard,
                  curve: CelesteMotion.standardCurve,
                  height: 56,
                  decoration: BoxDecoration(
                    color: p.barBg,
                    boxShadow: _hovered
                        ? [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 4))]
                        : const [],
                  ),
                  child: Stack(
                    children: [
                      // 标志性进度背景色块填充（颜色与宽度双平滑过渡）
                      AnimatedFractionallySizedBox(
                        duration: CelesteMotion.fast,
                        curve: CelesteMotion.standardCurve,
                        alignment: Alignment.centerLeft,
                        widthFactor: hasTrack ? progress.clamp(0.02, 1.0) : 0.0,
                        heightFactor: 1.0,
                        child: AnimatedContainer(
                          duration: CelesteMotion.emphasized,
                          curve: CelesteMotion.standardCurve,
                          decoration: BoxDecoration(
                            color: fillColor,
                            borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
                          ),
                        ),
                      ),
                      // 前景信息与控件
                      Row(
                        children: [
                          const SizedBox(width: 8),
                          // 点击封面或歌名区展开全屏「正在播放」页
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: hasTrack ? widget.onOpenNowPlaying : null,
                              child: Row(
                                children: [
                                  Hero(
                                    tag: 'now_playing_cover',
                                    child: CoverImage(
                                      client: widget.client,
                                      trackId: widget.playback.trackId,
                                      size: 42,
                                      radius: 7,
                                      palette: p,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: AnimatedSwitcher(
                                      duration: CelesteMotion.fast,
                                      switchInCurve: CelesteMotion.emphasizedDecel,
                                      layoutBuilder: (current, prev) => Stack(
                                        alignment: Alignment.centerLeft,
                                        children: [...prev, if (current != null) current],
                                      ),
                                      child: Column(
                                        key: ValueKey<String>(widget.playback.trackId),
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            hasTrack ? widget.playback.title : 'Celeste Music Player',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            hasTrack
                                                ? '${widget.playback.artist} · ${fmtDuration(widget.playback.positionSeconds)} / ${fmtDuration(widget.playback.durationSeconds)}'
                                                : '点击任意专辑或混播按钮开始播放',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.78),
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
                                          isFavorite: widget.playback.isFavorite,
                                          activeColor: const Color(0xFFFF6B81),
                                          inactiveColor: Colors.white70,
                                          size: 19,
                                          onPressed: widget.onToggleFavorite,
                                        ),
                                      IconButton(
                                        tooltip: '上一曲',
                                        onPressed: widget.onPrevious,
                                        icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 22),
                                      ),
                                      IconButton(
                                        tooltip: '下一曲',
                                        onPressed: widget.onNext,
                                        icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 22),
                                      ),
                                      SizedBox(
                                        width: 82,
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
                                            inactiveColor: Colors.white24,
                                            onChanged: widget.onVolumeChanged,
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
                            icon: Icon(Icons.queue_music_rounded, color: Colors.white.withValues(alpha: 0.86), size: 20),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: TactilePress(
                              onTap: widget.onTogglePlay,
                              pressedScale: 0.88,
                              child: IconButton(
                                tooltip: widget.playback.isPlaying ? '暂停' : '播放',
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
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
