import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/ui_profile.dart';
import '../theme/motion_system.dart';

/// 底栏与沉浸播放页共用的可拖拽进度条。
/// 视觉样式由 seekBarStyle（basic / thickCapsule / wave / waveform）决定，
/// edgeTrack 专为 topProgress 底栏顶缘通栏细进度带设计，
/// showReflection 专为播放页声波镜像倒影设计。
class CelesteSeekBar extends StatefulWidget {
  final List<double> peaks;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final double height;
  final String? style;
  final bool edgeTrack;
  final bool showReflection;
  final ValueChanged<double> onSeekRatioPreview;
  final ValueChanged<double> onSeekRatioCommit;

  const CelesteSeekBar({
    super.key,
    this.peaks = const [],
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    this.height = 36,
    this.style,
    this.edgeTrack = false,
    this.showReflection = false,
    required this.onSeekRatioPreview,
    required this.onSeekRatioCommit,
  });

  @override
  State<CelesteSeekBar> createState() => _CelesteSeekBarState();
}

class _CelesteSeekBarState extends State<CelesteSeekBar> {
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
              height: widget.height,
              width: double.infinity,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(
                    end: (_hoverRatio != null || _dragging) ? 1.0 : 0.0),
                duration: CelesteMotion.reduced
                    ? Duration.zero
                    : CelesteMotion.scale(160),
                curve: Curves.easeOutCubic,
                builder: (context, hoverEmphasis, _) => RepaintBoundary(
                  child: CustomPaint(
                    painter: CelesteSeekPainter(
                      style: widget.style ??
                          UiProfileController.instance.profile.seekBarStyle,
                      peaks: widget.peaks,
                      progress: widget.progress,
                      hoverRatio: _hoverRatio,
                      activeColor: widget.activeColor,
                      inactiveColor: widget.inactiveColor,
                      edgeTrack: widget.edgeTrack,
                      showReflection: widget.showReflection,
                      hoverEmphasis: hoverEmphasis,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class CelesteSeekPainter extends CustomPainter {
  final List<double> peaks;
  final double progress;
  final double? hoverRatio;
  final Color activeColor;
  final Color inactiveColor;
  final String style;
  final bool edgeTrack;
  final bool showReflection;
  final double hoverEmphasis;

  const CelesteSeekPainter({
    required this.style,
    required this.peaks,
    required this.progress,
    required this.hoverRatio,
    required this.activeColor,
    required this.inactiveColor,
    this.edgeTrack = false,
    this.showReflection = false,
    this.hoverEmphasis = 0.0,
  });

  static final List<double> _calmPeaks = List<double>.generate(72, (i) {
    final envelope = 0.42 + 0.34 * math.sin((i / 72.0) * math.pi);
    final ripple = 0.16 * math.sin(i * 0.55) + 0.10 * math.sin(i * 0.21 + 1.3);
    return (envelope + ripple).clamp(0.16, 0.82);
  });

  @override
  void paint(Canvas canvas, Size size) {
    final progressX = size.width * progress.clamp(0.0, 1.0);
    final hoverX =
        hoverRatio == null ? null : size.width * hoverRatio!.clamp(0.0, 1.0);
    if (edgeTrack) {
      _paintEdgeTrack(canvas, size, progressX, hoverX);
      return;
    }
    switch (style) {
      case 'basic':
        _paintBasic(canvas, size, progressX, hoverX);
      case 'thickCapsule':
        _paintThickCapsule(canvas, size, progressX, hoverX);
      case 'wave':
        _paintWave(canvas, size, progressX, hoverX);
      default:
        _paintWaveform(canvas, size, progressX);
    }
  }

  void _paintEdgeTrack(
      Canvas canvas, Size size, double progressX, double? hoverX) {
    final thickness = 3.0 + 2.0 * hoverEmphasis;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, thickness),
        Paint()..color = Colors.white.withValues(alpha: 0.14));
    canvas.drawRect(Rect.fromLTWH(0, 0, progressX, thickness),
        Paint()..color = activeColor);
    if (hoverEmphasis > 0.02) {
      canvas.drawCircle(Offset(progressX, thickness / 2),
          1.2 + 3.4 * hoverEmphasis, Paint()..color = activeColor);
      if (hoverX != null) {
        canvas.drawCircle(
            Offset(hoverX, thickness / 2),
            3.2,
            Paint()
              ..color = activeColor.withValues(alpha: 0.32 * hoverEmphasis));
      }
    }
  }

  void _paintBasic(Canvas canvas, Size size, double progressX, double? hoverX) {
    final midY = size.height / 2;
    final trackRect = Rect.fromLTWH(0, midY - 1.5, size.width, 3);
    canvas.drawRRect(
        RRect.fromRectAndRadius(trackRect, const Radius.circular(1.5)),
        Paint()..color = inactiveColor);
    if (progressX > 0) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, midY - 1.5, progressX, 3),
              const Radius.circular(1.5)),
          Paint()..color = activeColor);
    }
    canvas.drawCircle(Offset(progressX, midY), 10,
        Paint()..color = activeColor.withValues(alpha: 0.18));
    canvas.drawCircle(
        Offset(progressX, midY), 4.5, Paint()..color = activeColor);
    if (hoverX != null) {
      canvas.drawCircle(
          Offset(hoverX, midY),
          4,
          Paint()
            ..color = activeColor.withValues(alpha: 0.32)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6);
    }
  }

  void _paintThickCapsule(
      Canvas canvas, Size size, double progressX, double? hoverX) {
    final midY = size.height / 2;
    final trackHeight = 7.0 + 2.0 * hoverEmphasis;
    final full = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, midY - trackHeight / 2, size.width, trackHeight),
        const Radius.circular(4.5));
    canvas.drawRRect(full, Paint()..color = inactiveColor);
    if (progressX > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, progressX, size.height));
      canvas.drawRRect(full, Paint()..color = activeColor);
      canvas.restore();
    }
    if (hoverX != null) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(
                  hoverX - 1, midY - trackHeight / 2 - 2, 2, trackHeight + 4),
              const Radius.circular(1)),
          Paint()..color = activeColor.withValues(alpha: 0.32));
    }
  }

  void _paintWave(Canvas canvas, Size size, double progressX, double? hoverX) {
    final midY = size.height / 2;
    final amplitude = math.min(2.6, size.height * 0.15);
    const waveNumber = 2 * math.pi / 26.0;
    if (progressX > 0.5) {
      final path = Path()..moveTo(0, midY);
      for (double x = 1.5; x < progressX; x += 1.5) {
        path.lineTo(x, midY + amplitude * math.sin(x * waveNumber));
      }
      path.lineTo(
          progressX, midY + amplitude * math.sin(progressX * waveNumber));
      canvas.drawPath(
          path,
          Paint()
            ..color = activeColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8
            ..strokeCap = StrokeCap.round);
    }
    canvas.drawLine(
        Offset(progressX, midY),
        Offset(size.width, midY),
        Paint()
          ..color = inactiveColor
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round);
    final pointerHeight = math.min(16.0, size.height * 0.62);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(progressX, midY),
                width: 4,
                height: pointerHeight),
            const Radius.circular(2)),
        Paint()..color = activeColor);
    if (hoverX != null) {
      canvas.drawLine(
          Offset(hoverX, midY - pointerHeight / 2),
          Offset(hoverX, midY + pointerHeight / 2),
          Paint()
            ..color = activeColor.withValues(alpha: 0.32)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round);
    }
  }

  void _paintWaveform(Canvas canvas, Size size, double progressX) {
    final values = peaks.isNotEmpty ? peaks : _calmPeaks;
    final count = values.length;
    final slotW = size.width / count;
    final compact = size.height <= 24;
    final barW = compact ? 2.2 : (slotW * 0.52).clamp(2.0, 4.5);
    final reflect = showReflection && size.height >= 36;
    final mainH = reflect ? size.height * 0.68 : size.height;
    final midY = reflect ? mainH * 0.5 : size.height * 0.56;
    final reflectionTop = mainH + 2;
    final reflectionH = size.height - reflectionTop;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.fill;
    final inactivePaint = Paint()
      ..color = inactiveColor
      ..style = PaintingStyle.fill;
    final hoverPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;
    Paint? activeReflectionPaint;
    Paint? inactiveReflectionPaint;
    if (reflect && reflectionH > 2) {
      activeReflectionPaint = Paint()
        ..shader = ui.Gradient.linear(
            Offset(0, reflectionTop), Offset(0, size.height), [
          activeColor.withValues(alpha: 0.26),
          activeColor.withValues(alpha: 0.04)
        ]);
      inactiveReflectionPaint = Paint()
        ..shader = ui.Gradient.linear(
            Offset(0, reflectionTop), Offset(0, size.height), [
          inactiveColor.withValues(alpha: 0.26),
          inactiveColor.withValues(alpha: 0.04)
        ]);
    }

    for (int i = 0; i < count; i++) {
      final t = (i + 0.5) / count;
      final isPlayed = t <= progress;
      final isNearHover = hoverRatio != null && (t - hoverRatio!).abs() < 0.025;
      final amp = values[i].clamp(0.10, 1.0);
      final h = compact
          ? (3.0 + amp * 10.0).clamp(3.0, 13.0)
          : (amp * mainH * (isNearHover ? 0.96 : 0.84)).clamp(3.0, mainH);
      final x = i * slotW + (slotW - barW) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(x + barW / 2, midY), width: barW, height: h),
        Radius.circular(barW / 2),
      );
      canvas.drawRRect(rect,
          isNearHover ? hoverPaint : (isPlayed ? activePaint : inactivePaint));
      if (activeReflectionPaint != null && inactiveReflectionPaint != null) {
        final rh = math.min(reflectionH, h * reflectionH / mainH);
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(x, reflectionTop, barW, rh),
                Radius.circular(barW / 2)),
            isPlayed ? activeReflectionPaint : inactiveReflectionPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CelesteSeekPainter oldDelegate) {
    return oldDelegate.style != style ||
        oldDelegate.progress != progress ||
        oldDelegate.hoverRatio != hoverRatio ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.edgeTrack != edgeTrack ||
        oldDelegate.showReflection != showReflection ||
        oldDelegate.hoverEmphasis != hoverEmphasis ||
        oldDelegate.peaks != peaks;
  }
}
