import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/symfonium_theme.dart';
import 'audio_dsp_widgets.dart';

/// RBJ biquad magnitude at a display sample rate of 48 kHz.
/// This is a response preview; output processing stays in the native engine.
double eqBandResponse(Map<String, dynamic> band, double frequency) {
  if (band['enabled'] != true) return 0;
  final w = 2 * math.pi * audioNumber(band['freq'], 1000) / 48000;
  final c = math.cos(w),
      s = math.sin(w),
      a = math.pow(10, audioNumber(band['gain']) / 40).toDouble();
  final alpha = s / (2 * audioNumber(band['q'], 1).clamp(0.1, 24));
  final root = 2 * math.sqrt(a) * alpha;
  List<double> b, d;
  switch (band['type']) {
    case 'LowShelf':
      b = [
        a * ((a + 1) - (a - 1) * c + root),
        2 * a * ((a - 1) - (a + 1) * c),
        a * ((a + 1) - (a - 1) * c - root)
      ];
      d = [
        (a + 1) + (a - 1) * c + root,
        -2 * ((a - 1) + (a + 1) * c),
        (a + 1) + (a - 1) * c - root
      ];
    case 'HighShelf':
      b = [
        a * ((a + 1) + (a - 1) * c + root),
        -2 * a * ((a - 1) + (a + 1) * c),
        a * ((a + 1) + (a - 1) * c - root)
      ];
      d = [
        (a + 1) - (a - 1) * c + root,
        2 * ((a - 1) - (a + 1) * c),
        (a + 1) - (a - 1) * c - root
      ];
    case 'LowPass':
      b = [(1 - c) / 2, 1 - c, (1 - c) / 2];
      d = [1 + alpha, -2 * c, 1 - alpha];
    case 'HighPass':
      b = [(1 + c) / 2, -(1 + c), (1 + c) / 2];
      d = [1 + alpha, -2 * c, 1 - alpha];
    case 'Notch':
      b = [1, -2 * c, 1];
      d = [1 + alpha, -2 * c, 1 - alpha];
    default:
      b = [1 + alpha * a, -2 * c, 1 - alpha * a];
      d = [1 + alpha / a, -2 * c, 1 - alpha / a];
  }
  final f = 2 * math.pi * frequency / 48000;
  double power(List<double> v) =>
      math
          .pow(v[0] + v[1] * math.cos(f) + v[2] * math.cos(2 * f), 2)
          .toDouble() +
      math.pow(-v[1] * math.sin(f) - v[2] * math.sin(2 * f), 2).toDouble();
  return 10 * math.log((power(b) / power(d)).clamp(1e-12, 1e12)) / math.ln10;
}

double eqRange(List<Map<String, dynamic>> bands, double preamp) {
  double peak = preamp.abs();
  for (int i = 0; i <= 160; i++) {
    final f = (20 * math.pow(1000, i / 160)).toDouble();
    final db = bands.fold<double>(preamp, (v, b) => v + eqBandResponse(b, f));
    peak = math.max(peak, db.abs());
  }
  return peak <= 12
      ? 12
      : peak <= 18
          ? 18
          : peak <= 24
              ? 24
              : 36;
}

Rect eqPlot(Size size) =>
    Rect.fromLTRB(42, 12, size.width - 18, size.height - 28);
Offset eqPoint(Map<String, dynamic> band, Size size, double range) {
  final r = eqPlot(size);
  return Offset(
      r.left +
          math.log(audioNumber(band['freq'], 1000) / 20) /
              math.log(1000) *
              r.width,
      r.center.dy - audioNumber(band['gain']) / range * r.height / 2);
}

class EqCurveEditor extends StatelessWidget {
  final List<Map<String, dynamic>> bands;
  final double preamp;
  final int selected;
  final SymfoniumPalette palette;
  final bool enabled;
  final ValueChanged<int> onSelect;
  final void Function(int, double, double) onDrag;
  final VoidCallback onCommit;
  const EqCurveEditor(
      {super.key,
      required this.bands,
      required this.preamp,
      required this.selected,
      required this.palette,
      required this.enabled,
      required this.onSelect,
      required this.onDrag,
      required this.onCommit});
  @override
  Widget build(BuildContext context) => SizedBox(
      height: 300,
      child: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, 300), range = eqRange(bands, preamp);
        int nearest(Offset p) {
          int index = 0;
          double distance = double.infinity;
          for (int i = 0; i < bands.length; i++) {
            final d = (eqPoint(bands[i], size, range) - p).distance;
            if (d < distance) {
              distance = d;
              index = i;
            }
          }
          return index;
        }

        void drag(Offset p) {
          if (bands.isEmpty) return;
          final r = eqPlot(size);
          onDrag(
              selected,
              (20 * math.pow(1000, ((p.dx - r.left) / r.width).clamp(0, 1)))
                  .toDouble(),
              ((r.center.dy - p.dy) * range * 2 / r.height)
                  .clamp(-24, 24)
                  .toDouble());
        }

        return GestureDetector(
            key: const ValueKey('eq-curve'),
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled && bands.isNotEmpty
                ? (e) => onSelect(nearest(e.localPosition))
                : null,
            onPanStart: enabled && bands.isNotEmpty
                ? (e) => onSelect(nearest(e.localPosition))
                : null,
            onPanUpdate: enabled ? (e) => drag(e.localPosition) : null,
            onPanEnd: enabled ? (_) => onCommit() : null,
            onPanCancel: enabled ? onCommit : null,
            child: CustomPaint(
                painter: EqResponsePainter(
                    bands: bands,
                    preamp: preamp,
                    range: range,
                    palette: palette,
                    selected: selected)));
      }));
}

class EqResponsePainter extends CustomPainter {
  final List<Map<String, dynamic>> bands;
  final double preamp, range;
  final SymfoniumPalette palette;
  final int selected;
  EqResponsePainter(
      {required this.bands,
      required this.preamp,
      required this.range,
      required this.palette,
      required this.selected});
  @override
  void paint(Canvas canvas, Size size) {
    final r = eqPlot(size);
    void label(String text, Offset pos) {
      final t = TextPainter(
          text: TextSpan(
              text: text, style: TextStyle(color: palette.muted, fontSize: 10)),
          textDirection: TextDirection.ltr)
        ..layout();
      t.paint(canvas, pos);
    }

    final step = range == 12
        ? 3
        : range == 36
            ? 12
            : 6;
    for (double db = -range; db <= range; db += step) {
      final y = r.center.dy - db / range * r.height / 2;
      canvas.drawLine(
          Offset(r.left, y),
          Offset(r.right, y),
          Paint()
            ..color = palette.muted.withValues(alpha: db == 0 ? 0.65 : 0.18));
      label('${db.round()}', Offset(4, y - 6));
    }
    for (final f in [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]) {
      final x = r.left + math.log(f / 20) / math.log(1000) * r.width;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom),
          Paint()..color = palette.border);
      label(f < 1000 ? '$f' : '${f ~/ 1000}k', Offset(x - 9, r.bottom + 7));
    }
    final path = Path();
    canvas.save();
    canvas.clipRect(r);
    for (int x = 0; x <= r.width.ceil(); x++) {
      final f = (20 * math.pow(1000, x / r.width)).toDouble();
      final db = bands.fold<double>(preamp, (v, b) => v + eqBandResponse(b, f));
      final y = r.center.dy - db / range * r.height / 2;
      if (x == 0) {
        path.moveTo(r.left, y);
      } else {
        path.lineTo(r.left + x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(r.right, r.center.dy)
      ..lineTo(r.left, r.center.dy)
      ..close();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                palette.accent.withValues(alpha: 0.23),
                palette.accent.withValues(alpha: 0.01)
              ]).createShader(r));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..shader = const LinearGradient(colors: [
            Color(0xff3d7cfa),
            Color(0xff159e96),
            Color(0xffdb9738)
          ]).createShader(r));
    for (int i = 0; i < bands.length; i++) {
      canvas.drawCircle(
          eqPoint(bands[i], size, range),
          i == selected ? 7 : 5,
          Paint()
            ..color =
                bands[i]['enabled'] == true ? palette.accent : palette.muted);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant EqResponsePainter oldDelegate) => true;
}
