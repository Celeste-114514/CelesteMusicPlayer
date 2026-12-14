import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/ui_profile.dart';

/// 底栏与沉浸播放页共用的可拖拽进度条。
/// 视觉样式由 seekBarStyle（basic / wave / waveform）决定，与底栏布局完全解耦。
class CelesteSeekBar extends StatefulWidget {
  final List<double> peaks;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final double height;
  final String? style;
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
              child: CustomPaint(
                painter: CelesteSeekPainter(
                  style: widget.style ??
                      UiProfileController.instance.profile.seekBarStyle,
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

class CelesteSeekPainter extends CustomPainter {
  final List<double> peaks;
  final double progress;
  final double? hoverRatio;
  final Color activeColor;
  final Color inactiveColor;

  final String style;
  const CelesteSeekPainter({
    required this.style,
    required this.peaks,
    required this.progress,
    required this.hoverRatio,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effective = style == 'waveform' && peaks.isEmpty ? 'wave' : style;
    if (effective != 'waveform') {
      final pen = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      Offset point(double x) => Offset(x,
          size.height / 2 + (effective == 'wave' ? 5 * math.sin(x * .22) : 0));
      for (double x = 0; x < size.width; x++) {
        pen.color = x < size.width * progress ? activeColor : inactiveColor;
        canvas.drawLine(point(x), point(x + 1), pen);
      }
      canvas.drawCircle(point((hoverRatio ?? progress) * size.width), 5,
          pen..color = activeColor);
      return;
    }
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
  bool shouldRepaint(covariant CelesteSeekPainter oldDelegate) {
    return oldDelegate.style != style ||
        oldDelegate.progress != progress ||
        oldDelegate.hoverRatio != hoverRatio ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.peaks != peaks;
  }
}
