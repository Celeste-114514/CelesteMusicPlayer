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
  final DateTime? sleepEndTime;
  final bool sleepAfterCurrentTrack;
  final VoidCallback? onOpenSleepTimer;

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
    this.sleepEndTime,
    this.sleepAfterCurrentTrack = false,
    this.onOpenSleepTimer,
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
  bool _showAuxLyrics = false;
  double _handleDragDistance = 0;
  Timer? _fallbackSleepTimer;

  // 播放顺序唯一真值源：C# 后台快照（Sequential / ListLoop / TrackLoop / Random / TrackOnce）。
  bool get _shuffleActive => widget.playback.shuffle;
  bool get _repeatActive =>
      widget.playback.repeat || widget.playback.playbackOrder == 'TrackOnce';
  String _lastNonRandomOrder = 'Sequential';

  IconData get _repeatIcon => switch (widget.playback.playbackOrder) {
        'TrackLoop' => Icons.repeat_one_rounded,
        'TrackOnce' => Icons.repeat_one_on_rounded,
        _ => Icons.repeat_rounded,
      };

  String get _repeatTooltip => switch (widget.playback.playbackOrder) {
        'TrackLoop' => '单曲循环',
        'TrackOnce' => '单曲播放',
        _ => '列表循环',
      };

  static String _orderLabel(String order) => switch (order) {
        'Sequential' => '顺序播放',
        'ListLoop' => '列表循环',
        'TrackLoop' => '单曲循环',
        'TrackOnce' => '单曲播放',
        'Random' => '随机播放',
        _ => '顺序播放',
      };

  @override
  void initState() {
    super.initState();
    _discCtrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 24));
    _syncDisc();
    _fetchNowPlaying(force: true);
    _fetchWaveform(widget.playback.trackId);
    _checkBgCover(widget.playback.trackId);
    UiProfileController.instance.addListener(_onProfileChanged);
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant NowPlayingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDisc();
    if (widget.playback.trackId != oldWidget.playback.trackId) {
      _retryCount = 0;
      _lastActiveLyricIdx = -1;
      _waveformPeaks = const [];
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
    _fallbackSleepTimer?.cancel();
    _discCtrl.dispose();
    _lyricScroll.dispose();
    UiProfileController.instance.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toastMessage = null);
    });
  }

  /// 睡眠定时入口：宿主传入回调时交给主界面统一管理；
  /// 独立预览/单测未传回调时使用内置轻量定时器兜底。
  void _openSleepTimer() {
    final open = widget.onOpenSleepTimer;
    if (open != null) {
      open();
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('睡眠定时'),
        children: [
          for (final minutes in const [15, 30, 45, 60, 90])
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext);
                _fallbackSleepTimer?.cancel();
                _fallbackSleepTimer = Timer(Duration(minutes: minutes), () {
                  _fallbackSleepTimer = null;
                  widget.client.sendCommand('pause');
                });
                setState(() {});
                _showToast('睡眠定时：$minutes 分钟后暂停');
              },
              child: Text('$minutes 分钟后暂停'),
            ),
          if (_fallbackSleepTimer != null)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext);
                _fallbackSleepTimer?.cancel();
                _fallbackSleepTimer = null;
                setState(() {});
                _showToast('已取消睡眠定时');
              },
              child: const Text('取消定时'),
            ),
        ],
      ),
    );
  }

  // 无真实波形数据时不再编造随机柱状波形，由进度条降级为干净细线。
  bool get _hasRealWaveform => _waveformPeaks.isNotEmpty;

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
    if (src.isEmpty) return const [];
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
    if (a == null) return '—';
    final bits = (a['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (a['sampleRate'] as num?)?.toInt() ?? 0;
    final kbps = (a['kbps'] as num?)?.toInt() ?? 0;
    if ('$a'.toUpperCase().contains('DSD')) return 'DSD';
    if (bits >= 24 && rate >= 96000) {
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

  void _cycleLyricsSide() {
    final current = prefs.nowPlayingLyricsSide;
    final next = current == 'right'
        ? 'left'
        : current == 'left'
            ? 'hidden'
            : 'right';
    UiProfileController.instance.patch({'nowPlayingLyricsSide': next});
    if (mounted) setState(() {});
  }

  void _toggleSamsungLyricsSide() {
    final next = prefs.nowPlayingLyricsSide == 'right' ? 'left' : 'right';
    UiProfileController.instance.patch({'nowPlayingLyricsSide': next});
    if (mounted) setState(() {});
  }

  void _toggleShufflePlayback() {
    final current = widget.playback.playbackOrder;
    if (current == 'Random') {
      final restore =
          _lastNonRandomOrder.isEmpty ? 'Sequential' : _lastNonRandomOrder;
      widget.onCycleOrder(restore);
      _showToast('已切换为${_orderLabel(restore)}');
    } else {
      _lastNonRandomOrder = current.isEmpty ? 'Sequential' : current;
      widget.onCycleOrder('Random');
      _showToast('已切换为随机播放');
    }
  }

  void _toggleRepeatPlayback() {
    final next = switch (widget.playback.playbackOrder) {
      'Sequential' => 'ListLoop',
      'ListLoop' => 'TrackLoop',
      'TrackLoop' => 'TrackOnce',
      'TrackOnce' => 'Sequential',
      _ => 'ListLoop',
    };
    widget.onCycleOrder(next);
    _showToast('已切换为${_orderLabel(next)}');
  }

  void _openDspSettings() {
    widget.onClose();
    (widget.onOpenDsp ?? widget.onOpenAudioSettings)();
  }

  void _openAudioDeviceSettings() {
    widget.onClose();
    widget.onOpenAudioSettings();
  }

  void _toggleStyledVolume() {
    setState(() {
      _showVolumePopup = !_showVolumePopup;
      if (_showVolumePopup) _qualityExpanded = false;
    });
  }

  void _toggleStyledQuality() {
    setState(() {
      _qualityExpanded = !_qualityExpanded;
      if (_qualityExpanded) _showVolumePopup = false;
    });
  }

  String _khzText(int rate) {
    if (rate <= 0) return '';
    final value = rate / 1000.0;
    return value == value.roundToDouble()
        ? '${value.toInt()}kHz'
        : '${value.toStringAsFixed(1)}kHz';
  }

  String _styledQualityLabel({bool compact = false}) {
    final audio = _audioInfo;
    if (audio == null) return '—';
    if ('$audio'.toUpperCase().contains('DSD')) {
      return compact ? 'DSD' : 'DSD · Hi-Res';
    }
    final codec = (audio['codec'] ?? '').toString().trim().toUpperCase();
    final bits = (audio['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (audio['sampleRate'] as num?)?.toInt() ?? 0;
    final kbps = (audio['kbps'] as num?)?.toInt() ?? 0;
    final khz = _khzText(rate);
    final hiRes = bits >= 24 && rate >= 96000;
    if (codec.isNotEmpty) {
      if (bits > 0 && khz.isNotEmpty) {
        return compact ? '$codec · $khz' : '$codec $bits/$khz';
      }
      if (khz.isNotEmpty) return '$codec · $khz';
      return codec;
    }
    if (hiRes) {
      return bits > 0 && khz.isNotEmpty ? 'Hi-Res $bits/$khz' : 'Hi-Res';
    }
    if (bits >= 16 && kbps >= 500) return '无损';
    if (kbps > 0) return '$kbps kbps';
    return '无损';
  }

  String _stellarQualityBadge() {
    final audio = _audioInfo;
    if (audio == null) return 'CELESTE AUDIO';
    final upper = '$audio'.toUpperCase();
    final codec = (audio['codec'] ?? '').toString().trim().toUpperCase();
    final bits = (audio['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (audio['sampleRate'] as num?)?.toInt() ?? 0;
    final khz = _khzText(rate);
    final hiRes = (bits >= 24 && rate >= 96000) || upper.contains('DSD');
    if (upper.contains('DSD')) return 'DSD ✦ HI-RES';
    final spec = bits > 0 && khz.isNotEmpty
        ? '$bits/$khz'
        : khz.isNotEmpty
            ? khz
            : bits > 0
                ? '$bits-bit'
                : '';
    if (codec.isNotEmpty) {
      final tag = hiRes ? 'HI-RES' : 'LOSSLESS';
      return spec.isEmpty ? '$codec ✦ $tag' : '$codec ✦ $spec';
    }
    if (hiRes) {
      return spec.isEmpty ? '✦ HI-RES ✦' : '✦ HI-RES ✦ $spec';
    }
    return '✦ LOSSLESS ✦';
  }

  String _styledAudioSpecs() {
    final audio = _audioInfo;
    if (audio == null) return '暂无实时音频信息';
    final parts = <String>[];
    final codec = (audio['codec'] ?? '').toString().trim();
    if (codec.isNotEmpty) parts.add(codec.toUpperCase());
    final bits = (audio['bitDepth'] as num?)?.toInt() ?? 0;
    if (bits > 0) parts.add('$bits-bit');
    final rate = (audio['sampleRate'] as num?)?.toInt() ?? 0;
    if (rate > 0) {
      final value = rate / 1000.0;
      parts.add(value == value.roundToDouble()
          ? '${value.toInt()}kHz'
          : '${value.toStringAsFixed(1)}kHz');
    }
    final kbps = (audio['kbps'] as num?)?.toInt() ?? 0;
    if (kbps > 0) parts.add('$kbps kbps');
    final channels = (audio['channels'] as num?)?.toInt() ?? 0;
    if (channels > 0) parts.add(channels == 2 ? '立体声' : '$channels 声道');
    return parts.isEmpty ? '无损音频' : parts.join(' · ');
  }

  Widget _styledIconButton(
    IconData icon,
    String tooltip,
    VoidCallback? onTap, {
    Color? color,
    double iconSize = 21,
    double tapSize = 40,
    bool active = false,
    Color? activeColor,
    Color? background,
    Color? borderColor,
  }) {
    final effective = active
        ? (activeColor ?? Colors.white)
        : (color ?? Colors.white.withValues(alpha: 0.86));
    final bg = background ??
        (active
            ? (activeColor ?? Colors.white).withValues(alpha: 0.16)
            : Colors.transparent);
    return TactilePress(
      onTap: onTap,
      pressedScale: 0.88,
      child: Tooltip(
        message: tooltip,
        child: Container(
          width: tapSize,
          height: tapSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: borderColor == null ? null : Border.all(color: borderColor),
          ),
          child: Icon(icon, color: effective, size: iconSize),
        ),
      ),
    );
  }

  Widget _styledTextButton(
    String label,
    String tooltip,
    VoidCallback onTap, {
    Color? color,
    Color? background,
    double fontSize = 12,
    EdgeInsets padding =
        const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
  }) {
    return TactilePress(
      onTap: onTap,
      pressedScale: 0.95,
      child: Tooltip(
        message: tooltip,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: background ?? Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color ?? Colors.white.withValues(alpha: 0.88),
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _styledPill(
    String label, {
    Color? background,
    Color? borderColor,
    Color? textColor,
    double fontSize = 11.5,
    EdgeInsets padding =
        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: background ?? Colors.black.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
            color: borderColor ?? Colors.white.withValues(alpha: 0.14)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: textColor ?? Colors.white.withValues(alpha: 0.88),
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          height: 1.15,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _styledCover(
    SymfoniumPalette p,
    LivePlaybackState pb, {
    required double side,
    required double radius,
    List<BoxShadow>? shadows,
    int decodeSize = 720,
  }) {
    if (!side.isFinite || side <= 0) return const SizedBox.shrink();
    final borderRadius = BorderRadius.circular(radius);
    return SizedBox(
      width: side,
      height: side,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: shadows ??
              [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.42),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                )
              ],
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: CoverImage(
            client: widget.client,
            trackId: pb.trackId,
            palette: p,
            radius: 0,
            decodeSize: decodeSize,
          ),
        ),
      ),
    );
  }

  Widget _styledPlayButton({
    required LivePlaybackState pb,
    required Color background,
    required Color iconColor,
    required double width,
    required double height,
    required BorderRadius borderRadius,
    double iconSize = 30,
    List<BoxShadow>? shadows,
  }) {
    return TactilePress(
      onTap: widget.onTogglePlay,
      pressedScale: 0.9,
      child: Tooltip(
        message: pb.isPlaying ? '暂停' : '播放',
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: background,
            borderRadius: borderRadius,
            boxShadow: shadows,
          ),
          alignment: Alignment.center,
          child: AnimatedPlayPauseIcon(
            isPlaying: pb.isPlaying,
            color: iconColor,
            size: iconSize,
          ),
        ),
      ),
    );
  }

  Widget _styledMoreButton({
    Color iconColor = const Color(0xD9FFFFFF),
    double iconSize = 20,
  }) {
    return PopupMenuButton<String>(
      tooltip: '更多操作',
      padding: EdgeInsets.zero,
      color: const Color(0xFF1F2733),
      onSelected: _runMoreAction,
      itemBuilder: (context) => const [
        PopupMenuItem(
            value: 'copy',
            child: Text('复制歌名与艺术家', style: TextStyle(color: Colors.white))),
        PopupMenuItem(
            value: 'reveal',
            child: Text('在文件夹中显示', style: TextStyle(color: Colors.white))),
      ],
      child: SizedBox(
        width: 38,
        height: 38,
        child: Icon(Icons.more_horiz_rounded, color: iconColor, size: iconSize),
      ),
    );
  }

  Widget _styledVolumePopup(Color accent) {
    return Container(
      width: 230,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF15181D),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 24,
            offset: const Offset(0, 10),
          )
        ],
      ),
      child: _volumeSliderRow(accent, widget.playback),
    );
  }

  Widget _styledAudioInfoPanel(Color accent) {
    return Container(
      width: 252,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF12151A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 26,
            offset: const Offset(0, 12),
          )
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.high_quality_rounded,
                size: 18, color: Color.lerp(accent, Colors.white, 0.32)),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('音频信息',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700)),
            ),
            GestureDetector(
              onTap: _toggleStyledQuality,
              child: Icon(Icons.close_rounded,
                  size: 17, color: Colors.white.withValues(alpha: 0.6)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(_styledAudioSpecs(),
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.74),
                  fontSize: 12.5,
                  height: 1.4)),
        ],
      ),
    );
  }

  Widget _styledToastLayer(double bottom) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: bottom,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(_toastMessage!,
              style: const TextStyle(color: Colors.white, fontSize: 12.5)),
        ),
      ),
    );
  }

  Widget _buildStyledOverlay({
    required String style,
    required SymfoniumPalette p,
    required Color fill,
    required Color accent,
    required LivePlaybackState pb,
    required double position,
    required double duration,
    required double remaining,
  }) {
    switch (style) {
      case 'tidal':
        return _buildTidalOverlay(
            p, fill, accent, pb, position, duration, remaining);
      case 'samsungMusic':
        return _buildSamsungOverlay(
            p, fill, accent, pb, position, duration, remaining);
      case 'stellarMaterial':
        return _buildStellarOverlay(
            p, fill, accent, pb, position, duration, remaining);
      case 'spotie':
        return _buildSpotieOverlay(
            p, fill, accent, pb, position, duration, remaining);
      case 'qobuz':
        return _buildQobuzOverlay(
            p, fill, accent, pb, position, duration, remaining);
    }
    return _buildTidalOverlay(
        p, fill, accent, pb, position, duration, remaining);
  }

  Widget _buildTidalOverlay(
    SymfoniumPalette p,
    Color fill,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
    double remaining,
  ) {
    final side = prefs.nowPlayingLyricsSide;
    final activeIdx = _computeActiveLyricIndex();
    final base = Color.lerp(fill, const Color(0xFF0B0D11), 0.35)!;
    final deep = Color.lerp(base, Colors.black, 0.46)!;
    final lyricAccent = Color.lerp(accent, Colors.white, 0.18)!;
    final coverShadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.55),
        blurRadius: 36,
        offset: const Offset(0, 14),
      )
    ];
    final background = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: deep.withValues(alpha: 1.0)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(base, Colors.white, 0.04)!, base, deep],
            ),
          ),
        ),
        Positioned(
          top: -150,
          right: -100,
          child: Container(
            width: 470,
            height: 470,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                accent.withValues(alpha: 0.22),
                Colors.transparent,
              ]),
            ),
          ),
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(child: background),
        Positioned.fill(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, root) {
              final narrow = root.maxWidth < 680;
              if (narrow) {
                final coverSide =
                    math.max(0.0, math.min(root.maxWidth - 48, 260.0));
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 34, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _tidalTopBar(side),
                      const SizedBox(height: 12),
                      if (side == 'hidden')
                        Center(
                          child: _styledCover(p, pb,
                              side: coverSide, radius: 4, shadows: coverShadow),
                        )
                      else ...[
                        Center(
                          child: _styledCover(p, pb,
                              side: coverSide, radius: 4, shadows: coverShadow),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 240,
                          child: _buildLyricsView(lyricAccent, activeIdx),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _tidalCompactDock(accent, pb, position, duration),
                    ],
                  ),
                );
              }

              Widget coverPane() => LayoutBuilder(builder: (context, c) {
                    final sideLen = math.max(
                        0.0, math.min(c.maxWidth * 0.94, c.maxHeight * 0.90));
                    return Center(
                      child: _styledCover(p, pb,
                          side: sideLen, radius: 4, shadows: coverShadow),
                    );
                  });
              Widget lyricsPane() => _buildLyricsView(lyricAccent, activeIdx);
              Widget hiddenCover() => LayoutBuilder(builder: (context, c) {
                    final sideLen = math.max(
                        0.0, math.min(c.maxWidth * 0.58, c.maxHeight * 0.94));
                    return Center(
                      child: _styledCover(p, pb,
                          side: sideLen, radius: 4, shadows: coverShadow),
                    );
                  });

              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 32, 22, 6),
                  child: _tidalTopBar(side),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 10),
                    child: side == 'hidden'
                        ? hiddenCover()
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: side == 'left'
                                ? [
                                    Expanded(flex: 48, child: lyricsPane()),
                                    const SizedBox(width: 26),
                                    Expanded(flex: 52, child: coverPane()),
                                  ]
                                : [
                                    Expanded(flex: 52, child: coverPane()),
                                    const SizedBox(width: 26),
                                    Expanded(flex: 48, child: lyricsPane()),
                                  ],
                          ),
                  ),
                ),
                _tidalDock(accent, pb, position, duration),
              ]);
            }),
          ),
        ),
        if (_qualityExpanded)
          Positioned(
              right: 24, bottom: 108, child: _styledAudioInfoPanel(accent)),
        if (_showVolumePopup)
          Positioned(right: 24, bottom: 108, child: _styledVolumePopup(accent)),
        if (_toastMessage != null) _styledToastLayer(112),
      ]),
    );
  }

  Widget _tidalTopBar(String side) {
    final sideLabel = side == 'left'
        ? '左侧'
        : side == 'hidden'
            ? '隐藏'
            : '右侧';
    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          _styledTextButton(
            '歌词（左 / 右 / 关）',
            '当前歌词：$sideLabel，点击切换',
            _cycleLyricsSide,
            background: Colors.white.withValues(alpha: 0.10),
          ),
          _styledTextButton('播放队列', '播放队列', widget.onOpenQueue),
        ],
      ),
    );
  }

  Widget _tidalDock(
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
  ) {
    return Container(
      height: 84,
      margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.06),
            Colors.black.withValues(alpha: 0.36),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(children: [
        Expanded(flex: 3, child: _tidalInfoSection(pb)),
        const SizedBox(width: 14),
        Expanded(
            flex: 5,
            child: _tidalTransportSection(accent, pb, position, duration)),
        const SizedBox(width: 14),
        Expanded(flex: 3, child: _tidalRightSection(accent)),
      ]),
    );
  }

  Widget _tidalInfoSection(LivePlaybackState pb) {
    return Row(children: [
      Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pb.title.isEmpty ? '未在播放' : pb.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              pb.artist.isEmpty ? '未知艺术家' : pb.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 12,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
      _styledIconButton(
        pb.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        '收藏 / 取消收藏',
        widget.onToggleFavorite,
        tapSize: 32,
        iconSize: 19,
        color: pb.isFavorite
            ? const Color(0xFFFF5A7A)
            : Colors.white.withValues(alpha: 0.82),
      ),
      _styledMoreButton(
          iconColor: Colors.white.withValues(alpha: 0.82), iconSize: 19),
    ]);
  }

  Widget _tidalTransportSection(
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
  ) {
    final progress = (position / duration).clamp(0.0, 1.0);
    final timeStyle =
        TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 11);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _styledIconButton(
              Icons.shuffle_rounded,
              '随机播放',
              _toggleShufflePlayback,
              tapSize: 30,
              iconSize: 18,
              active: _shuffleActive,
              activeColor: accent,
            ),
            _styledIconButton(
              Icons.skip_previous_rounded,
              '上一曲',
              widget.onPrevious,
              tapSize: 30,
              iconSize: 22,
            ),
            const SizedBox(width: 4),
            _styledPlayButton(
              pb: pb,
              background: Colors.white,
              iconColor: const Color(0xFF0B0D11),
              width: 36,
              height: 36,
              borderRadius: BorderRadius.circular(18),
              iconSize: 24,
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.30),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                )
              ],
            ),
            const SizedBox(width: 4),
            _styledIconButton(
              Icons.skip_next_rounded,
              '下一曲',
              widget.onNext,
              tapSize: 30,
              iconSize: 22,
            ),
            _styledIconButton(
              _repeatIcon,
              _repeatTooltip,
              _toggleRepeatPlayback,
              tapSize: 30,
              iconSize: 18,
              active: _repeatActive,
              activeColor: accent,
            ),
          ]),
        ),
        const SizedBox(height: 3),
        Row(children: [
          Text(fmtDuration(position), style: timeStyle),
          const SizedBox(width: 8),
          Expanded(
            child: _StyledSeekBar(
              progress: progress,
              height: 18,
              trackHeight: 2,
              activeColor: Colors.white,
              inactiveColor: Colors.white.withValues(alpha: 0.26),
              thumbColor: Colors.white,
              thumbRadius: 0,
              onPreview: (ratio) =>
                  setState(() => _draggingSeconds = ratio * duration),
              onCommit: (ratio) {
                setState(() => _draggingSeconds = null);
                widget.onSeekSeconds(ratio * duration);
              },
            ),
          ),
          const SizedBox(width: 8),
          Text(fmtDuration(duration), style: timeStyle),
        ]),
      ],
    );
  }

  Widget _tidalRightSection(Color accent) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _styledIconButton(
          Icons.queue_music_rounded,
          '播放队列',
          widget.onOpenQueue,
          tapSize: 32,
          iconSize: 20,
        ),
        _styledIconButton(
          Icons.volume_up_outlined,
          '音量',
          _toggleStyledVolume,
          tapSize: 32,
          iconSize: 20,
          active: _showVolumePopup,
          activeColor: accent,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: TactilePress(
            onTap: _toggleStyledQuality,
            pressedScale: 0.96,
            child: Tooltip(
              message: '音频信息',
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: _styledPill(
                  _styledQualityLabel(),
                  background: Colors.black.withValues(alpha: 0.42),
                  borderColor: Colors.white.withValues(alpha: 0.18),
                  textColor: Colors.white.withValues(alpha: 0.92),
                  fontSize: 11,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tidalCompactDock(
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tidalInfoSection(pb),
          const SizedBox(height: 8),
          _tidalTransportSection(accent, pb, position, duration),
          const SizedBox(height: 8),
          Row(children: [
            _styledIconButton(
              Icons.queue_music_rounded,
              '播放队列',
              widget.onOpenQueue,
              tapSize: 32,
              iconSize: 19,
            ),
            _styledIconButton(
              Icons.volume_up_outlined,
              '音量',
              _toggleStyledVolume,
              tapSize: 32,
              iconSize: 19,
              active: _showVolumePopup,
              activeColor: accent,
            ),
            const Spacer(),
            Flexible(
              child: TactilePress(
                onTap: _toggleStyledQuality,
                pressedScale: 0.96,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: _styledPill(
                    _styledQualityLabel(),
                    background: Colors.black.withValues(alpha: 0.42),
                    borderColor: Colors.white.withValues(alpha: 0.18),
                    textColor: Colors.white.withValues(alpha: 0.92),
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _buildSamsungOverlay(
    SymfoniumPalette p,
    Color fill,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
    double remaining,
  ) {
    final activeIdx = _computeActiveLyricIndex();
    final side = prefs.nowPlayingLyricsSide;
    final glow = Color.lerp(fill, accent, 0.28)!;
    final mid = Color.lerp(fill, const Color(0xFF080A0E), 0.72)!;
    final deepColor = Color.lerp(fill, const Color(0xFF040507), 0.90)!;
    final coverShadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.52),
        blurRadius: 34,
        spreadRadius: 1,
        offset: const Offset(0, 14),
      )
    ];
    final background = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: deepColor.withValues(alpha: 1.0)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.12, -0.28),
              radius: 1.12,
              colors: [
                glow.withValues(alpha: 0.66),
                mid,
                deepColor,
              ],
              stops: const [0.0, 0.62, 1.0],
            ),
          ),
        ),
        Positioned(
          left: -110,
          bottom: -150,
          child: Container(
            width: 440,
            height: 440,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                accent.withValues(alpha: 0.16),
                Colors.transparent,
              ]),
            ),
          ),
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(child: background),
        Positioned.fill(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, root) {
              if (root.maxWidth < 680) {
                final coverSide =
                    math.max(0.0, math.min(root.maxWidth - 44, 230.0));
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 32, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _samsungTopBar(accent),
                      const SizedBox(height: 12),
                      Center(
                        child: _styledCover(p, pb,
                            side: coverSide, radius: 20, shadows: coverShadow),
                      ),
                      const SizedBox(height: 12),
                      _samsungTrackText(pb, dense: true),
                      const SizedBox(height: 8),
                      _samsungActionRow(pb),
                      const SizedBox(height: 8),
                      _samsungSeekBlock(pb, position, duration),
                      const SizedBox(height: 8),
                      _samsungTransportRow(accent, pb),
                      if (side != 'hidden') ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 300,
                          child: _samsungLyricsPane(accent, activeIdx),
                        ),
                      ],
                    ],
                  ),
                );
              }

              final lyrics = _samsungLyricsPane(accent, activeIdx);
              final controls =
                  _samsungCoverControls(p, accent, pb, position, duration);
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 30, 16, 4),
                  child: _samsungTopBar(accent),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 4, 24, 14),
                    child: side == 'hidden'
                        ? controls
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: side == 'right'
                                ? [
                                    Expanded(flex: 54, child: controls),
                                    const SizedBox(width: 24),
                                    Expanded(flex: 46, child: lyrics),
                                  ]
                                : [
                                    Expanded(flex: 46, child: lyrics),
                                    const SizedBox(width: 24),
                                    Expanded(flex: 54, child: controls),
                                  ],
                          ),
                  ),
                ),
              ]);
            }),
          ),
        ),
        if (_showVolumePopup)
          Positioned(right: 22, top: 52, child: _styledVolumePopup(accent)),
        if (_toastMessage != null) _styledToastLayer(96),
      ]),
    );
  }

  Widget _samsungTopBar(Color accent) {
    final toLeft = prefs.nowPlayingLyricsSide == 'right';
    return Row(children: [
      const Spacer(),
      _styledIconButton(
        Icons.swap_horiz_rounded,
        toLeft ? '歌词切到左侧' : '歌词切到右侧',
        _toggleSamsungLyricsSide,
        tapSize: 36,
        iconSize: 20,
      ),
      _styledIconButton(
        Icons.volume_up_outlined,
        '音量',
        _toggleStyledVolume,
        tapSize: 36,
        iconSize: 20,
        active: _showVolumePopup,
        activeColor: accent,
      ),
      _styledIconButton(
        Icons.graphic_eq_rounded,
        '音效均衡器 DSP',
        _openDspSettings,
        tapSize: 36,
        iconSize: 20,
      ),
      _styledMoreButton(
          iconColor: Colors.white.withValues(alpha: 0.84), iconSize: 20),
    ]);
  }

  Widget _samsungTrackText(LivePlaybackState pb, {bool dense = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          pb.title.isEmpty ? '未在播放' : pb.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: dense ? 22 : 25,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          pb.artist.isEmpty ? '未知艺术家' : pb.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 14,
            fontWeight: FontWeight.w500,
            height: 1.2,
          ),
        ),
      ],
    );
  }

  Widget _samsungActionRow(LivePlaybackState pb) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _styledIconButton(
          Icons.queue_music_rounded,
          '播放队列',
          widget.onOpenQueue,
          tapSize: 38,
          iconSize: 22,
        ),
        _styledIconButton(
          pb.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          '收藏 / 取消收藏',
          widget.onToggleFavorite,
          tapSize: 38,
          iconSize: 22,
          color: pb.isFavorite
              ? const Color(0xFFFF6B81)
              : Colors.white.withValues(alpha: 0.86),
        ),
        _styledIconButton(
          Icons.add_rounded,
          'DSP / 音效',
          _openDspSettings,
          tapSize: 38,
          iconSize: 24,
        ),
      ],
    );
  }

  Widget _samsungSeekBlock(
      LivePlaybackState pb, double position, double duration) {
    final progress = (position / duration).clamp(0.0, 1.0);
    final timeStyle =
        TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 11.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StyledSeekBar(
          progress: progress,
          height: 24,
          trackHeight: 2.5,
          activeColor: Colors.white,
          inactiveColor: Colors.white.withValues(alpha: 0.26),
          thumbColor: Colors.white,
          thumbRadius: 5,
          onPreview: (ratio) =>
              setState(() => _draggingSeconds = ratio * duration),
          onCommit: (ratio) {
            setState(() => _draggingSeconds = null);
            widget.onSeekSeconds(ratio * duration);
          },
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(fmtDuration(position), style: timeStyle),
            Text(fmtDuration(duration), style: timeStyle),
          ],
        ),
      ],
    );
  }

  Widget _samsungTransportRow(Color accent, LivePlaybackState pb) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _styledIconButton(
          Icons.shuffle_rounded,
          '随机播放',
          _toggleShufflePlayback,
          tapSize: 40,
          iconSize: 22,
          active: _shuffleActive,
          activeColor: accent,
        ),
        _styledIconButton(
          Icons.skip_previous_rounded,
          '上一曲',
          widget.onPrevious,
          tapSize: 44,
          iconSize: 29,
        ),
        _styledIconButton(
          pb.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          pb.isPlaying ? '暂停' : '播放',
          widget.onTogglePlay,
          tapSize: 52,
          iconSize: 36,
          color: Colors.white,
        ),
        _styledIconButton(
          Icons.skip_next_rounded,
          '下一曲',
          widget.onNext,
          tapSize: 44,
          iconSize: 29,
        ),
        _styledIconButton(
          _repeatIcon,
          _repeatTooltip,
          _toggleRepeatPlayback,
          tapSize: 40,
          iconSize: 22,
          active: _repeatActive,
          activeColor: accent,
        ),
      ],
    );
  }

  Widget _samsungCoverControls(
    SymfoniumPalette p,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
  ) {
    return LayoutBuilder(builder: (context, c) {
      final dense = c.maxHeight < 560;
      final coverSide =
          math.max(0.0, math.min(c.maxWidth * 0.78, c.maxHeight * 0.46));
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _styledCover(
              p,
              pb,
              side: coverSide,
              radius: 20,
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.52),
                  blurRadius: 34,
                  spreadRadius: 1,
                  offset: const Offset(0, 14),
                )
              ],
            ),
            SizedBox(height: dense ? 10 : 14),
            _samsungTrackText(pb, dense: dense),
            SizedBox(height: dense ? 8 : 11),
            _samsungActionRow(pb),
            SizedBox(height: dense ? 8 : 11),
            _samsungSeekBlock(pb, position, duration),
            SizedBox(height: dense ? 8 : 12),
            _samsungTransportRow(accent, pb),
          ],
        ),
      );
    });
  }

  Widget _samsungLyricsPane(Color accent, int activeIdx) {
    final titleColor = Color.lerp(accent, Colors.white, 0.38)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: titleColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '歌词 · 实时同步',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ),
          _styledTextButton(
            prefs.nowPlayingLyricsSide == 'left' ? '切到右侧' : '切到左侧',
            '左右互换歌词与封面',
            _toggleSamsungLyricsSide,
            fontSize: 11,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          ),
        ]),
        const SizedBox(height: 6),
        Expanded(child: _buildLyricsView(titleColor, activeIdx)),
      ],
    );
  }

  Widget _buildStellarOverlay(
    SymfoniumPalette p,
    Color fill,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
    double remaining,
  ) {
    final activeIdx = _computeActiveLyricIndex();
    final base = Color.lerp(fill, const Color(0xFF0C0D10), 0.42)!;
    final background = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: base.withValues(alpha: 1.0)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(base, Colors.white, 0.04)!,
                base,
                Color.lerp(base, Colors.black, 0.26)!,
              ],
            ),
          ),
        ),
        Positioned(
          top: -150,
          left: -100,
          child: Container(
            width: 520,
            height: 520,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                Color.lerp(accent, Colors.white, 0.25)!.withValues(alpha: 0.22),
                Colors.transparent,
              ]),
            ),
          ),
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(child: background),
        Positioned.fill(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, root) {
              if (root.maxWidth < 720) {
                final coverSide =
                    math.max(0.0, math.min(root.maxWidth - 32, 230.0));
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 32, 16, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: _stellarLeftCover(p, accent, pb,
                            fixedSide: coverSide),
                      ),
                      const SizedBox(height: 16),
                      if (_showAuxLyrics)
                        SizedBox(
                          height: 320,
                          child: _stellarLyricsPane(accent, activeIdx),
                        )
                      else
                        _stellarControlRows(accent, pb, position, duration),
                    ],
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.fromLTRB(28, 30, 28, 20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 45,
                      child: _stellarLeftCover(p, accent, pb),
                    ),
                    const SizedBox(width: 28),
                    Expanded(
                      flex: 55,
                      child: _showAuxLyrics
                          ? _stellarLyricsPane(accent, activeIdx)
                          : LayoutBuilder(builder: (context, c) {
                              return SingleChildScrollView(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                      minHeight:
                                          math.max(0.0, c.maxHeight - 12)),
                                  child: Center(
                                    child: _stellarControlRows(
                                        accent, pb, position, duration),
                                  ),
                                ),
                              );
                            }),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
        if (_toastMessage != null) _styledToastLayer(96),
      ]),
    );
  }

  Widget _stellarLeftCover(
    SymfoniumPalette p,
    Color accent,
    LivePlaybackState pb, {
    double? fixedSide,
  }) {
    final selectedColor = Color.lerp(accent, Colors.white, 0.18)!;
    Widget buildCover(double side) {
      if (!side.isFinite || side <= 0) return const SizedBox.shrink();
      return SizedBox(
        width: side,
        height: side,
        child: Stack(children: [
          Positioned.fill(
            child: _styledCover(
              p,
              pb,
              side: side,
              radius: 22,
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.44),
                  blurRadius: 38,
                  offset: const Offset(0, 16),
                )
              ],
            ),
          ),
          Positioned(
            right: 11,
            top: 11,
            child: _styledIconButton(
              Icons.cast_rounded,
              '投屏 / 音质详情',
              () => _showToast(_styledAudioSpecs()),
              tapSize: 34,
              iconSize: 18,
              background: Colors.black.withValues(alpha: 0.40),
              borderColor: Colors.white.withValues(alpha: 0.18),
            ),
          ),
          Positioned(
            left: 11,
            bottom: 11,
            child: _styledIconButton(
              Icons.lyrics_outlined,
              _showAuxLyrics ? '显示封面与播控' : '显示实时歌词',
              () => setState(() => _showAuxLyrics = !_showAuxLyrics),
              tapSize: 34,
              iconSize: 18,
              color: _showAuxLyrics
                  ? const Color(0xFF101216)
                  : Colors.white.withValues(alpha: 0.90),
              background: _showAuxLyrics
                  ? selectedColor.withValues(alpha: 0.92)
                  : Colors.black.withValues(alpha: 0.40),
              borderColor: Colors.white.withValues(alpha: 0.18),
            ),
          ),
        ]),
      );
    }

    if (fixedSide != null) return Center(child: buildCover(fixedSide));
    return LayoutBuilder(builder: (context, c) {
      final side = math.max(
        0.0,
        math.min(math.min(c.maxWidth * 0.88, c.maxHeight * 0.82), 440.0),
      );
      return Center(child: buildCover(side));
    });
  }

  Widget _stellarSpectrum(Color color) {
    const heights = [7.0, 13.0, 19.0, 10.0];
    return SizedBox(
      width: 24,
      height: 22,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final h in heights)
            Padding(
              padding: const EdgeInsets.only(left: 2.5),
              child: Container(
                width: 2.5,
                height: h,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stellarCircleButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap,
    double size,
    Color lightSeed,
  ) {
    return TactilePress(
      onTap: onTap,
      pressedScale: 0.9,
      child: Tooltip(
        message: tooltip,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: lightSeed.withValues(alpha: 0.24),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Icon(icon, color: Colors.white, size: size * 0.46),
        ),
      ),
    );
  }

  Widget _stellarControlRows(
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
  ) {
    final lightSeed = Color.lerp(accent, Colors.white, 0.28)!;
    final progress = (position / duration).clamp(0.0, 1.0);
    final artist = pb.artist.isEmpty ? '未知艺术家' : pb.artist;
    final album = pb.album.isEmpty ? '未知专辑' : pb.album;
    final timeStyle =
        TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Text(
              _stellarQualityBadge(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Color.lerp(accent, Colors.white, 0.32)!
                        .withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  ),
                  child: Text(
                    pb.title.isEmpty ? '未在播放' : pb.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              _stellarSpectrum(Color.lerp(accent, Colors.white, 0.55)!),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '$artist · $album',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.68),
            fontSize: 13.5,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 56,
          child: CelesteSeekBar(
            style: _hasRealWaveform ? 'waveform' : 'basic',
            peaks: _waveformPeaks,
            progress: progress,
            height: 56,
            showReflection: false,
            activeColor: Colors.white,
            inactiveColor: Colors.white.withValues(alpha: 0.28),
            onSeekRatioPreview: (ratio) =>
                setState(() => _draggingSeconds = ratio * duration),
            onSeekRatioCommit: (ratio) {
              setState(() => _draggingSeconds = null);
              widget.onSeekSeconds(ratio * duration);
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(fmtDuration(position), style: timeStyle),
            Text(fmtDuration(duration), style: timeStyle),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _styledIconButton(
              Icons.queue_music_rounded,
              '播放队列',
              widget.onOpenQueue,
              tapSize: 38,
              iconSize: 21,
            ),
            _styledIconButton(
              Icons.lyrics_outlined,
              _showAuxLyrics ? '返回封面与播控' : '查看实时歌词',
              () => setState(() => _showAuxLyrics = !_showAuxLyrics),
              tapSize: 38,
              iconSize: 21,
              active: _showAuxLyrics,
              activeColor: lightSeed,
            ),
            _styledIconButton(
              Icons.auto_awesome_rounded,
              '即兴混播 / 星光',
              () => _showToast('已开启星光即兴混播'),
              tapSize: 38,
              iconSize: 21,
            ),
            _styledIconButton(
              pb.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              '收藏 / 取消收藏',
              widget.onToggleFavorite,
              tapSize: 38,
              iconSize: 21,
              color: pb.isFavorite
                  ? const Color(0xFFFF6B81)
                  : Colors.white.withValues(alpha: 0.86),
            ),
            _styledIconButton(
              Icons.graphic_eq_rounded,
              '音效 DSP',
              _openDspSettings,
              tapSize: 38,
              iconSize: 21,
            ),
            _styledMoreButton(
                iconColor: Colors.white.withValues(alpha: 0.85), iconSize: 21),
          ],
        ),
        const SizedBox(height: 16),
        Row(children: [
          _styledIconButton(
            _repeatIcon,
            _repeatTooltip,
            _toggleRepeatPlayback,
            tapSize: 36,
            iconSize: 20,
            active: _repeatActive,
            activeColor: lightSeed,
          ),
          const Spacer(),
          _stellarCircleButton(
            Icons.skip_previous_rounded,
            '上一曲',
            widget.onPrevious,
            52,
            lightSeed,
          ),
          const SizedBox(width: 12),
          _stellarCircleButton(
            Icons.skip_next_rounded,
            '下一曲',
            widget.onNext,
            56,
            lightSeed,
          ),
          const Spacer(),
          _styledPlayButton(
            pb: pb,
            background: Color.lerp(lightSeed, Colors.white, 0.32)!,
            iconColor: const Color(0xFF101216),
            width: 78,
            height: 68,
            borderRadius: BorderRadius.circular(20),
            iconSize: 34,
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 20,
                offset: const Offset(0, 9),
              )
            ],
          ),
        ]),
      ],
    );
  }

  Widget _stellarLyricsPane(Color accent, int activeIdx) {
    final light = Color.lerp(accent, Colors.white, 0.28)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(
            child: Text(
              '歌词 · 实时同步',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ),
          _styledTextButton(
            '返回播控',
            '返回封面与播放控制',
            () => setState(() => _showAuxLyrics = false),
            fontSize: 11,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          ),
        ]),
        const SizedBox(height: 6),
        Expanded(child: _buildLyricsView(light, activeIdx)),
      ],
    );
  }

  Widget _buildSpotieOverlay(
    SymfoniumPalette p,
    Color fill,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
    double remaining,
  ) {
    final activeIdx = _computeActiveLyricIndex();
    final top = Color.lerp(fill, Colors.black, 0.35)!;
    final deep = Color.lerp(fill, const Color(0xFF06070A), 0.82)!;
    final endColor = Color.lerp(deep, const Color(0xFF020304), 0.45)!;
    final tint = Color.lerp(accent, Colors.white, 0.18)!;
    final lyricsEnabled = prefs.nowPlayingLyricsSide != 'hidden';
    final showLyrics = lyricsEnabled && _showAuxLyrics;
    final background = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: deep.withValues(alpha: 1.0)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                top,
                Color.lerp(top, deep, 0.58)!,
                deep,
                endColor,
              ],
              stops: const [0.0, 0.36, 0.82, 1.0],
            ),
          ),
        ),
        Positioned(
          top: -170,
          right: -100,
          child: Container(
            width: 500,
            height: 500,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                top.withValues(alpha: 0.42),
                Colors.transparent,
              ]),
            ),
          ),
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(child: background),
        Positioned.fill(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, root) {
              if (root.maxWidth < 680) {
                final coverSide =
                    math.max(0.0, math.min(root.maxWidth - 32, 220.0));
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 32, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const Spacer(),
                        _styledTextButton(
                          _styledQualityLabel(compact: true),
                          '音频信息提示',
                          () => _showToast(_styledAudioSpecs()),
                          fontSize: 11,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Center(
                        child: _styledCover(
                          p,
                          pb,
                          side: coverSide,
                          radius: 14,
                          shadows: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.48),
                              blurRadius: 34,
                              spreadRadius: 1,
                              offset: const Offset(0, 16),
                            )
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (showLyrics) ...[
                        Align(
                          alignment: Alignment.centerRight,
                          child: _spotieViewToggle(tint),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 300,
                          child: _buildLyricsView(tint, activeIdx),
                        ),
                      ] else
                        ..._spotieControlItems(
                            tint, pb, position, duration, lyricsEnabled),
                    ],
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.fromLTRB(24, 30, 24, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 44,
                      child: _spotieLeftPane(p, pb, tint),
                    ),
                    const SizedBox(width: 28),
                    Expanded(
                      flex: 56,
                      child: _spotieRightPane(
                        tint,
                        pb,
                        position,
                        duration,
                        lyricsEnabled,
                        showLyrics,
                        activeIdx,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
        if (_toastMessage != null) _styledToastLayer(96),
      ]),
    );
  }

  Widget _spotieLeftPane(
    SymfoniumPalette p,
    LivePlaybackState pb,
    Color tint,
  ) {
    return LayoutBuilder(builder: (context, c) {
      final available = math.max(0.0, c.maxHeight - 50.0);
      final side = math.max(
          0.0, math.min(math.min(c.maxWidth * 0.88, available), 440.0));
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 36,
              child: Row(children: [
                const Spacer(),
                _styledTextButton(
                  _styledQualityLabel(compact: true),
                  '音频信息提示',
                  () => _showToast(_styledAudioSpecs()),
                  color: tint,
                  fontSize: 11,
                  background: Colors.black.withValues(alpha: 0.24),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            _styledCover(
              p,
              pb,
              side: side,
              radius: 14,
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 34,
                  spreadRadius: 1,
                  offset: const Offset(0, 16),
                )
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _spotieRightPane(
    Color tint,
    LivePlaybackState pb,
    double position,
    double duration,
    bool lyricsEnabled,
    bool showLyrics,
    int activeIdx,
  ) {
    if (showLyrics) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _spotieViewToggle(tint),
          ),
          const SizedBox(height: 10),
          Expanded(child: _buildLyricsView(tint, activeIdx)),
        ],
      );
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children:
          _spotieControlItems(tint, pb, position, duration, lyricsEnabled),
    );
  }

  List<Widget> _spotieControlItems(
    Color tint,
    LivePlaybackState pb,
    double position,
    double duration,
    bool lyricsEnabled,
  ) {
    final progress = (position / duration).clamp(0.0, 1.0);
    final title = pb.title.isEmpty ? '未在播放' : pb.title;
    final artist = pb.artist.isEmpty ? '未知艺术家' : pb.artist;
    final timeStyle =
        TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5);
    return [
      if (lyricsEnabled) ...[
        Align(
          alignment: Alignment.centerRight,
          child: _spotieViewToggle(tint),
        ),
        const SizedBox(height: 16),
      ],
      _StyledSeekBar(
        progress: progress,
        height: 24,
        trackHeight: 2.5,
        activeColor: Colors.white,
        inactiveColor: Colors.white.withValues(alpha: 0.22),
        thumbColor: Colors.white,
        thumbRadius: 4,
        onPreview: (ratio) =>
            setState(() => _draggingSeconds = ratio * duration),
        onCommit: (ratio) {
          setState(() => _draggingSeconds = null);
          widget.onSeekSeconds(ratio * duration);
        },
      ),
      const SizedBox(height: 6),
      Row(children: [
        Text(fmtDuration(position), style: timeStyle),
        const SizedBox(width: 8),
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _styledPill(
                _styledQualityLabel(compact: true),
                background: Colors.black.withValues(alpha: 0.26),
                borderColor: Colors.white.withValues(alpha: 0.10),
                textColor: Colors.white.withValues(alpha: 0.74),
                fontSize: 11,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(fmtDuration(duration), style: timeStyle),
      ]),
      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _styledIconButton(
            Icons.shuffle_rounded,
            '随机播放',
            _toggleShufflePlayback,
            tapSize: 40,
            iconSize: 22,
            active: _shuffleActive,
            activeColor: tint,
          ),
          _styledIconButton(
            Icons.skip_previous_rounded,
            '上一曲',
            widget.onPrevious,
            tapSize: 44,
            iconSize: 28,
          ),
          _styledPlayButton(
            pb: pb,
            background: tint,
            iconColor: const Color(0xFF0A0C10),
            width: 56,
            height: 56,
            borderRadius: BorderRadius.circular(14),
            iconSize: 28,
            shadows: [
              BoxShadow(
                color: tint.withValues(alpha: 0.30),
                blurRadius: 18,
                offset: const Offset(0, 8),
              )
            ],
          ),
          _styledIconButton(
            Icons.skip_next_rounded,
            '下一曲',
            widget.onNext,
            tapSize: 44,
            iconSize: 28,
          ),
          _styledIconButton(
            _repeatIcon,
            _repeatTooltip,
            _toggleRepeatPlayback,
            tapSize: 40,
            iconSize: 22,
            active: _repeatActive,
            activeColor: tint,
          ),
        ],
      ),
      const SizedBox(height: 22),
      Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tint,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.86),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        _styledIconButton(
          pb.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          '收藏 / 取消收藏',
          widget.onToggleFavorite,
          tapSize: 38,
          iconSize: 23,
          color: pb.isFavorite
              ? const Color(0xFFFF5A7A)
              : Colors.white.withValues(alpha: 0.85),
        ),
        _styledMoreButton(
            iconColor: Colors.white.withValues(alpha: 0.82), iconSize: 21),
      ]),
      const SizedBox(height: 18),
      Center(
        child: _styledTextButton(
          '本地设备 · Spotie',
          '打开音频链路 / 设备设置',
          _openAudioDeviceSettings,
          fontSize: 12,
          background: Colors.white.withValues(alpha: 0.08),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
      ),
    ];
  }

  Widget _spotieViewToggle(Color tint) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _spotieTabChip(
          '控制视图',
          !_showAuxLyrics,
          tint,
          () => setState(() => _showAuxLyrics = false),
        ),
        const SizedBox(width: 6),
        _spotieTabChip(
          '歌词视图',
          _showAuxLyrics,
          tint,
          () => setState(() => _showAuxLyrics = true),
        ),
      ],
    );
  }

  Widget _spotieTabChip(
    String label,
    bool selected,
    Color tint,
    VoidCallback onTap,
  ) {
    return TactilePress(
      onTap: onTap,
      pressedScale: 0.95,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? tint.withValues(alpha: 0.20)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
              color: selected
                  ? tint.withValues(alpha: 0.58)
                  : Colors.white.withValues(alpha: 0.09)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? tint : Colors.white.withValues(alpha: 0.72),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            height: 1.15,
          ),
        ),
      ),
    );
  }

  Widget _buildQobuzOverlay(
    SymfoniumPalette p,
    Color fill,
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
    double remaining,
  ) {
    final activeIdx = _computeActiveLyricIndex();
    final topTint = Color.lerp(fill, accent, 0.30)!;
    final base = Color.lerp(fill, const Color(0xFF0A0C10), 0.72)!;
    final deep = Color.lerp(base, Colors.black, 0.44)!;
    final studioGlow = Color.lerp(accent, Colors.white, 0.12)!;
    final lyricColor = Color.lerp(accent, Colors.white, 0.38)!;
    final background = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: deep.withValues(alpha: 1.0)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                topTint.withValues(alpha: 1.0),
                base.withValues(alpha: 1.0),
                deep.withValues(alpha: 1.0),
              ],
              stops: const [0.0, 0.46, 1.0],
            ),
          ),
        ),
        Positioned(
          top: -180,
          left: -80,
          right: -80,
          child: IgnorePointer(
            child: Container(
              height: 420,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.0, -0.35),
                  radius: 0.9,
                  colors: [
                    studioGlow.withValues(alpha: 0.30),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        Positioned.fill(child: background),
        Positioned.fill(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, root) {
              if (root.maxWidth < 720) {
                final coverSide =
                    math.max(0.0, math.min(root.maxWidth - 48, 280.0));
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 34, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: _qobuzCover(p, pb, side: coverSide)),
                      const SizedBox(height: 14),
                      Center(child: _qobuzQualityBar(accent)),
                      const SizedBox(height: 22),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _qobuzModeToggle(accent),
                      ),
                      const SizedBox(height: 14),
                      if (_showLyricsMode)
                        SizedBox(
                          height: 320,
                          child: _buildLyricsView(lyricColor, activeIdx),
                        )
                      else
                        ..._qobuzControlItems(accent, pb, position, duration,
                            compact: true),
                    ],
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.fromLTRB(32, 30, 32, 22),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 44,
                      child: LayoutBuilder(builder: (context, left) {
                        final maxCover = math.max(
                            0.0, math.min(left.maxWidth, left.maxHeight - 78));
                        final side = math.min(maxCover, 480.0);
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _qobuzCover(p, pb, side: side),
                            const SizedBox(height: 14),
                            _qobuzQualityBar(accent),
                          ],
                        );
                      }),
                    ),
                    const SizedBox(width: 36),
                    Expanded(
                      flex: 56,
                      child: _qobuzRightPane(accent, pb, position, duration,
                          activeIdx, lyricColor),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
        if (_qualityExpanded)
          Positioned(
              right: 24, bottom: 92, child: _styledAudioInfoPanel(accent)),
        if (_showVolumePopup)
          Positioned(right: 24, bottom: 92, child: _styledVolumePopup(accent)),
        if (_toastMessage != null) _styledToastLayer(100),
      ]),
    );
  }

  Widget _qobuzCover(
    SymfoniumPalette p,
    LivePlaybackState pb, {
    required double side,
  }) {
    if (!side.isFinite || side <= 0) return const SizedBox.shrink();
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border:
            Border.all(color: Colors.white.withValues(alpha: 0.22), width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.56),
            blurRadius: 38,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: CoverImage(
          client: widget.client,
          trackId: pb.trackId,
          palette: p,
          radius: 0,
          decodeSize: 960,
        ),
      ),
    );
  }

  String _qobuzSpecLine() {
    final audio = _audioInfo;
    if (audio == null) return '—';
    final codec = (audio['codec'] ?? '').toString().trim().toUpperCase();
    final bits = (audio['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (audio['sampleRate'] as num?)?.toInt() ?? 0;
    final rateText = rate > 0 ? _khzText(rate).replaceFirst('kHz', ' kHz') : '';
    if (codec.isNotEmpty && bits > 0 && rateText.isNotEmpty) {
      return '$codec · $bits-bit / $rateText';
    }
    if (codec.isNotEmpty && rateText.isNotEmpty) return '$codec · $rateText';
    if (codec.isNotEmpty && bits > 0) return '$codec · $bits-bit';
    if (codec.isNotEmpty) return codec;
    return _styledQualityLabel();
  }

  Widget _qobuzQualityBar(Color accent) {
    final audio = _audioInfo;
    final bits = (audio?['bitDepth'] as num?)?.toInt() ?? 0;
    final rate = (audio?['sampleRate'] as num?)?.toInt() ?? 0;
    final isHiRes = audio != null &&
        (bits >= 24 ||
            rate > 48000 ||
            '$audio'.toUpperCase().contains('DSD'));
    return TactilePress(
      onTap: _toggleStyledQuality,
      pressedScale: 0.98,
      child: Tooltip(
        message: '音频信息',
        child: Container(
          key: const ValueKey('qobuz-quality-badge'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0B0C0F),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isHiRes) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD9B46A),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const Text(
                    'Hi-Res',
                    style: TextStyle(
                      color: Color(0xFF14110A),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'AUDIO',
                  style: TextStyle(
                    color: const Color(0xFFD9B46A).withValues(alpha: 0.92),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                Container(
                  width: 1,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: Colors.white.withValues(alpha: 0.18),
                ),
              ] else if (audio != null) ...[
                Text(
                  'LOSSLESS',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
                Container(
                  width: 1,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: Colors.white.withValues(alpha: 0.18),
                ),
              ] else ...[
                Text(
                  'CELESTE AUDIO',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
                Container(
                  width: 1,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: Colors.white.withValues(alpha: 0.18),
                ),
              ],
              Flexible(
                child: Text(
                  _qobuzSpecLine(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qobuzModeToggle(Color accent) {
    final activeColor = Color.lerp(accent, Colors.white, 0.55)!;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _qobuzTab('正在播放', !_showLyricsMode, activeColor, () {
          if (_showLyricsMode) setState(() => _showLyricsMode = false);
        }),
        const SizedBox(width: 22),
        _qobuzTab('歌词', _showLyricsMode, activeColor, () {
          if (!_showLyricsMode) setState(() => _showLyricsMode = true);
        }),
      ],
    );
  }

  Widget _qobuzTab(
    String label,
    bool selected,
    Color activeColor,
    VoidCallback onTap,
  ) {
    return TactilePress(
      onTap: onTap,
      pressedScale: 0.96,
      child: Container(
        padding: const EdgeInsets.only(bottom: 5, top: 2),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? activeColor : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color:
                selected ? Colors.white : Colors.white.withValues(alpha: 0.46),
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            letterSpacing: 0.5,
            height: 1.15,
          ),
        ),
      ),
    );
  }

  List<Widget> _qobuzTrackText(LivePlaybackState pb, {bool compact = false}) {
    final title = pb.title.isEmpty ? '未在播放' : pb.title;
    final artist = pb.artist.isEmpty ? '未知艺术家' : pb.artist;
    final album = pb.album.isEmpty ? '未知专辑' : pb.album;
    return [
      Text(
        title,
        maxLines: compact ? 2 : 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 26 : 32,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.16,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.78),
          fontSize: compact ? 14.5 : 16,
          fontWeight: FontWeight.w500,
          height: 1.25,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        album,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.46),
          fontSize: compact ? 13 : 14,
          fontWeight: FontWeight.w400,
          height: 1.25,
        ),
      ),
    ];
  }

  Widget _qobuzSeekBar(double position, double duration) {
    final progress = (position / duration).clamp(0.0, 1.0);
    final timeStyle = TextStyle(
      color: Colors.white.withValues(alpha: 0.58),
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
    );
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(fmtDuration(position), style: timeStyle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StyledSeekBar(
            progress: progress,
            height: 20,
            trackHeight: 1.6,
            activeColor: Colors.white,
            inactiveColor: Colors.white.withValues(alpha: 0.22),
            thumbColor: Colors.white,
            thumbRadius: 2.5,
            onPreview: (ratio) =>
                setState(() => _draggingSeconds = ratio * duration),
            onCommit: (ratio) {
              setState(() => _draggingSeconds = null);
              widget.onSeekSeconds(ratio * duration);
            },
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 44,
          child: Text(
            fmtDuration(duration),
            textAlign: TextAlign.right,
            style: timeStyle,
          ),
        ),
      ],
    );
  }

  Widget _qobuzPlayButton(LivePlaybackState pb) {
    return TactilePress(
      onTap: widget.onTogglePlay,
      pressedScale: 0.9,
      child: Tooltip(
        message: pb.isPlaying ? '暂停' : '播放',
        child: Container(
          width: 58,
          height: 58,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.24),
            border: Border.all(
                color: Colors.white.withValues(alpha: 0.82), width: 1.1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: AnimatedPlayPauseIcon(
            isPlaying: pb.isPlaying,
            color: Colors.white,
            size: 26,
          ),
        ),
      ),
    );
  }

  Widget _qobuzTransportRow(Color accent, LivePlaybackState pb) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _styledIconButton(
            Icons.shuffle_rounded,
            '随机播放',
            _toggleShufflePlayback,
            tapSize: 40,
            iconSize: 20,
            active: _shuffleActive,
            activeColor: accent,
          ),
          const SizedBox(width: 16),
          _styledIconButton(
            Icons.skip_previous_rounded,
            '上一曲',
            widget.onPrevious,
            tapSize: 42,
            iconSize: 26,
          ),
          const SizedBox(width: 16),
          _qobuzPlayButton(pb),
          const SizedBox(width: 16),
          _styledIconButton(
            Icons.skip_next_rounded,
            '下一曲',
            widget.onNext,
            tapSize: 42,
            iconSize: 26,
          ),
          const SizedBox(width: 16),
          _styledIconButton(
            _repeatIcon,
            _repeatTooltip,
            _toggleRepeatPlayback,
            tapSize: 40,
            iconSize: 20,
            active: _repeatActive,
            activeColor: accent,
          ),
        ],
      ),
    );
  }

  Widget _qobuzActionBar(Color accent, LivePlaybackState pb) {
    return Row(
      children: [
        _styledIconButton(
          pb.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          '收藏 / 取消收藏',
          widget.onToggleFavorite,
          tapSize: 36,
          iconSize: 19,
          color: pb.isFavorite
              ? const Color(0xFFFF5A7A)
              : Colors.white.withValues(alpha: 0.84),
        ),
        const SizedBox(width: 2),
        _styledIconButton(
          Icons.queue_music_rounded,
          '播放队列',
          widget.onOpenQueue,
          tapSize: 36,
          iconSize: 19,
        ),
        const SizedBox(width: 2),
        _styledIconButton(
          Icons.graphic_eq_rounded,
          '音效 DSP',
          _openDspSettings,
          tapSize: 36,
          iconSize: 19,
        ),
        const SizedBox(width: 10),
        Expanded(child: _volumeSliderRow(accent, pb)),
      ],
    );
  }

  List<Widget> _qobuzControlItems(
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration, {
    bool compact = false,
  }) {
    return [
      ..._qobuzTrackText(pb, compact: compact),
      SizedBox(height: compact ? 20 : 26),
      _qobuzSeekBar(position, duration),
      SizedBox(height: compact ? 18 : 22),
      _qobuzTransportRow(accent, pb),
      SizedBox(height: compact ? 20 : 24),
      _qobuzActionBar(accent, pb),
    ];
  }

  Widget _qobuzRightPane(
    Color accent,
    LivePlaybackState pb,
    double position,
    double duration,
    int activeIdx,
    Color lyricColor,
  ) {
    if (_showLyricsMode) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: _qobuzModeToggle(accent),
          ),
          const SizedBox(height: 12),
          Expanded(child: _buildLyricsView(lyricColor, activeIdx)),
        ],
      );
    }
    return LayoutBuilder(builder: (context, box) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ConstrainedBox(
          constraints:
              BoxConstraints(minHeight: math.max(0.0, box.maxHeight - 8)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: _qobuzModeToggle(accent),
              ),
              const SizedBox(height: 26),
              ..._qobuzControlItems(accent, pb, position, duration,
                  compact: false),
            ],
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final fill = widget.dynamicFill ?? p.tonal;
    final accent = widget.dynamicAccent ?? p.accent;
    final pb = widget.playback;
    final duration = pb.durationSeconds > 0 ? pb.durationSeconds : 1.0;
    final position =
        (_draggingSeconds ?? pb.positionSeconds).clamp(0.0, duration);
    final remaining = (duration - position).clamp(0.0, duration);

    final Widget body;
    if (prefs.nowPlayingStyle != 'appleMusic') {
      body = _buildStyledOverlay(
        style: prefs.nowPlayingStyle,
        p: p,
        fill: fill,
        accent: accent,
        pb: pb,
        position: position,
        duration: duration,
        remaining: remaining,
      );
    } else {
      body = _buildAppleOverlay(
        p: p,
        fill: fill,
        accent: accent,
        pb: pb,
        position: position,
        duration: duration,
        remaining: remaining,
      );
    }

    final baseColor =
        Color.lerp(fill, const Color(0xFF0A0C10), 0.78)!.withValues(alpha: 1.0);
    return Material(
      key: const ValueKey('now-playing-opaque-base'),
      color: baseColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ColoredBox(
              key: const ValueKey('now-playing-opaque-fill'),
              color: baseColor,
            ),
          ),
          body,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: 1,
                child: _buildSharedDragHandle(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSharedDragHandle() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      onVerticalDragStart: (_) => _handleDragDistance = 0,
      onVerticalDragUpdate: (details) {
        _handleDragDistance += details.delta.dy;
      },
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        final shouldClose = velocity > 150 || _handleDragDistance > 36;
        _handleDragDistance = 0;
        if (shouldClose) widget.onClose();
      },
      onVerticalDragCancel: () => _handleDragDistance = 0,
      child: SizedBox(
        width: 96,
        height: 26,
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Container(
              key: const ValueKey('now-playing-drag-handle'),
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAppleOverlay({
    required SymfoniumPalette p,
    required Color fill,
    required Color accent,
    required LivePlaybackState pb,
    required double position,
    required double duration,
    required double remaining,
  }) {
    return Stack(
      children: [
        // 1. 五层背景渲染：弥散光晕 / 平面强调色 / 真实封面模糊 / 中心聚光辉光
        Positioned.fill(child: _buildBackground(fill, accent)),
        Positioned.fill(
          child: ProtectionScrim(
            mode: prefs.nowPlayingProtection,
            opacityPercent: prefs.nowPlayingProtectionOpacity,
          ),
        ),

        // 2. 主体内容（顶部统一白条把手由外层公共外壳提供）
        Positioned.fill(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 30, 34, 16),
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
                    final coverFlex = prefs.nowPlayingLeftPanePercent.round();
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
                              constraints: const BoxConstraints(maxWidth: 620),
                              child: controlColumn,
                            ),
                          ),
                        ),
                      ],
                    );
                  }
                  final leftFlex = prefs.nowPlayingLeftPanePercent.round();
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
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.18)),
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
              children
                  .add(compact ? const SizedBox(height: 18) : const Spacer());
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
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.14)),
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
      } else if (((audio['bitDepth'] as num?) ?? 0) >= 24 &&
          ((audio['sampleRate'] as num?) ?? 0) >= 96000) {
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
                child: Text('复制歌名与艺术家', style: TextStyle(color: Colors.white))),
            PopupMenuItem(
                value: 'reveal',
                child: Text('在文件夹中显示', style: TextStyle(color: Colors.white))),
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
        prefs.nowPlayingSeekReflection &&
            prefs.seekBarStyle == 'waveform' &&
            _hasRealWaveform;
    final seek = CelesteSeekBar(
      style: !_hasRealWaveform && prefs.seekBarStyle == 'waveform'
          ? 'basic'
          : null,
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
        sideIcon(_repeatIcon, _repeatTooltip, _toggleRepeatPlayback,
            active: _repeatActive),
        skipButton(Icons.skip_previous_outlined, '上一曲', widget.onPrevious),
        _mainPlayButton(accent, pb),
        skipButton(Icons.skip_next_outlined, '下一曲', widget.onNext),
        sideIcon(Icons.shuffle_rounded, '随机播放', _toggleShufflePlayback,
            active: _shuffleActive),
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
              border:
                  Border.all(color: accent.withValues(alpha: 0.65), width: 1.4),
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
          color: Color.lerp(accent, Colors.white, 0.12),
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
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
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
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
        final sleepActive = widget.sleepEndTime != null ||
            widget.sleepAfterCurrentTrack ||
            _fallbackSleepTimer != null;
        return _bottomIcon(
          Icons.bedtime_outlined,
          sleepActive ? '睡眠定时（已开启）' : '睡眠定时',
          _openSleepTimer,
          highlighted: sleepActive,
          accent: accent,
        );
      case 'output':
        return _bottomIcon(Icons.radio_outlined, '音频输出链路', () {
          widget.onClose();
          widget.onOpenAudioSettings();
        });
      case 'quality':
        return _bottomIcon(Icons.speed_outlined, '音质与采样率详情',
            () => _showToast(_qualityLabel()));
      case 'queue':
        return _bottomIcon(
            Icons.keyboard_double_arrow_up_rounded, '播放队列', widget.onOpenQueue);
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

class _StyledSeekBar extends StatefulWidget {
  final double progress;
  final double height;
  final double trackHeight;
  final double thumbRadius;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;
  final ValueChanged<double> onPreview;
  final ValueChanged<double> onCommit;

  const _StyledSeekBar({
    required this.progress,
    required this.height,
    required this.trackHeight,
    required this.thumbRadius,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    required this.onPreview,
    required this.onCommit,
  });

  @override
  State<_StyledSeekBar> createState() => _StyledSeekBarState();
}

class _StyledSeekBarState extends State<_StyledSeekBar> {
  bool _dragging = false;
  double _lastRatio = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (!width.isFinite || width <= 0) {
        return SizedBox(height: widget.height);
      }
      double ratioFor(Offset local) => (local.dx / width).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) =>
            widget.onCommit(ratioFor(details.localPosition)),
        onHorizontalDragStart: (details) {
          _dragging = true;
          _lastRatio = ratioFor(details.localPosition);
          widget.onPreview(_lastRatio);
        },
        onHorizontalDragUpdate: (details) {
          if (!_dragging) return;
          _lastRatio = ratioFor(details.localPosition);
          widget.onPreview(_lastRatio);
        },
        onHorizontalDragEnd: (_) {
          if (!_dragging) return;
          _dragging = false;
          widget.onCommit(_lastRatio);
        },
        onHorizontalDragCancel: () => _dragging = false,
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: CustomPaint(
            painter: _StyledSeekPainter(
              progress: widget.progress.clamp(0.0, 1.0),
              trackHeight: widget.trackHeight,
              thumbRadius: widget.thumbRadius,
              activeColor: widget.activeColor,
              inactiveColor: widget.inactiveColor,
              thumbColor: widget.thumbColor,
            ),
          ),
        ),
      );
    });
  }
}

class _StyledSeekPainter extends CustomPainter {
  final double progress;
  final double trackHeight;
  final double thumbRadius;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;

  const _StyledSeekPainter({
    required this.progress,
    required this.trackHeight,
    required this.thumbRadius,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final midY = size.height / 2;
    final thickness = math.min(trackHeight, size.height);
    final radius = Radius.circular(thickness / 2);
    final track = Rect.fromLTWH(0, midY - thickness / 2, size.width, thickness);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, radius),
      Paint()..color = inactiveColor,
    );
    final progressX = size.width * progress.clamp(0.0, 1.0);
    if (progressX > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, midY - thickness / 2, progressX, thickness),
          radius,
        ),
        Paint()..color = activeColor,
      );
    }
    if (thumbRadius > 0) {
      final centerX = progressX.clamp(0.0, size.width);
      canvas.drawCircle(
        Offset(centerX, midY),
        thumbRadius,
        Paint()..color = thumbColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StyledSeekPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackHeight != trackHeight ||
      oldDelegate.thumbRadius != thumbRadius ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.thumbColor != thumbColor;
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
