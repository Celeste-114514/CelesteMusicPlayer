import 'dart:math' as m;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import '../theme/symfonium_theme.dart';

double studioDb(double x) => 20 * m.log(x.clamp(.000001, 100)) / m.ln10;
String hz(double x) => x >= 1000
    ? '${double.parse((x / 1000).toStringAsFixed(2)).toString().replaceFirst(RegExp(r'\.0$'), '')}k'
    : x.round().toString();

class StudioPaint extends CustomPainter {
  final void Function(Canvas, Size) draw;
  StudioPaint(this.draw);
  @override
  void paint(Canvas c, Size s) {
    c.clipRect(Offset.zero & s);
    draw(c, s);
  }

  @override
  bool shouldRepaint(StudioPaint old) => true;
}

Paint ink(Color color, [double width = 1]) => Paint()
  ..color = color
  ..strokeWidth = width
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round;
void mark(Canvas c, String text, Offset point, Color color) {
  final t = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: 10, color: color)),
      textDirection: TextDirection.ltr)
    ..layout();
  t.paint(c, point - Offset(t.width / 2, t.height / 2));
}

class StudioRotaryKnob extends StatelessWidget {
  final SymfoniumPalette p;
  final String label, unit;
  final double value, min, max, reset, step;
  final ValueChanged<double> change;
  const StudioRotaryKnob(this.p, this.label, this.value, this.min, this.max,
      this.reset, this.change,
      {super.key, this.unit = '', this.step = .1});
  @override
  Widget build(BuildContext context) {
    final fraction = ((value - min) / (max - min)).clamp(0.0, 1.0);
    void set(double x) => change(x.clamp(min, max));
    final readout = unit == '%'
        ? '${(100 * value).round()}%'
        : '${value.toStringAsFixed(step < .1 ? 2 : step >= 1 ? 0 : 1)} $unit';
    return SizedBox(
        width: 82,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Listener(
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  GestureBinding.instance.pointerSignalResolver.register(
                      e, (_) => set(value - step * e.scrollDelta.dy.sign));
                }
              },
              child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: () => set(reset),
                  onVerticalDragUpdate: (d) =>
                      set(value - d.delta.dy * (max - min) / 240),
                  child: CustomPaint(
                      size: const Size.square(62),
                      painter: StudioPaint((c, s) {
                        final o = s.center(Offset.zero),
                            r = Rect.fromCircle(center: o, radius: 24);
                        const start = .75 * m.pi, sweep = 1.5 * m.pi;
                        Offset at(double f, double n) =>
                            o + Offset.fromDirection(start + sweep * f, n);
                        for (int i = 0; i <= 30; i++) {
                          c.drawLine(at(i / 30, 28),
                              at(i / 30, i % 5 == 0 ? 31 : 29), ink(p.muted));
                        }
                        c.drawArc(r, start, sweep, false, ink(p.border, 3));
                        c.drawArc(r, start, sweep * fraction, false,
                            ink(p.accent, 3));
                        c.drawCircle(
                            o,
                            19,
                            Paint()
                              ..shader = RadialGradient(
                                      colors: [p.surfaceHigh, p.tonal])
                                  .createShader(r));
                        c.drawCircle(
                            o,
                            19,
                            ink(p.accent.withValues(alpha: .4), 2)
                              ..maskFilter =
                                  const MaskFilter.blur(BlurStyle.normal, 3));
                        c.drawLine(at(fraction, 9), at(fraction, 18),
                            ink(p.accent, 3));
                      })))),
          FittedBox(
              child: Text(readout,
                  style: TextStyle(
                      fontSize: 12,
                      color: p.accent,
                      fontFeatures: const [FontFeature.tabularFigures()]))),
          Text(label, style: const TextStyle(fontSize: 11))
        ]));
  }
}

class StudioVerticalFader extends StatelessWidget {
  final SymfoniumPalette p;
  final double frequency, gain, q;
  final bool selected, enabled;
  final ValueChanged<double> change;
  final VoidCallback select;
  const StudioVerticalFader(this.p, this.frequency, this.gain, this.q,
      this.selected, this.enabled, this.change, this.select,
      {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
      width: 56,
      child: Material(
          color: selected ? p.tonal : p.rail,
          borderRadius: BorderRadius.circular(10),
          child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: select,
              onDoubleTap: () => change(0),
              child: Column(children: [
                Text(hz(frequency)),
                Expanded(
                    child: LayoutBuilder(
                        builder: (_, b) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragUpdate: (d) => change((gain -
                                    d.delta.dy *
                                        48 /
                                        m.max(1, b.maxHeight - 16))
                                .clamp(-24, 24)),
                            child: CustomPaint(
                                size: Size.infinite,
                                painter: StudioPaint((c, s) {
                                  final h = s.height - 16, x = s.width / 2;
                                  for (int i = -24; i <= 24; i += 2) {
                                    final y = s.height / 2 - i * h / 48;
                                    c.drawLine(
                                        Offset(i % 6 == 0 ? 7 : 13, y),
                                        Offset(i == 0 ? 50 : 19, y),
                                        ink(i == 0 ? p.accent : p.border));
                                  }
                                  c.drawLine(Offset(x, 8), Offset(x, h + 8),
                                      ink(p.border, 5));
                                  final o =
                                      Offset(x, s.height / 2 - gain * h / 48);
                                  c.drawLine(s.center(Offset.zero), o,
                                      ink(p.accent, 3));
                                  c.drawRRect(
                                      RRect.fromRectAndRadius(
                                          Rect.fromCenter(
                                              center: o, width: 30, height: 14),
                                          const Radius.circular(4)),
                                      Paint()
                                        ..color = enabled ? p.accent : p.muted);
                                  c.drawLine(o - const Offset(12, 0),
                                      o + const Offset(12, 0), ink(p.bg));
                                }))))),
                Text(gain.toStringAsFixed(1),
                    style: TextStyle(color: p.accent)),
                Text('Q ${q.toStringAsFixed(1)}',
                    style: TextStyle(fontSize: 10, color: p.muted))
              ]))));
}

class StudioLevelMeters extends StatelessWidget {
  final SymfoniumPalette p;
  final List<double> levels, holds;
  final double lufs;
  const StudioLevelMeters(this.p, this.levels, this.holds, this.lufs,
      {super.key});
  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
            child: CustomPaint(
                size: Size.infinite,
                painter: StudioPaint((c, s) {
                  double y(num db) =>
                      24 + (s.height - 34) * db.clamp(-60, 0) / -60;
                  for (final n in [0, -6, -12, -24, -48, -60]) {
                    mark(c, '$n', Offset(s.width / 2, y(n)), p.muted);
                  }
                  for (int i = 0; i < 2; i++) {
                    final x = s.width * (i == 0 ? .19 : .81);
                    mark(c, i == 0 ? 'L' : 'R', Offset(x, 10),
                        holds[i] >= 0 ? Colors.red : p.onBg);
                    c.drawCircle(Offset(x + 10, 10), 3,
                        Paint()..color = holds[i] >= 0 ? Colors.red : p.border);
                    for (int n = 0; n < 60; n++) {
                      c.drawRect(
                          Rect.fromLTRB(x - 7, y(-n), x + 7, y(-n - 1) - .6),
                          Paint()
                            ..color = levels[i] >= -n - 1
                                ? (n < 3
                                    ? Colors.red
                                    : n < 9
                                        ? Colors.amber
                                        : p.accent)
                                : p.border);
                    }
                    if (holds[i] > -60)
                      c.drawLine(Offset(x - 8, y(holds[i])),
                          Offset(x + 8, y(holds[i])), ink(Colors.white, 2));
                  }
                }))),
        Text('${levels.reduce(m.max).toStringAsFixed(1)} dB'),
        Text('${lufs.toStringAsFixed(1)} LUFS',
            style: TextStyle(color: p.accent, fontSize: 11))
      ]);
}

class StudioEffectVisualizer extends StatelessWidget {
  final SymfoniumPalette p;
  final String effect;
  final List<double> history;
  final Map params;
  const StudioEffectVisualizer(this.p, this.effect, this.history, this.params,
      {super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.infinite,
      painter: StudioPaint((c, s) {
        final w = s.width / 2, h = s.height;
        for (int i = 0; i < 21; i++) {
          c.drawLine(
              Offset(w * i / 10, 0), Offset(w * i / 10, h), ink(p.border));
        }
        for (int i = 1; i < 8; i++) {
          c.drawLine(
              Offset(0, h * i / 8), Offset(w * 2, h * i / 8), ink(p.border));
        }
        for (int i = 0; i < history.length; i++) {
          final x = w * (1 - (history.length - i) / 30),
              a = history[i].clamp(0, 1) * h * .4;
          c.drawLine(
              Offset(x, h / 2 - a), Offset(x, h / 2 + a), ink(p.accent, 3));
        }
        mark(c, '输出峰值   −3 s → 现在', Offset(w / 2, h - 12), p.muted);
        c.translate(w, 0);
        double v(String k, double fallback) =>
            (params[k] as num?)?.toDouble() ?? fallback;
        String title = '饱和传输';
        final path = Path();
        if (effect == 'dimension') {
          title = '声场宽度';
          for (int i = 1; i <= 4; i++) {
            c.drawCircle(
                Offset(w / 2, h / 2), i * m.min(w, h) / 10, ink(p.border));
          }
          c.drawOval(
              Rect.fromCenter(
                  center: Offset(w / 2, h / 2),
                  width: w * .4 * v('width', 1),
                  height: h * .65),
              ink(p.accent, 2));
        } else {
          final threshold = 1 + v('thresholdDb', v('ceilingDb', -18)) / 60;
          for (int i = 0; i <= 240; i++) {
            final x = i / 240;
            double y;
            switch (effect) {
              case 'bassForge':
              case 'bassPunch':
                title = '低频谐波';
                y = .5 +
                    .44 *
                        m.sin(x * 30) *
                        m.exp(-x * 250 / v('splitHz', 90)) *
                        (1 + v('driveDb', 0) / 24 + v('attack', 0));
              case 'dynamics':
              case 'limiter':
              case 'compander':
                title = '输入 / 输出';
                y = m.min(x, threshold) +
                    m.max(0.0, x - threshold) /
                        v('ratio', effect == 'limiter' ? 100 : 2);
                if (i == 0)
                  c.drawLine(Offset(w * threshold, 0), Offset(w * threshold, h),
                      ink(p.muted));
              case 'room':
              case 'reverb':
              case 'convolver':
                title = '反射衰减';
                y = .5 +
                    .45 *
                        m.cos(x * 110) *
                        m.exp(-x * 6 / v('decayS', v('sizeM', 6) / 6));
              case 'deesser':
                title = '齿音频带';
                y = .7 - .45 * m.exp(-250 * m.pow(x - .81, 2));
              default:
                final a = 1 + 6 * v('drive', v('amount', v('texture', .3)));
                y = .5 + .5 * m.atan((2 * x - 1) * a) / m.atan(a);
            }
            final dy = h * (.85 - .7 * y.clamp(0, 1));
            if (i == 0) {
              path.moveTo(0, dy);
            } else {
              path.lineTo(x * w, dy);
            }
          }
          c.drawPath(path, ink(p.accent, 2));
        }
        mark(c, '$title · 示意', Offset(w / 2, h - 12), p.muted);
      }));
}
