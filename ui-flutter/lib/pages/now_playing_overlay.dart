import '../models/ui_profile.dart';
import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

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

/// 严格还原 Symfonium 平板横屏默认样式的「正在播放」全屏沉浸页：
/// - 多层封面动态取色弥散光晕背景 + 顶部居中下拉把手
/// - 左侧超大圆形专辑封面（点击或点左下角按钮丝滑切换实时同步歌词）
/// - 右侧顶部：歌名(支持2行) + 红心/更多菜单 + 主题色艺术家 + 浅灰专辑
/// - 右侧中上：可拖拽真实音频波形进度条（对接后端 `waveform`）+ 已播/音质标签/负号剩余时间
/// - 右侧中部：居中 5 键主播控（循环 / 上一曲 / 大号圆形播放键 / 下一曲 / 随机）
/// - 右侧底部：7 枚极简细线功能按钮栏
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
  final VoidCallback onOpenAudioSettings;
  final VoidCallback? onOpenDsp;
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
    required this.onOpenAudioSettings,
    this.onOpenDsp,
    required this.onSeekSeconds,
    required this.onVolumeChanged,
    required this.onCycleOrder,
  });

  @override
  State<NowPlayingOverlay> createState() => _NowPlayingOverlayState();
}

class _NowPlayingOverlayState extends State<NowPlayingOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _discCtrl;

  UiProfile get prefs => UiProfileController.instance.profile;
  void _syncDisc() {
    if (widget.playback.isPlaying &&
        !CelesteMotion.reduced &&
        prefs.nowPlayingCoverRotate) {
      if (!_discCtrl.isAnimating) _discCtrl.repeat();
    } else {
      _discCtrl.stop(canceled: false);
    }
  }

  final ScrollController _lyricScroll = ScrollController();

  String _loadedTrackId = '';
  String _lyricState = 'loading';
  List<_LyricEntry> _lyrics = const [];
  Map<String, dynamic>? _audioInfo;
  List<double> _waveformPeaks = const [];

  int _retryCount = 0;
  Timer? _retryTimer;
  double? _draggingSeconds;
  int _lastActiveLyricIdx = -1;

  bool _showLyricsMode = false;
  bool _showRemainingTime = true;
  bool _showVolumePopup = false;
  String? _toastMessage;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _discCtrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 24));
    _syncDisc();
    _waveformPeaks = _fallbackWaveform(widget.playback.trackId);
    _fetchNowPlaying(force: true);
    _fetchWaveform(widget.playback.trackId);
  }

  @override
  void didUpdateWidget(covariant NowPlayingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDisc();
    if (widget.playback.trackId != oldWidget.playback.trackId) {
      _retryCount = 0;
      _lastActiveLyricIdx = -1;
      _waveformPeaks = _fallbackWaveform(widget.playback.trackId);
      _fetchNowPlaying(force: true);
      _fetchWaveform(widget.playback.trackId);
    } else if (_showLyricsMode) {
      _syncLyricScroll();
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _toastTimer?.cancel();
    _discCtrl.dispose();
    _lyricScroll.dispose();
    super.dispose();
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toastMessage = null);
    });
  }

  List<double> _fallbackWaveform(String seedKey) {
    final rng = math.Random(seedKey.hashCode ^ 0x5F3759DF);
    return List<double>.generate(72, (i) {
      final env = 0.35 + 0.55 * math.sin((i / 72.0) * math.pi);
      return (0.14 + rng.nextDouble() * 0.72 * env).clamp(0.12, 0.96);
    });
  }

  Future<void> _fetchWaveform(String tid) async {
    if (tid.isEmpty) return;
    final res = await widget.client.sendCommand('waveform', {'trackId': tid});
    if (!mounted || tid != widget.playback.trackId) return;
    if (res['ok'] == true && res['data'] is Map) {
      final raw = (res['data']['peaks'] as List?) ?? const [];
      if (raw.isNotEmpty) {
        final sampled = _resamplePeaks(
            raw.map((e) => (e as num).toDouble().abs()).toList(), 72);
        setState(() => _waveformPeaks = sampled);
      }
    }
  }

  List<double> _resamplePeaks(List<double> src, int count) {
    if (src.isEmpty) return _fallbackWaveform(widget.playback.trackId);
    final maxVal = src.fold<double>(0.01, math.max);
    final out = <double>[];
    for (int i = 0; i < count; i++) {
      final start = (i * src.length / count).floor();
      final end = math
          .max(start + 1, ((i + 1) * src.length / count).floor())
          .clamp(1, src.length);
      double peak = 0;
      for (int j = start; j < end; j++) {
        if (src[j] > peak) peak = src[j];
      }
      out.add((peak / maxVal).clamp(0.10, 1.0));
    }
    return out;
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
        _audioInfo = data['audio'] is Map
            ? Map<String, dynamic>.from(data['audio'] as Map)
            : null;
      });

      if (state == 'loading' && _retryCount < 4) {
        _retryCount++;
        _retryTimer?.cancel();
        _retryTimer = Timer(const Duration(milliseconds: 450), () {
          if (mounted) _fetchNowPlaying(force: true);
        });
      }
    }
  }

  Future<void> _runMoreAction(String operation) async {
    final res = await widget.client.sendCommand('more', {
      'operation': operation,
      'trackId': widget.playback.trackId,
    });
    if (!mounted) return;
    if (res['ok'] == true &&
        res['data'] is Map &&
        res['data']['message'] != null) {
      _showToast(res['data']['message'].toString());
    } else if (res['error'] != null) {
      _showToast(res['error'].toString());
    }
  }

  int _computeActiveLyricIndex() {
    if (_lyrics.isEmpty) return -1;
    final pos = _draggingSeconds ?? widget.playback.positionSeconds;
    int active = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      if (_lyrics[i].timeSeconds <= pos + 0.12) {
        if (!_lyrics[i].isTranslation) active = i;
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
      final target = (_lyrics.take(idx).fold<double>(
                  0,
                  (sum, l) =>
                      sum +
                      prefs.lyricLineSpacing +
                      1.4 *
                          (l.isTranslation
                              ? prefs.lyricTranslationSize
                              : prefs.lyricMainSize)) -
              130.0)
          .clamp(0.0, _lyricScroll.position.maxScrollExtent);
      _lyricScroll.animateTo(
        target,
        duration: CelesteMotion.standard,
        curve: CelesteMotion.emphasizedDecel,
      );
    }
  }

  String _qualityCenterLabel() {
    final a = _audioInfo;
    if (a == null) return '无损';
    final bits = (a['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (a['sampleRate'] as num?)?.toInt() ?? 0;
    final kbps = (a['kbps'] as num?)?.toInt() ?? 0;
    if ('$a'.toUpperCase().contains('DSD')) return 'DSD';
    if (bits >= 24 || rate > 48000) {
      final khz = rate / 1000.0;
      final khzStr = khz == khz.roundToDouble()
          ? '${khz.toInt()}kHz'
          : '${khz.toStringAsFixed(1)}kHz';
      return 'Hi-Res · $bits/$khzStr';
    }
    if (bits >= 16 && kbps >= 500) return '无损';
    if (kbps > 0) return '$kbps kbps';
    return '无损';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final fill = !prefs.dynamicNowPlayingColor
        ? p.tonal
        : widget.dynamicFill ?? const Color(0xFF2B6F8C);
    final accent = !prefs.dynamicNowPlayingColor
        ? p.accent
        : widget.dynamicAccent ?? const Color(0xFF6BA6C9);
    final pb = widget.playback;
    final duration = pb.durationSeconds > 0 ? pb.durationSeconds : 1.0;
    final position =
        (_draggingSeconds ?? pb.positionSeconds).clamp(0.0, duration);
    final remaining = (duration - position).clamp(0.0, duration);

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // 1. Symfonium 标志性多层弥散柔光渐变背景
          Positioned.fill(
              child: ImageFiltered(
            imageFilter: ImageFilter.blur(
                sigmaX: prefs.nowPlayingBgBlur, sigmaY: prefs.nowPlayingBgBlur),
            child: AnimatedContainer(
              duration: CelesteMotion.emphasized,
              curve: CelesteMotion.standardCurve,
              decoration: const BoxDecoration(color: Color(0xFF131921)),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.85, 0.72),
                          radius: 1.05,
                          colors: [
                            fill.withValues(alpha: 0.78),
                            fill.withValues(alpha: 0.28),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.95, -0.75),
                          radius: 0.92,
                          colors: [
                            accent.withValues(alpha: 0.42),
                            accent.withValues(alpha: 0.12),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.35, 0.95),
                          radius: 0.78,
                          colors: [
                            Color.lerp(fill, const Color(0xFF7A3852), 0.55)!
                                .withValues(alpha: 0.34),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )),

          // 2. 主体内容
          SafeArea(
            child: Column(
              children: [
                // 顶部居中极简下拉把手（可点击或向下滑动收起）
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onClose,
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) > 150) widget.onClose();
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(top: 12, bottom: 10),
                    alignment: Alignment.center,
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),

                // 左右两栏主体
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 4, 34, 16),
                    child: Row(
                      children: [
                        // 左侧：超大圆形专辑封面 ↔ 实时同步歌词
                        Expanded(
                          flex: 48,
                          child: _buildLeftDiscOrLyrics(p, accent, pb),
                        ),
                        const SizedBox(width: 28),
                        // 右侧：顶部曲目信息 + 波形进度条 + 中部 5 键播控 + 底部 7 键工具栏
                        Expanded(
                          flex: 52,
                          child: _buildRightControlColumn(
                            p: p,
                            accent: accent,
                            pb: pb,
                            position: position,
                            duration: duration,
                            remaining: remaining,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. 轻提示 Toast
          if (_toastMessage != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 76,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(_toastMessage!,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 12.5)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLeftDiscOrLyrics(
      SymfoniumPalette p, Color accent, LivePlaybackState pb) {
    final activeIdx = _computeActiveLyricIndex();
    return Stack(
      children: [
        Center(
          child: AnimatedSwitcher(
            duration: CelesteMotion.standard,
            switchInCurve: CelesteMotion.emphasizedDecel,
            switchOutCurve: CelesteMotion.emphasizedAccel,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: _showLyricsMode
                ? _buildLyricsView(accent, activeIdx)
                : LayoutBuilder(
                    key: ValueKey<String>('disc_${pb.trackId}'),
                    builder: (context, constraints) {
                      final diameter = math
                          .min(constraints.maxWidth * 0.94,
                              constraints.maxHeight * 0.88)
                          .clamp(220.0, 560.0);
                      return TactilePress(
                        onTap: () => setState(() => _showLyricsMode = true),
                        pressedScale: 0.98,
                        child: Container(
                          width: diameter,
                          height: diameter,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                                diameter * prefs.nowPlayingCoverRadius / 100),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 42,
                                spreadRadius: 2,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: RotationTransition(
                              key: const ValueKey('rotating-disc'),
                              turns: prefs.nowPlayingCoverRotate &&
                                      !prefs.reducedMotion
                                  ? _discCtrl
                                  : const AlwaysStoppedAnimation(0),
                              child: CoverImage(
                                client: widget.client,
                                trackId: pb.trackId,
                                size: diameter,
                                circle: prefs.nowPlayingCoverRadius == 50,
                                radius: diameter *
                                    prefs.nowPlayingCoverRadius /
                                    100,
                                decodeSize: 720,
                                palette: p,
                              )),
                        ),
                      );
                    },
                  ),
          ),
        ),
        // 左下角标志性半透明圆形歌词切换按钮
        Positioned(
          left: 4,
          bottom: 8,
          child: TactilePress(
            onTap: () => setState(() => _showLyricsMode = !_showLyricsMode),
            pressedScale: 0.9,
            child: AnimatedContainer(
              duration: CelesteMotion.fast,
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: _showLyricsMode
                    ? accent.withValues(alpha: 0.88)
                    : Colors.white.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _showLyricsMode
                    ? Icons.album_outlined
                    : Icons.subtitles_outlined,
                color: Colors.white,
                size: 19,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _lineText(_LyricEntry line, int i, bool active, Color accent) {
    final align = prefs.lyricCentered ? TextAlign.center : TextAlign.start;
    if (!active || !prefs.lyricKaraoke)
      return Text(line.text.isEmpty ? '♪' : line.text, textAlign: align);
    final end = _lyrics
            .skip(i + 1)
            .where((l) => !l.isTranslation && l.timeSeconds > line.timeSeconds)
            .firstOrNull
            ?.timeSeconds ??
        widget.playback.durationSeconds;
    final elapsed = (_draggingSeconds ?? widget.playback.positionSeconds) -
        line.timeSeconds;
    final chars = line.text.characters;
    final count = (chars.length *
            (elapsed / math.max(.1, end - line.timeSeconds)).clamp(0, 1))
        .ceil();
    return Text.rich(
        TextSpan(children: [
          TextSpan(
              text: chars.take(count).toString(),
              style: TextStyle(color: accent)),
          TextSpan(text: chars.skip(count).toString())
        ]),
        textAlign: align);
  }

  Widget _buildLyricsView(Color accent, int activeIdx) {
    if (_lyricState == 'loading') {
      return Center(
        key: const ValueKey('lyrics_loading'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
                width: 24,
                height: 24,
                child:
                    CircularProgressIndicator(strokeWidth: 2.4, color: accent)),
            const SizedBox(height: 12),
            Text('正在读取歌词…',
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65), fontSize: 13)),
          ],
        ),
      );
    }
    if (_lyrics.isEmpty) {
      return Center(
        key: const ValueKey('lyrics_empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lyrics_outlined,
                color: Colors.white.withValues(alpha: 0.35), size: 44),
            const SizedBox(height: 10),
            Text('当前曲目暂无内嵌或同目录歌词',
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.56),
                    fontSize: 13.5)),
          ],
        ),
      );
    }

    return ShaderMask(
      key: const ValueKey('lyrics_list'),
      shaderCallback: (bounds) => !prefs.lyricFadeDistant
          ? const LinearGradient(colors: [Colors.white, Colors.white])
              .createShader(bounds)
          : const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent
              ],
              stops: [0.0, 0.12, 0.88, 1.0],
            ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: _lyricScroll,
        padding: const EdgeInsets.symmetric(vertical: 72, horizontal: 14),
        itemCount: _lyrics.length,
        itemBuilder: (context, i) {
          final line = _lyrics[i];
          final active = i == activeIdx;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => widget.onSeekSeconds(line.timeSeconds),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: 12, vertical: prefs.lyricLineSpacing / 2),
              child: AnimatedDefaultTextStyle(
                duration: CelesteMotion.fast,
                curve: CelesteMotion.standardCurve,
                style: TextStyle(
                  color: active
                      ? Colors.white
                      : Colors.white
                          .withValues(alpha: line.isTranslation ? 0.4 : 0.5),
                  fontSize: line.isTranslation
                      ? prefs.lyricTranslationSize
                      : prefs.lyricMainSize,
                  fontWeight: prefs.lyricBold && !line.isTranslation
                      ? FontWeight.w700
                      : FontWeight.w400,
                  height: 1.4,
                ),
                child: _lineText(line, i, active, accent),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRightControlColumn({
    required SymfoniumPalette p,
    required Color accent,
    required LivePlaybackState pb,
    required double position,
    required double duration,
    required double remaining,
  }) {
    final progress = (position / duration).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. 顶部歌曲标题 + 红心 + 更多菜单
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'C',
                          style: TextStyle(
                              color: Color(0xFF131921),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          pb.title.isEmpty ? '未在播放' : pb.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    pb.artist.isEmpty ? '未知艺术家' : pb.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color.lerp(accent, Colors.white, 0.25),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    pb.album.isEmpty ? '未知专辑' : pb.album,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.68),
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
            AnimatedFavoriteButton(
              isFavorite: pb.isFavorite,
              activeColor: const Color(0xFFFF6B81),
              inactiveColor: Colors.white.withValues(alpha: 0.85),
              size: 21,
              onPressed: widget.onToggleFavorite,
            ),
            PopupMenuButton<String>(
              tooltip: '更多操作',
              color: const Color(0xFF1F2733),
              icon: Icon(Icons.more_vert_rounded,
                  color: Colors.white.withValues(alpha: 0.82), size: 20),
              onSelected: _runMoreAction,
              itemBuilder: (context) => const [
                PopupMenuItem(
                    value: 'copy',
                    child: Text('复制歌名与艺术家',
                        style: TextStyle(color: Colors.white))),
                PopupMenuItem(
                    value: 'reveal',
                    child:
                        Text('在文件夹中显示', style: TextStyle(color: Colors.white))),
              ],
            ),
          ],
        ),

        const SizedBox(height: 22),

        // 2. Symfonium 标志性音频波形进度条
        _InteractiveWaveformBar(
          peaks: _waveformPeaks,
          progress: progress,
          activeColor: Color.lerp(accent, Colors.white, 0.15)!,
          inactiveColor: Colors.white.withValues(alpha: 0.26),
          onSeekRatioPreview: (ratio) =>
              setState(() => _draggingSeconds = ratio * duration),
          onSeekRatioCommit: (ratio) {
            setState(() => _draggingSeconds = null);
            widget.onSeekSeconds(ratio * duration);
          },
        ),
        const SizedBox(height: 8),
        // 三段时间与音质读数：左已播 · 中无损/Hi-Res · 右负号剩余时间
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              fmtDuration(position),
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.68), fontSize: 11.5),
            ),
            if (prefs.showAudioQualityBadge)
              Text(
                _qualityCenterLabel(),
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.64),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500),
              ),
            GestureDetector(
              onTap: () =>
                  setState(() => _showRemainingTime = !_showRemainingTime),
              child: Text(
                _showRemainingTime
                    ? '-${fmtDuration(remaining)}'
                    : fmtDuration(duration),
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.68),
                    fontSize: 11.5),
              ),
            ),
          ],
        ),

        // 3. 中部留白呼吸区 + 5 键主播控
        const Spacer(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              tooltip: '列表循环',
              onPressed: () {
                widget.onCycleOrder('RepeatAll');
                _showToast('已切换为列表循环');
              },
              icon: Icon(Icons.repeat_rounded,
                  color: Colors.white.withValues(alpha: 0.78), size: 21),
            ),
            TactilePress(
              onTap: widget.onPrevious,
              child: IconButton(
                tooltip: '上一曲',
                onPressed: widget.onPrevious,
                icon: const Icon(Icons.skip_previous_outlined,
                    color: Colors.white, size: 30),
              ),
            ),
            TactilePress(
              onTap: widget.onTogglePlay,
              pressedScale: 0.9,
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: Color.lerp(accent, const Color(0xFF4F88AD), 0.35),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: accent.withValues(alpha: 0.36),
                        blurRadius: 20,
                        offset: const Offset(0, 6)),
                  ],
                ),
                child: IconButton(
                  tooltip: pb.isPlaying ? '暂停' : '播放',
                  onPressed: widget.onTogglePlay,
                  icon: AnimatedPlayPauseIcon(
                      isPlaying: pb.isPlaying, color: Colors.white, size: 32),
                ),
              ),
            ),
            TactilePress(
              onTap: widget.onNext,
              child: IconButton(
                tooltip: '下一曲',
                onPressed: widget.onNext,
                icon: const Icon(Icons.skip_next_outlined,
                    color: Colors.white, size: 30),
              ),
            ),
            IconButton(
              tooltip: '随机播放',
              onPressed: () {
                widget.onCycleOrder('Shuffle');
                _showToast('已切换为随机播放');
              },
              icon: Icon(Icons.shuffle_rounded,
                  color: Colors.white.withValues(alpha: 0.78), size: 21),
            ),
          ],
        ),
        const Spacer(),

        // 可选折叠音量条
        AnimatedSize(
          duration: CelesteMotion.fast,
          curve: CelesteMotion.emphasizedDecel,
          child: _showVolumePopup
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Icon(Icons.volume_down_rounded,
                          color: Colors.white.withValues(alpha: 0.72),
                          size: 18),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5),
                          ),
                          child: Slider(
                            value: pb.volume.clamp(0, 100),
                            min: 0,
                            max: 100,
                            activeColor: accent,
                            inactiveColor: Colors.white24,
                            onChanged: widget.onVolumeChanged,
                          ),
                        ),
                      ),
                      Text('${pb.volume.round()}%',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 11.5)),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),

        // 4. 底部 7 枚细线快捷工具栏（严格对齐参考图）
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _bottomIcon(Icons.bedtime_outlined, '睡眠定时（即将接入）',
                () => _showToast('睡眠定时将在设置页接入')),
            _bottomIcon(Icons.radio_outlined, '音频输出链路', () {
              widget.onClose();
              widget.onOpenAudioSettings();
            }),
            _bottomIcon(Icons.speed_outlined, '音质与采样率详情',
                () => _showToast(_qualityCenterLabel())),
            _bottomIcon(Icons.keyboard_double_arrow_up_rounded, '播放队列',
                widget.onOpenQueue),
            _bottomIcon(
              Icons.lyrics_outlined,
              _showLyricsMode ? '切换回唱片封面' : '查看实时歌词',
              () => setState(() => _showLyricsMode = !_showLyricsMode),
              highlighted: _showLyricsMode,
              accent: accent,
            ),
            _bottomIcon(Icons.graphic_eq_rounded, 'DSP / 参数 EQ', () {
              widget.onClose();
              (widget.onOpenDsp ?? widget.onOpenAudioSettings)();
            }),
            _bottomIcon(
              Icons.volume_up_outlined,
              '音量控制',
              () => setState(() => _showVolumePopup = !_showVolumePopup),
              highlighted: _showVolumePopup,
              accent: accent,
            ),
          ],
        ),
      ],
    );
  }

  Widget _bottomIcon(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    bool highlighted = false,
    Color? accent,
  }) {
    return TactilePress(
      onTap: onTap,
      pressedScale: 0.88,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(
          icon,
          size: 20,
          color: highlighted
              ? (accent ?? Colors.white)
              : Colors.white.withValues(alpha: 0.78),
        ),
      ),
    );
  }
}

/// 可点击、可拖拽的音频波形进度条。
class _InteractiveWaveformBar extends StatefulWidget {
  final List<double> peaks;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double> onSeekRatioPreview;
  final ValueChanged<double> onSeekRatioCommit;

  const _InteractiveWaveformBar({
    required this.peaks,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.onSeekRatioPreview,
    required this.onSeekRatioCommit,
  });

  @override
  State<_InteractiveWaveformBar> createState() =>
      _InteractiveWaveformBarState();
}

class _InteractiveWaveformBarState extends State<_InteractiveWaveformBar> {
  double? _hoverRatio;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(1.0, double.infinity);
        double ratioFrom(Offset local) => (local.dx / width).clamp(0.0, 1.0);

        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) =>
              setState(() => _hoverRatio = ratioFrom(e.localPosition)),
          onExit: (_) => setState(() => _hoverRatio = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) =>
                widget.onSeekRatioCommit(ratioFrom(d.localPosition)),
            onHorizontalDragStart: (d) {
              _dragging = true;
              widget.onSeekRatioPreview(ratioFrom(d.localPosition));
            },
            onHorizontalDragUpdate: (d) {
              if (_dragging)
                widget.onSeekRatioPreview(ratioFrom(d.localPosition));
            },
            onHorizontalDragEnd: (_) {
              if (_dragging) {
                _dragging = false;
                widget.onSeekRatioCommit(widget.progress);
              }
            },
            child: SizedBox(
              height: 36,
              width: double.infinity,
              child: CustomPaint(
                painter: _WaveformPainter(
                  style: UiProfileController.instance.profile.seekBarStyle,
                  peaks: widget.peaks,
                  progress: widget.progress,
                  hoverRatio: _hoverRatio,
                  activeColor: widget.activeColor,
                  inactiveColor: widget.inactiveColor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> peaks;
  final double progress;
  final double? hoverRatio;
  final Color activeColor;
  final Color inactiveColor;

  final String style;
  const _WaveformPainter({
    required this.style,
    required this.peaks,
    required this.progress,
    required this.hoverRatio,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (style != 'waveform') {
      final pen = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      Offset point(double x) => Offset(
          x, size.height / 2 + (style == 'wave' ? 5 * math.sin(x * .22) : 0));
      for (double x = 0; x < size.width; x++) {
        pen.color = x < size.width * progress ? activeColor : inactiveColor;
        canvas.drawLine(point(x), point(x + 1), pen);
      }
      canvas.drawCircle(point((hoverRatio ?? progress) * size.width), 5,
          pen..color = activeColor);
      return;
    }
    if (peaks.isEmpty) return;
    final count = peaks.length;
    final slotW = size.width / count;
    final barW = (slotW * 0.52).clamp(2.0, 4.5);
    final midY = size.height * 0.56;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.fill;
    final inactivePaint = Paint()
      ..color = inactiveColor
      ..style = PaintingStyle.fill;
    final hoverPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < count; i++) {
      final t = (i + 0.5) / count;
      final isPlayed = t <= progress;
      final isNearHover = hoverRatio != null && (t - hoverRatio!).abs() < 0.025;
      final amp = peaks[i].clamp(0.10, 1.0);
      final h = (amp * size.height * (isNearHover ? 0.96 : 0.84))
          .clamp(3.0, size.height);
      final x = i * slotW + (slotW - barW) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(x + barW / 2, midY), width: barW, height: h),
        Radius.circular(barW / 2),
      );
      canvas.drawRRect(rect,
          isNearHover ? hoverPaint : (isPlayed ? activePaint : inactivePaint));
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) {
    return oldDelegate.style != style ||
        oldDelegate.progress != progress ||
        oldDelegate.hoverRatio != hoverRatio ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.peaks != peaks;
  }
}
