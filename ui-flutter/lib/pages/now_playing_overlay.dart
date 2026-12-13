import 'dart:async';

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/symfonium_widgets.dart';

class _LyricEntry {
  final double timeSeconds;
  final String text;
  final bool isTranslation;

  const _LyricEntry({
    required this.timeSeconds,
    required this.text,
    required this.isTranslation,
  });
}

/// Symfonium 平板横屏风格「正在播放」全屏沉浸页：
/// - 接入 C# 后台 `nowPlaying` 命令（实时音质规格 + 同步歌词）
/// - 左侧大封面 + 动态取色渐变背景 + 音质徽章 + 拖拽进度 + 完整播控
/// - 右侧实时高亮滚动歌词（支持点击跳转）
class NowPlayingOverlay extends StatefulWidget {
  final SymfoniumPalette palette;
  final CelestePipeClient client;
  final LivePlaybackState playback;
  final Color? dynamicFill;
  final Color? dynamicAccent;
  final VoidCallback onClose;
  final VoidCallback onTogglePlay;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggleFavorite;
  final VoidCallback onOpenQueue;
  final ValueChanged<double> onSeekSeconds;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<String> onCycleOrder;

  const NowPlayingOverlay({
    super.key,
    required this.palette,
    required this.client,
    required this.playback,
    required this.dynamicFill,
    required this.dynamicAccent,
    required this.onClose,
    required this.onTogglePlay,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleFavorite,
    required this.onOpenQueue,
    required this.onSeekSeconds,
    required this.onVolumeChanged,
    required this.onCycleOrder,
  });

  @override
  State<NowPlayingOverlay> createState() => _NowPlayingOverlayState();
}

class _NowPlayingOverlayState extends State<NowPlayingOverlay> {
  final ScrollController _lyricScroll = ScrollController();

  String _loadedTrackId = '';
  String _lyricState = 'loading';
  List<_LyricEntry> _lyrics = const [];
  Map<String, dynamic>? _audioInfo;
  int _retryCount = 0;
  Timer? _retryTimer;

  double? _draggingSeconds;
  int _lastActiveLyricIdx = -1;

  @override
  void initState() {
    super.initState();
    _fetchNowPlaying(force: true);
  }

  @override
  void didUpdateWidget(covariant NowPlayingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playback.trackId != oldWidget.playback.trackId) {
      _retryCount = 0;
      _lastActiveLyricIdx = -1;
      _fetchNowPlaying(force: true);
    } else {
      _syncLyricScroll();
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _lyricScroll.dispose();
    super.dispose();
  }

  Future<void> _fetchNowPlaying({bool force = false}) async {
    final tid = widget.playback.trackId;
    if (tid.isEmpty) {
      if (mounted) {
        setState(() {
          _loadedTrackId = '';
          _lyricState = 'none';
          _lyrics = const [];
          _audioInfo = null;
        });
      }
      return;
    }
    if (!force && _loadedTrackId == tid && _lyricState == 'ready') return;

    final res = await widget.client.sendCommand('nowPlaying');
    if (!mounted) return;
    if (res['ok'] == true && res['data'] is Map) {
      final data = Map<String, dynamic>.from(res['data'] as Map);
      final state = (data['lyricState'] ?? 'none').toString();
      final rawLines = (data['lines'] as List?) ?? const [];
      final parsed = rawLines.whereType<Map>().map((m) {
        return _LyricEntry(
          timeSeconds: (m['t'] as num?)?.toDouble() ?? 0.0,
          text: (m['text'] ?? '').toString(),
          isTranslation: m['tr'] == true,
        );
      }).toList();

      setState(() {
        _loadedTrackId = tid;
        _lyricState = state;
        _lyrics = parsed;
        _audioInfo = data['audio'] is Map ? Map<String, dynamic>.from(data['audio'] as Map) : null;
      });

      // 后端歌词仍在异步解析时，短重试最多 4 次
      if (state == 'loading' && _retryCount < 4) {
        _retryCount++;
        _retryTimer?.cancel();
        _retryTimer = Timer(const Duration(milliseconds: 450), () {
          if (mounted) _fetchNowPlaying(force: true);
        });
      }
    }
  }

  int _computeActiveLyricIndex() {
    if (_lyrics.isEmpty) return -1;
    final pos = _draggingSeconds ?? widget.playback.positionSeconds;
    int active = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      if (_lyrics[i].timeSeconds <= pos + 0.12) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  void _syncLyricScroll() {
    final idx = _computeActiveLyricIndex();
    if (idx >= 0 && idx != _lastActiveLyricIdx && _lyricScroll.hasClients) {
      _lastActiveLyricIdx = idx;
      final target = (idx * 52.0 - 140.0).clamp(0.0, _lyricScroll.position.maxScrollExtent);
      _lyricScroll.animateTo(
        target,
        duration: CelesteMotion.standard,
        curve: CelesteMotion.emphasizedDecel,
      );
    }
  }

  String _formatAudioSpec() {
    final a = _audioInfo;
    if (a == null) return '';
    final parts = <String>[];
    final bits = (a['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (a['sampleRate'] as num?)?.toInt() ?? 0;
    final kbps = (a['kbps'] as num?)?.toInt() ?? 0;
    final ch = (a['channels'] as num?)?.toInt() ?? 0;
    if (bits > 0 && rate > 0) {
      final khz = rate / 1000.0;
      final khzStr = khz == khz.roundToDouble() ? '${khz.toInt()} kHz' : '${khz.toStringAsFixed(1)} kHz';
      parts.add('$bits-bit / $khzStr');
    } else if (rate > 0) {
      parts.add('${(rate / 1000.0).toStringAsFixed(1)} kHz');
    }
    if (kbps > 0) parts.add('$kbps kbps');
    if (ch > 0) parts.add(ch == 2 ? '立体声' : '$ch 声道');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final fill = widget.dynamicFill ?? p.defaultBarFill;
    final accent = widget.dynamicAccent ?? p.accent;
    final pb = widget.playback;
    final duration = pb.durationSeconds > 0 ? pb.durationSeconds : 1.0;
    final position = (_draggingSeconds ?? pb.positionSeconds).clamp(0.0, duration);
    final activeLyricIdx = _computeActiveLyricIndex();
    final specText = _formatAudioSpec();

    return Material(
      color: Colors.transparent,
      child: AnimatedContainer(
        duration: CelesteMotion.emphasized,
        curve: CelesteMotion.standardCurve,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(p.bg, fill, 0.58) ?? p.bg,
              Color.lerp(p.bg, fill, 0.24) ?? p.bg,
              p.bg,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // 顶部控制栏
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    TactilePress(
                      onTap: widget.onClose,
                      child: IconButton(
                        tooltip: '收起播放页',
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 28),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '正在播放',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.5),
                          ),
                          if (pb.album.isNotEmpty)
                            Text(
                              pb.album,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500),
                            ),
                        ],
                      ),
                    ),
                    if (specText.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Text(
                          specText,
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500),
                        ),
                      ),
                    IconButton(
                      tooltip: '播放队列',
                      onPressed: widget.onOpenQueue,
                      icon: const Icon(Icons.queue_music_rounded, color: Colors.white, size: 22),
                    ),
                  ],
                ),
              ),
              // 主体双栏
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 780;
                    final leftPane = _buildLeftControls(p, accent, pb, position, duration);
                    final rightPane = _buildLyricsPane(accent, activeLyricIdx);
                    if (!wide) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            leftPane,
                            const SizedBox(height: 28),
                            SizedBox(height: 360, child: rightPane),
                          ],
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(44, 12, 44, 28),
                      child: Row(
                        children: [
                          Expanded(flex: 5, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: leftPane))),
                          const SizedBox(width: 48),
                          Expanded(flex: 5, child: rightPane),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftControls(
    SymfoniumPalette p,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 封面（切歌时平滑缩放淡入）
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 340, maxHeight: 340),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.42),
                  blurRadius: 32,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: AnimatedSwitcher(
              duration: CelesteMotion.standard,
              switchInCurve: CelesteMotion.emphasizedDecel,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                  child: child,
                ),
              ),
              child: CoverImage(
                key: ValueKey<String>('np_${pb.trackId}'),
                client: widget.client,
                trackId: pb.trackId,
                radius: 18,
                decodeSize: 640,
                palette: p,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        // 歌名 + 收藏
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pb.title.isEmpty ? '未在播放' : pb.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pb.artist.isEmpty ? '—' : pb.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.76), fontSize: 14),
                  ),
                ],
              ),
            ),
            AnimatedFavoriteButton(
              isFavorite: pb.isFavorite,
              activeColor: const Color(0xFFFF6B81),
              inactiveColor: Colors.white70,
              size: 24,
              onPressed: widget.onToggleFavorite,
            ),
          ],
        ),
        const SizedBox(height: 14),
        // 进度条
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: position,
            min: 0,
            max: duration,
            activeColor: accent,
            inactiveColor: Colors.white24,
            onChanged: (v) => setState(() => _draggingSeconds = v),
            onChangeEnd: (v) {
              setState(() => _draggingSeconds = null);
              widget.onSeekSeconds(v);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(fmtDuration(position), style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11.5)),
              Text(fmtDuration(duration), style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11.5)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 主控制按钮
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              tooltip: '随机播放',
              onPressed: () => widget.onCycleOrder('Shuffle'),
              icon: Icon(Icons.shuffle_rounded, color: Colors.white.withValues(alpha: 0.8), size: 22),
            ),
            TactilePress(
              onTap: widget.onPrevious,
              child: IconButton(
                tooltip: '上一曲',
                onPressed: widget.onPrevious,
                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 32),
              ),
            ),
            TactilePress(
              onTap: widget.onTogglePlay,
              pressedScale: 0.9,
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: accent.withValues(alpha: 0.42), blurRadius: 18, offset: const Offset(0, 6)),
                  ],
                ),
                child: IconButton(
                  tooltip: pb.isPlaying ? '暂停' : '播放',
                  onPressed: widget.onTogglePlay,
                  icon: AnimatedPlayPauseIcon(isPlaying: pb.isPlaying, color: Colors.white, size: 32),
                ),
              ),
            ),
            TactilePress(
              onTap: widget.onNext,
              child: IconButton(
                tooltip: '下一曲',
                onPressed: widget.onNext,
                icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 32),
              ),
            ),
            IconButton(
              tooltip: '列表循环',
              onPressed: () => widget.onCycleOrder('RepeatAll'),
              icon: Icon(Icons.repeat_rounded, color: Colors.white.withValues(alpha: 0.8), size: 22),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // 音量条
        Row(
          children: [
            Icon(Icons.volume_down_rounded, color: Colors.white.withValues(alpha: 0.7), size: 19),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                ),
                child: Slider(
                  value: pb.volume.clamp(0, 100),
                  min: 0,
                  max: 100,
                  activeColor: Colors.white.withValues(alpha: 0.88),
                  inactiveColor: Colors.white24,
                  onChanged: widget.onVolumeChanged,
                ),
              ),
            ),
            Icon(Icons.volume_up_rounded, color: Colors.white.withValues(alpha: 0.7), size: 19),
          ],
        ),
      ],
    );
  }

  Widget _buildLyricsPane(Color accent, int activeIdx) {
    if (_lyricState == 'loading') {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: accent)),
            const SizedBox(height: 12),
            Text('正在读取歌词…', style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13)),
          ],
        ),
      );
    }

    if (_lyrics.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lyrics_outlined, color: Colors.white.withValues(alpha: 0.32), size: 44),
            const SizedBox(height: 10),
            Text('当前曲目暂无内嵌或同目录歌词', style: TextStyle(color: Colors.white.withValues(alpha: 0.56), fontSize: 13.5)),
          ],
        ),
      );
    }

    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
        stops: [0.0, 0.1, 0.88, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: _lyricScroll,
        padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 8),
        itemCount: _lyrics.length,
        itemBuilder: (context, i) {
          final line = _lyrics[i];
          final active = i == activeIdx;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => widget.onSeekSeconds(line.timeSeconds),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: AnimatedDefaultTextStyle(
                duration: CelesteMotion.fast,
                curve: CelesteMotion.standardCurve,
                style: TextStyle(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: line.isTranslation ? 0.42 : 0.5),
                  fontSize: active ? 21 : (line.isTranslation ? 14 : 16.5),
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  height: 1.4,
                ),
                child: Text(line.text.isEmpty ? '♪' : line.text),
              ),
            ),
          );
        },
      ),
    );
  }
}
