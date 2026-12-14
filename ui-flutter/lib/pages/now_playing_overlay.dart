import '../models/ui_profile.dart';
import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../bridge/pipe_client.dart';
import '../models/library_models.dart';
import '../theme/motion_system.dart';
import '../theme/symfonium_theme.dart';
import '../widgets/celeste_seek_bar.dart';
import '../widgets/symfonium_widgets.dart';
import 'dart:io';
import '../models/symfonium_template.dart';
import '../widgets/profile_material.dart';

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
  String? _bgCoverPath;
  bool _qualityExpanded = false;
  bool _shuffleActive = false;
  bool _repeatActive = false;

  @override
  void initState() {
    super.initState();
    _discCtrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 24));
    _syncDisc();
    _waveformPeaks = _fallbackWaveform(widget.playback.trackId);
    _fetchNowPlaying(force: true);
    _fetchWaveform(widget.playback.trackId);
    _checkBgCover(widget.playback.trackId);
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
      _checkBgCover(widget.playback.trackId);
    } else if (_showLyricsMode ||
        prefs.nowPlayingPaneLayout == 'threePaneStudio') {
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

  Future<void> _checkBgCover(String tid) async {
    if (tid.isEmpty) {
      if (mounted && _bgCoverPath != null) {
        setState(() => _bgCoverPath = null);
      }
      return;
    }
    final path = await widget.client.resolveCoverPath(tid, size: 480);
    if (!mounted || tid != widget.playback.trackId) return;
    final valid = path != null && File(path).existsSync();
    final next = valid ? path : null;
    if (next != _bgCoverPath) setState(() => _bgCoverPath = next);
  }

  Map<String, dynamic> _templateVars() {
    final pb = widget.playback;
    final audio = _audioInfo ?? const <String, dynamic>{};
    final duration = pb.durationSeconds > 0 ? pb.durationSeconds : 1.0;
    final position =
        (_draggingSeconds ?? pb.positionSeconds).clamp(0.0, duration);
    return {
      'title': pb.title,
      'artist': pb.artist,
      'album': pb.album,
      'year': audio['year'] ?? '',
      'codec': audio['codec'] ?? '',
      'bitdepth': audio['bitDepth'] ?? '',
      'samplerate': audio['sampleRate'] ?? '',
      'bitrate': audio['kbps'] ?? '',
      'channels': audio['channels'] ?? '',
      'position': fmtDuration(position),
      'duration': fmtDuration(duration),
      'remaining': fmtDuration((duration - position).clamp(0.0, duration)),
      'bool1': 'true',
      'bool2': 'true',
    };
  }

  String _qualityLabel() {
    final template = prefs.qualityBadgeTemplate.trim();
    if (template.isEmpty) return _qualityCenterLabel();
    final rendered = SymfoniumStringFormatter.format(template, _templateVars())
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return rendered.isEmpty ? _qualityCenterLabel() : rendered;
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
          // 1. 五层背景渲染：弥散光晕 / 平面强调色 / 真实封面模糊 / 中心聚光辉光
          Positioned.fill(child: _buildBackground(fill, accent)),
          Positioned.fill(
            child: ProtectionScrim(
              mode: prefs.nowPlayingProtection,
              opacityPercent: prefs.nowPlayingProtectionOpacity,
            ),
          ),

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

                // 主体分舱骨架：双舱切换 / PC 三舱同屏工作台 / 单列竖向居中
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 4, 34, 16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final controlColumn = _buildRightControlColumn(
                          p: p,
                          accent: accent,
                          pb: pb,
                          position: position,
                          duration: duration,
                          remaining: remaining,
                        );
                        final layout = prefs.nowPlayingPaneLayout;
                        if (layout == 'threePaneStudio' &&
                            constraints.maxWidth >= 1080) {
                          return Row(
                            children: [
                              Expanded(
                                flex: 34,
                                child: Center(child: _coverDisc(p, pb)),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                flex: 33,
                                child: _buildLyricsView(
                                    accent, _computeActiveLyricIndex()),
                              ),
                              const SizedBox(width: 24),
                              Expanded(flex: 33, child: controlColumn),
                            ],
                          );
                        }
                        if (layout == 'splitReversed' &&
                            constraints.maxWidth >= 760) {
                          final coverFlex =
                              prefs.nowPlayingLeftPanePercent.round();
                          return Row(
                            children: [
                              Expanded(
                                flex: 100 - coverFlex,
                                child: controlColumn,
                              ),
                              const SizedBox(width: 28),
                              Expanded(
                                flex: coverFlex,
                                child: _buildLeftDiscOrLyrics(p, accent, pb),
                              ),
                            ],
                          );
                        }
                        if (layout == 'centeredStack') {
                          return Column(
                            children: [
                              Expanded(
                                flex: 46,
                                child: _buildLeftDiscOrLyrics(p, accent, pb),
                              ),
                              const SizedBox(height: 12),
                              Expanded(
                                flex: 54,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 620),
                                    child: controlColumn,
                                  ),
                                ),
                              ),
                            ],
                          );
                        }
                        final leftFlex =
                            prefs.nowPlayingLeftPanePercent.round();
                        return Row(
                          children: [
                            Expanded(
                              flex: leftFlex,
                              child: _buildLeftDiscOrLyrics(p, accent, pb),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              flex: 100 - leftFlex,
                              child: controlColumn,
                            ),
                          ],
                        );
                      },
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

  Widget _buildBackground(Color fill, Color accent) {
    switch (prefs.nowPlayingBgStyle) {
      case 'pureBlack':
        return const ColoredBox(color: Color(0xFF000000));
      case 'topGradient':
        final rich = Color.lerp(fill, accent, 0.35)!;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [rich, const Color(0xFF0F1012), const Color(0xFF0F1012)],
              stops: const [0.0, 0.58, 1.0],
            ),
          ),
        );
      case 'flatAccent':
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(fill, const Color(0xFF131921), 0.55)!,
                const Color(0xFF131921),
                Color.lerp(accent, const Color(0xFF10141B), 0.72)!,
              ],
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
        );
      case 'coverBlur':
        final path = _bgCoverPath;
        if (path == null) return _buildVividFallback(fill, accent);
        final sigma = math.max(12.0, prefs.nowPlayingBgBlur);
        return Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: Transform.scale(
                scale: 1.22,
                child: Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stack) =>
                      _buildVividFallback(fill, accent),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: fill.withValues(alpha: 0.25),
              ),
            ),
          ],
        );
      case 'glow':
        final halo = Color.lerp(fill, accent, 0.5)!;
        final haloCenter = switch (prefs.nowPlayingPaneLayout) {
          'splitReversed' => const Alignment(0.72, -0.15),
          'centeredStack' => const Alignment(0.0, -0.5),
          'threePaneStudio' => const Alignment(-0.72, -0.1),
          _ => const Alignment(-0.62, -0.15),
        };
        return DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF030406),
            gradient: RadialGradient(
              center: haloCenter,
              radius: 0.95,
              colors: [
                halo.withValues(alpha: 0.68),
                halo.withValues(alpha: 0.22),
                Colors.transparent,
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
        );
    }
    return _buildAurora(fill, accent);
  }

  Widget _buildVividFallback(Color fill, Color accent) {
    final third = Color.lerp(fill, const Color(0xFF7A3852), 0.5)!;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF0B0E13)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.8, 0.6),
              radius: 1.1,
              colors: [
                fill.withValues(alpha: 0.85),
                fill.withValues(alpha: 0.3),
                Colors.transparent,
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.9, -0.7),
              radius: 1.0,
              colors: [
                accent.withValues(alpha: 0.6),
                accent.withValues(alpha: 0.18),
                Colors.transparent,
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.3, 0.95),
              radius: 0.85,
              colors: [
                third.withValues(alpha: 0.5),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAurora(Color fill, Color accent) {
    return ImageFiltered(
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
    );
  }


  Widget _buildLeftDiscOrLyrics(
      SymfoniumPalette p, Color accent, LivePlaybackState pb) {
    final activeIdx = _computeActiveLyricIndex();
    final overlays = prefs.nowPlayingCoverOverlays;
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
                : _coverDisc(p, pb,
                    onTap: () => setState(() => _showLyricsMode = true)),
          ),
        ),
        if (overlays.contains('lyricsBtn'))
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
        if (overlays.contains('qualityCorner') && !_showLyricsMode)
          Positioned(
            right: 4,
            top: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: Text(
                    _qualityLabel(),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (overlays.contains('favoriteCorner') && !_showLyricsMode)
          Positioned(
            right: 4,
            bottom: 8,
            child: TactilePress(
              onTap: widget.onToggleFavorite,
              pressedScale: 0.9,
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  pb.isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: pb.isFavorite
                      ? const Color(0xFFFF6B81)
                      : Colors.white.withValues(alpha: 0.88),
                  size: 19,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _coverDisc(SymfoniumPalette p, LivePlaybackState pb,
      {VoidCallback? onTap}) {
    return LayoutBuilder(
      key: ValueKey<String>('disc_${pb.trackId}'),
      builder: (context, constraints) {
        final diameter = math
            .min(constraints.maxWidth * 0.94, constraints.maxHeight * 0.88)
            .clamp(220.0, 560.0);
        final coverStyle = prefs.nowPlayingCoverStyle;
        final turns = prefs.nowPlayingCoverRotate && !prefs.reducedMotion
            ? _discCtrl
            : const AlwaysStoppedAnimation<double>(0);
        final shadows = [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 42,
            spreadRadius: 2,
            offset: const Offset(0, 14),
          ),
          if (coverStyle == 'floating3D')
            BoxShadow(
              color: p.accent.withValues(alpha: 0.42),
              blurRadius: 56,
              offset: const Offset(0, 20),
            ),
        ];
        if (coverStyle == 'vinylRecord') {
          return TactilePress(
            onTap: onTap ?? () {},
            pressedScale: 0.98,
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF0B0D11),
                boxShadow: shadows,
              ),
              child: RotationTransition(
                key: const ValueKey('rotating-disc'),
                turns: turns,
                child: CustomPaint(
                  painter: _VinylGroovesPainter(),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: SizedBox(
                          width: diameter * 0.46,
                          height: diameter * 0.46,
                          child: CoverImage(
                            client: widget.client,
                            trackId: pb.trackId,
                            size: diameter * 0.46,
                            circle: true,
                            radius: diameter * 0.23,
                            decodeSize: 720,
                            palette: p,
                          ),
                        ),
                      ),
                      Container(
                        width: diameter * 0.035,
                        height: diameter * 0.035,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF05060A),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return TactilePress(
          onTap: onTap ?? () {},
          pressedScale: 0.98,
          child: Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                  diameter * prefs.nowPlayingCoverRadius / 100),
              boxShadow: shadows,
            ),
            child: RotationTransition(
                key: const ValueKey('rotating-disc'),
                turns: turns,
                child: CoverImage(
                  client: widget.client,
                  trackId: pb.trackId,
                  size: diameter,
                  circle: prefs.nowPlayingCoverRadius == 50,
                  radius: diameter * prefs.nowPlayingCoverRadius / 100,
                  decodeSize: 720,
                  palette: p,
                )),
          ),
        );
      },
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
    final visibleBlocks = [
      for (final id in prefs.nowPlayingVisibleBlocks)
        if (!_isBlockEmpty(id)) id
    ];
    final deckStyle = prefs.nowPlayingDeckStyle;
    final centered = prefs.nowPlayingTextAlign == 'center';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 560;
        Widget block(String id) =>
            _buildBlock(id, accent, pb, position, duration, remaining);
        if (deckStyle == 'doubleCapsule' || deckStyle == 'expressiveBlocks') {
          const titleGroupIds = {
            'topBar',
            'titleBlock',
            'qualityCapsule',
            'extraText'
          };
          final upper = <Widget>[];
          final lower = <Widget>[];
          String? prevUpper;
          String? prevLower;
          for (final id in visibleBlocks) {
            final isUpper = titleGroupIds.contains(id);
            final target = isUpper ? upper : lower;
            final prev = isUpper ? prevUpper : prevLower;
            if (prev != null) {
              target.add(SizedBox(
                  height: prev == 'mainControls' || id == 'mainControls'
                      ? 16
                      : 12));
            }
            target.add(block(id));
            if (isUpper) {
              prevUpper = id;
            } else {
              prevLower = id;
            }
          }
          final capsuleRadius =
              BorderRadius.circular(deckStyle == 'doubleCapsule' ? 26 : 20);
          Widget groupCard(List<Widget> children, {required bool isUpper}) {
            final color = deckStyle == 'doubleCapsule'
                ? Colors.white.withValues(alpha: 0.07)
                : (isUpper ? p.tonal : accent)
                    .withValues(alpha: isUpper ? 0.22 : 0.16);
            if (prefs.surfaceMaterial != 'solid') {
              return ProfileMaterial(
                color: deckStyle == 'doubleCapsule'
                    ? p.surfaceHigh
                    : (isUpper ? p.tonal : accent),
                borderRadius: capsuleRadius,
                interactive: true,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              );
            }
            final card = Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: color,
                borderRadius: capsuleRadius,
                border: Border.all(
                    color: Colors.white.withValues(
                        alpha: deckStyle == 'doubleCapsule' ? 0.12 : 0.08)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            );
            if (deckStyle != 'doubleCapsule') return card;
            return ClipRRect(
              borderRadius: capsuleRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: card,
              ),
            );
          }
          final upperCard = upper.isEmpty
              ? const SizedBox.shrink()
              : groupCard(upper, isUpper: true);
          final lowerCard = lower.isEmpty
              ? const SizedBox.shrink()
              : groupCard(lower, isUpper: false);
          if (compact) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  upperCard,
                  if (upper.isNotEmpty && lower.isNotEmpty)
                    const SizedBox(height: 14),
                  lowerCard,
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              upperCard,
              const Spacer(),
              lowerCard,
            ],
          );
        }
        final children = <Widget>[];
        String? prevRendered;
        for (final id in visibleBlocks) {
          if (prevRendered != null) {
            if (prevRendered == 'mainControls' || id == 'mainControls') {
              children.add(
                  compact ? const SizedBox(height: 18) : const Spacer());
            } else if (prevRendered == 'titleBlock' && id == 'seekBar') {
              children.add(const SizedBox(height: 22));
            } else {
              children.add(const SizedBox(height: 14));
            }
          }
          children.add(block(id));
          prevRendered = id;
        }
        final column = Column(
          crossAxisAlignment:
              centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: children,
        );
        Widget content =
            compact ? SingleChildScrollView(child: column) : column;
        if (deckStyle == 'frostedCard') {
          final cardRadius = BorderRadius.circular(24);
          if (prefs.surfaceMaterial != 'solid') {
            content = ProfileMaterial(
              color: p.surfaceHigh,
              borderRadius: cardRadius,
              interactive: true,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                child: content,
              ),
            );
          } else {
            content = ClipRRect(
              borderRadius: cardRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.07),
                    borderRadius: cardRadius,
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  child: content,
                ),
              ),
            );
          }
        }
        return content;
      },
    );
  }

  String _extraText() => SymfoniumStringFormatter.format(
          prefs.nowPlayingExtraTextTemplate, _templateVars())
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  bool _isBlockEmpty(String id) {
    if (id == 'bottomBar') return prefs.nowPlayingBottomSlots.isEmpty;
    if (id == 'extraText') return _extraText().isEmpty;
    return false;
  }

  Widget _buildBlock(String id, Color accent, LivePlaybackState pb,
      double position, double duration, double remaining) {
    switch (id) {
      case 'topBar':
        return _buildTopBar();
      case 'titleBlock':
        return _buildTitleBlock(accent, pb);
      case 'qualityCapsule':
        return Align(
          alignment: prefs.nowPlayingTextAlign == 'center'
              ? Alignment.center
              : Alignment.centerLeft,
          child: _buildQualityCapsule(),
        );
      case 'seekBar':
        return _buildSeekBlock(accent, position, duration, remaining);
      case 'mainControls':
        return _buildMainControls(accent, pb);
      case 'volumeBar':
        return _volumeSliderRow(accent, pb);
      case 'bottomBar':
        return _buildBottomBar(accent);
      case 'extraText':
        final text = _extraText();
        if (text.isEmpty) return const SizedBox.shrink();
        return Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: prefs.nowPlayingTextAlign == 'center'
              ? TextAlign.center
              : TextAlign.start,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 13,
          ),
        );
    }
    return const SizedBox.shrink();
  }

  Widget _buildTopBar() {
    final raw = SymfoniumStringFormatter.format(
            prefs.topBarTitleTemplate, _templateVars())
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return Row(
      children: [
        Expanded(
          child: Text(
            raw.isEmpty ? '正在播放' : raw,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        IconButton(
          tooltip: '收起播放页',
          onPressed: widget.onClose,
          icon: Icon(Icons.keyboard_arrow_down_rounded,
              color: Colors.white.withValues(alpha: 0.8), size: 26),
        ),
      ],
    );
  }

  Widget _buildTitleBlock(Color accent, LivePlaybackState pb) {
    final scale = prefs.nowPlayingTitleScale;
    final centered = prefs.nowPlayingTextAlign == 'center';
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    var badgeLabel = 'C';
    final audio = _audioInfo;
    if (audio != null) {
      if ('$audio'.toUpperCase().contains('DSD')) {
        badgeLabel = 'DSD';
      } else if (((audio['bitDepth'] as num?) ?? 0) >= 24 ||
          ((audio['sampleRate'] as num?) ?? 0) > 48000) {
        badgeLabel = 'HR';
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment:
                centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: centered
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (prefs.nowPlayingShowTitlePrefixBadge)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        badgeLabel,
                        style: const TextStyle(
                            color: Color(0xFF131921),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      pb.title.isEmpty ? '未在播放' : pb.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: textAlign,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21 * scale,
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
                textAlign: textAlign,
                style: TextStyle(
                  color: Color.lerp(accent, Colors.white, 0.25),
                  fontSize: 14 * scale,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                pb.album.isEmpty ? '未知专辑' : pb.album,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: textAlign,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.68),
                  fontSize: 13.5 * scale,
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
    );
  }

  Widget _buildQualityCapsule() {
    final audio = _audioInfo ?? const <String, dynamic>{};
    final specs = [
      if ((audio['codec'] ?? '').toString().isNotEmpty)
        audio['codec'].toString().toUpperCase(),
      if (audio['bitDepth'] is num) '${audio['bitDepth']}-bit',
      if (audio['sampleRate'] is num) '${audio['sampleRate']}Hz',
      if (audio['kbps'] is num) '${audio['kbps']}kbps',
    ].join(' · ');
    final pill = prefs.qualityCapsulePill;
    final glass = prefs.surfaceMaterial != 'solid';
    final capsule = AnimatedContainer(
        duration: CelesteMotion.fast,
        padding: EdgeInsets.symmetric(
            horizontal: pill ? 12 : 2, vertical: pill ? 5 : 3),
        decoration: BoxDecoration(
          color: pill && !glass ? Colors.white.withValues(alpha: 0.10) : null,
          borderRadius: BorderRadius.circular(999),
          border: pill && !glass
              ? Border.all(color: Colors.white.withValues(alpha: 0.18))
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _qualityLabel(),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.82),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (_qualityExpanded && specs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  specs,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 10.5,
                  ),
                ),
              ),
          ],
        ),
    );
    return TactilePress(
      onTap: () => setState(() => _qualityExpanded = !_qualityExpanded),
      pressedScale: 0.97,
      child: glass && pill
          ? ProfileMaterial(
              color: widget.palette.surfaceHigh,
              borderRadius: BorderRadius.circular(999),
              interactive: true,
              child: capsule,
            )
          : capsule,
    );
  }

  Widget _buildSeekBlock(
      Color accent, double position, double duration, double remaining) {
    final progress = (position / duration).clamp(0.0, 1.0);
    final showInlineQuality = prefs.showAudioQualityBadge &&
        !prefs.nowPlayingVisibleBlocks.contains('qualityCapsule');
    final centered = prefs.nowPlayingTextAlign == 'center';
    final reflection =
        prefs.nowPlayingSeekReflection && prefs.seekBarStyle == 'waveform';
    final seek = CelesteSeekBar(
      peaks: _waveformPeaks,
      progress: progress,
      height: reflection ? 72 : 36,
      showReflection: reflection,
      activeColor: Color.lerp(accent, Colors.white, 0.15)!,
      inactiveColor: Colors.white.withValues(alpha: 0.26),
      onSeekRatioPreview: (ratio) =>
          setState(() => _draggingSeconds = ratio * duration),
      onSeekRatioCommit: (ratio) {
        setState(() => _draggingSeconds = null);
        widget.onSeekSeconds(ratio * duration);
      },
    );
    final positionText = Text(
      fmtDuration(position),
      style: TextStyle(
          color: Colors.white.withValues(alpha: 0.68), fontSize: 11.5),
    );
    final remainingText = GestureDetector(
      onTap: () => setState(() => _showRemainingTime = !_showRemainingTime),
      child: Text(
        _showRemainingTime
            ? '-${fmtDuration(remaining)}'
            : fmtDuration(duration),
        style: TextStyle(
            color: Colors.white.withValues(alpha: 0.68), fontSize: 11.5),
      ),
    );
    if (prefs.nowPlayingTimeInline) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              positionText,
              const SizedBox(width: 10),
              Expanded(child: seek),
              const SizedBox(width: 10),
              remainingText,
            ],
          ),
          if (showInlineQuality)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _inlineQualityBadge(),
            ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        seek,
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            positionText,
            if (showInlineQuality) _inlineQualityBadge(),
            remainingText,
          ],
        ),
      ],
    );
  }

  Widget _inlineQualityBadge() {
    final text = Text(
      _qualityLabel(),
      style: TextStyle(
          color: Colors.white.withValues(alpha: 0.64),
          fontSize: 11.5,
          fontWeight: FontWeight.w500),
    );
    if (!prefs.qualityCapsulePill) return text;
    return TactilePress(
      onTap: () => setState(() => _qualityExpanded = !_qualityExpanded),
      pressedScale: 0.97,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: text,
      ),
    );
  }

  Widget _buildMainControls(Color accent, LivePlaybackState pb) {
    final style = prefs.mainControlButtonStyle;
    Widget sideIcon(IconData icon, String tooltip, VoidCallback onTap,
        {bool active = false}) {
      final button = IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon,
            color: active ? accent : Colors.white.withValues(alpha: 0.78),
            size: 21),
      );
      if (style == 'whiteContrast') {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            button,
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? accent : Colors.transparent,
              ),
            ),
          ],
        );
      }
      return button;
    }

    Widget skipButton(IconData icon, String tooltip, VoidCallback onTap) {
      switch (style) {
        case 'm3Expressive':
          return TactilePress(
            onTap: onTap,
            pressedScale: 0.9,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(16),
              ),
              child: IconButton(
                tooltip: tooltip,
                onPressed: onTap,
                icon: Icon(icon, color: Colors.white, size: 26),
              ),
            ),
          );
        case 'roundedOutline':
          return TactilePress(
            onTap: onTap,
            pressedScale: 0.9,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: accent.withValues(alpha: 0.45), width: 1.2),
              ),
              child: IconButton(
                tooltip: tooltip,
                onPressed: onTap,
                icon: Icon(icon, color: Colors.white, size: 26),
              ),
            ),
          );
        case 'minimalFlat':
          return TactilePress(
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                tooltip: tooltip,
                onPressed: onTap,
                icon: Icon(icon, color: Colors.white, size: 36),
              ),
            ),
          );
      }
      return TactilePress(
        onTap: onTap,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, color: Colors.white, size: 30),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        sideIcon(Icons.repeat_rounded, '列表循环', () {
          widget.onCycleOrder('RepeatAll');
          setState(() => _repeatActive = !_repeatActive);
          _showToast('已切换为列表循环');
        }, active: _repeatActive),
        skipButton(Icons.skip_previous_outlined, '上一曲', widget.onPrevious),
        _mainPlayButton(accent, pb),
        skipButton(Icons.skip_next_outlined, '下一曲', widget.onNext),
        sideIcon(Icons.shuffle_rounded, '随机播放', () {
          widget.onCycleOrder('Shuffle');
          setState(() => _shuffleActive = !_shuffleActive);
          _showToast('已切换为随机播放');
        }, active: _shuffleActive),
      ],
    );
  }

  Widget _mainPlayButton(Color accent, LivePlaybackState pb) {
    switch (prefs.mainControlButtonStyle) {
      case 'whiteContrast':
        return TactilePress(
          onTap: widget.onTogglePlay,
          pressedScale: 0.9,
          child: Container(
            width: 60,
            height: 60,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                    color: Colors.black26,
                    blurRadius: 14,
                    offset: Offset(0, 5)),
              ],
            ),
            child: IconButton(
              tooltip: pb.isPlaying ? '暂停' : '播放',
              onPressed: widget.onTogglePlay,
              icon: AnimatedPlayPauseIcon(
                  isPlaying: pb.isPlaying,
                  color: const Color(0xFF10131A),
                  size: 32),
            ),
          ),
        );
      case 'm3Expressive':
        return TactilePress(
          onTap: widget.onTogglePlay,
          pressedScale: 0.9,
          child: Container(
            width: 86,
            height: 56,
            decoration: BoxDecoration(
              color: Color.lerp(accent, Colors.white, 0.08),
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                    color: accent.withValues(alpha: 0.32),
                    blurRadius: 18,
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
        );
      case 'roundedOutline':
        return TactilePress(
          onTap: widget.onTogglePlay,
          pressedScale: 0.9,
          child: Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                  color: accent.withValues(alpha: 0.65), width: 1.4),
            ),
            child: IconButton(
              tooltip: pb.isPlaying ? '暂停' : '播放',
              onPressed: widget.onTogglePlay,
              icon: AnimatedPlayPauseIcon(
                  isPlaying: pb.isPlaying, color: Colors.white, size: 32),
            ),
          ),
        );
      case 'minimalFlat':
        return TactilePress(
          onTap: widget.onTogglePlay,
          pressedScale: 0.9,
          child: SizedBox(
            width: 60,
            height: 60,
            child: IconButton(
              tooltip: pb.isPlaying ? '暂停' : '播放',
              onPressed: widget.onTogglePlay,
              icon: AnimatedPlayPauseIcon(
                  isPlaying: pb.isPlaying, color: Colors.white, size: 46),
            ),
          ),
        );
    }
    return TactilePress(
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
    );
  }

  Widget _volumeSliderRow(Color accent, LivePlaybackState pb) {
    return Row(
      children: [
        Icon(Icons.volume_down_rounded,
            color: Colors.white.withValues(alpha: 0.72), size: 18),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape:
                  const RoundSliderThumbShape(enabledThumbRadius: 5.5),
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
                color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5)),
      ],
    );
  }

  Widget _buildBottomBar(Color accent) {
    final capsule = prefs.nowPlayingBottomBarCapsule;
    final icons = [
      for (final slot in prefs.nowPlayingBottomSlots) _bottomSlot(slot, accent),
    ];
    Widget iconRow;
    if (capsule) {
      if (prefs.surfaceMaterial != 'solid') {
        iconRow = Center(
          child: ProfileMaterial(
            color: widget.palette.surfaceHigh,
            borderRadius: BorderRadius.circular(999),
            interactive: true,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: icons),
              ),
            ),
          ),
        );
      } else {
        iconRow = Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: icons),
                ),
              ),
            ),
          ),
        );
      }
    } else {
      iconRow = LayoutBuilder(builder: (context, constraints) {
        final natural = icons.length * 48.0;
        if (constraints.maxWidth < natural) {
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: icons),
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: icons,
        );
      });
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSize(
          duration: CelesteMotion.fast,
          curve: CelesteMotion.emphasizedDecel,
          child: _showVolumePopup
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _volumeSliderRow(accent, widget.playback),
                )
              : const SizedBox.shrink(),
        ),
        iconRow,
      ],
    );
  }

  Widget _bottomSlot(String slot, Color accent) {
    switch (slot) {
      case 'sleep':
        return _bottomIcon(Icons.bedtime_outlined, '睡眠定时（即将接入）',
            () => _showToast('睡眠定时将在设置页接入'));
      case 'output':
        return _bottomIcon(Icons.radio_outlined, '音频输出链路', () {
          widget.onClose();
          widget.onOpenAudioSettings();
        });
      case 'quality':
        return _bottomIcon(Icons.speed_outlined, '音质与采样率详情',
            () => _showToast(_qualityLabel()));
      case 'queue':
        return _bottomIcon(Icons.keyboard_double_arrow_up_rounded, '播放队列',
            widget.onOpenQueue);
      case 'lyrics':
        return _bottomIcon(
          Icons.lyrics_outlined,
          _showLyricsMode ? '切换回唱片封面' : '查看实时歌词',
          () => setState(() => _showLyricsMode = !_showLyricsMode),
          highlighted: _showLyricsMode,
          accent: accent,
        );
      case 'dsp':
        return _bottomIcon(Icons.graphic_eq_rounded, 'DSP / 参数 EQ', () {
          widget.onClose();
          (widget.onOpenDsp ?? widget.onOpenAudioSettings)();
        });
      case 'volume':
        return _bottomIcon(
          Icons.volume_up_outlined,
          '音量控制',
          () => setState(() => _showVolumePopup = !_showVolumePopup),
          highlighted: _showVolumePopup,
          accent: accent,
        );
      case 'favorite':
        return _bottomIcon(
          widget.playback.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          '收藏 / 取消收藏',
          widget.onToggleFavorite,
          highlighted: widget.playback.isFavorite,
          accent: const Color(0xFFFF6B81),
        );
    }
    return const SizedBox.shrink();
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

class _VinylGroovesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (double radius = maxRadius * 0.30;
        radius < maxRadius * 0.97;
        radius += 4.5) {
      pen.color = Colors.white
          .withValues(alpha: 0.04 + 0.035 * math.sin(radius * 0.7).abs());
      canvas.drawCircle(center, radius, pen);
    }
    canvas.drawCircle(
        center,
        maxRadius - 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Colors.white.withValues(alpha: 0.14));
  }

  @override
  bool shouldRepaint(covariant _VinylGroovesPainter oldDelegate) => false;
}

