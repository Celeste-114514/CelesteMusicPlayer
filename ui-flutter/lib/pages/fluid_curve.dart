part of 'fluid_eq_workbench.dart';

const _curves = {
  '平坦': [0, 0, 0, 0, 0],
  '流行': [2, 1, -1, 2, 1],
  '摇滚': [4, 2, -2, 2, 4],
  '人声': [-3, -1, 2, 3, 0],
  '古典': [1, 0, 0, 1, 2],
  '低音增强': [6, 4, 1, 0, 0],
  'ACG': [2, 0, 1, 3, 3],
  '深夜低音量': [4, 2, 0, 1, 3],
  'Harman 2019': [6, 4, 0, 3, 1],
  'Diffuse Field': [0, 0, 1, 5, 3],
  'Studio Flat': [0, 0, 0, 0, 0]
};

extension _Curve on _Studio {
  Widget presets(bool target) => SingleChildScrollView(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (i, e) in _curves.entries.indexed)
          if ((i >= 8) == target)
            ProfileMaterial(
                color: p.surfaceHigh,
                child: InkWell(
                    onTap: () => replace([
                          for (final (j, f) in _freq.indexed)
                            {
                              'frequency': f,
                              'gainDb': e.value[j ~/ 3],
                              'q': 1.4,
                              'enabled': true
                            }
                        ]),
                    child: SizedBox(
                        width: 138,
                        height: 76,
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CustomPaint(
                                  size: const Size(104, 36),
                                  painter: StudioPaint((c, s) {
                                    c.drawPoints(
                                        PointMode.polygon,
                                        [
                                          for (int k = 0; k < 5; k++)
                                            Offset(k * 25 + 2,
                                                20 - e.value[k] * 2.8)
                                        ],
                                        ink(p.accent, 2));
                                  })),
                              Text(e.key)
                            ]))))
      ]));
  Widget tones() => strip([
        for (final (label, lo, hi) in [
          ('超低频', 20, 80),
          ('低频厚度', 80, 500),
          ('人声清晰度', 500, 5000),
          ('高频空气感', 5000, 20001)
        ])
          Builder(builder: (_) {
            bool match(_Json b) => b['frequency'] >= lo && b['frequency'] < hi;
            final group = bands.where(match);
            if (group.isEmpty) return Text('$label · 无频段');
            final avg = group
                    .map((b) => audioNumber(b['gainDb']))
                    .reduce((a, b) => a + b) /
                group.length;
            return StudioRotaryKnob(
                p,
                label,
                avg,
                -24,
                24,
                0,
                (v) => replace([
                      for (final b in bands)
                        {
                          ...b,
                          if (match(b))
                            'gainDb': (audioNumber(b['gainDb']) + v - avg)
                                .clamp(-24, 24)
                        }
                    ]),
                unit: 'dB');
          })
      ]);
  Widget curve() => LayoutBuilder(builder: (_, b) {
        final w = m.max(1.0, b.maxWidth - 50), h = m.max(1.0, b.maxHeight - 40);
        double x(num f) => 30 + w * m.log(f / 20) / m.log(1000);
        double y(num db) => 14 + h * (24 - db) / 48;
        Offset dot(Map a) => Offset(x(a['frequency']), y(a['gainDb']));
        void move(int i, Offset d) {
          final o = dot(bands[i]) + d;
          band(i, {
            'frequency': 20 * m.pow(1000, ((o.dx - 30) / w).clamp(0, 1)),
            'gainDb': (24 - 48 * (o.dy - 14) / h).clamp(-24, 24)
          });
        }

        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
              child: RepaintBoundary(
                  child: CustomPaint(
                      painter: _FluidSpectrumPainter(
            repaint: pulse,
            style: style,
            getSpectrum: () => spectrum,
            getPeaks: () => peaks,
            accent: p.accent,
            muted: p.muted,
            w: w,
            h: h,
          )))),
          Positioned.fill(
              child: RepaintBoundary(
                  child: CustomPaint(painter: StudioPaint((c, s) {
            for (int db = -24; db <= 24; db += 6) {
              c.drawLine(Offset(30, y(db)), Offset(30 + w, y(db)),
                  ink(db == 0 ? p.muted : p.border));
              mark(c, '$db', Offset(13, y(db)), p.muted);
            }
            for (final f in [
              20,
              50,
              100,
              200,
              500,
              1000,
              2000,
              5000,
              10000,
              20000
            ]) {
              c.drawLine(Offset(x(f), 14), Offset(x(f), 14 + h), ink(p.border));
              mark(c, hz(f.toDouble()), Offset(x(f), h + 28), p.muted);
            }
            c.clipRect(Rect.fromLTWH(30, 14, w, h));
            final points = audioRows(data['curve']).map(dot).toList();
            if (points.length > 1) {
              final path = Path()..addPolygon(points, false);
              c.drawPath(path, ink(p.accent, 2.5));
              c.drawPath(
                  path
                    ..lineTo(30 + w, h + 14)
                    ..lineTo(30, h + 14)
                    ..close(),
                  Paint()
                    ..shader = LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          p.accent.withValues(alpha: .35),
                          p.accent.withValues(alpha: 0)
                        ]).createShader(Offset.zero & s));
            }
          })))),
          for (final (i, a) in bands.indexed)
            Positioned(
                left: dot(a).dx - 12,
                top: dot(a).dy - 12,
                child: GestureDetector(
                    key: ValueKey('node-$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => selectBand(i),
                    onPanUpdate: (d) => move(i, d.delta),
                    child: Center(
                        widthFactor: 2,
                        heightFactor: 2,
                        child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: index == i ? p.accent : p.bg,
                                border: Border.all(
                                    width: 2,
                                    color: a['enabled'] == true
                                        ? p.accent
                                        : p.muted),
                                boxShadow: [
                                  BoxShadow(
                                      color: p.accent.withValues(alpha: .5),
                                      blurRadius: 8)
                                ])))))
        ]);
      });
}

class _FluidSpectrumPainter extends CustomPainter {
  final int style;
  final List<double> Function() getSpectrum;
  final List<double> Function() getPeaks;
  final Color accent, muted;
  final double w, h;

  _FluidSpectrumPainter({
    required Listenable repaint,
    required this.style,
    required this.getSpectrum,
    required this.getPeaks,
    required this.accent,
    required this.muted,
    required this.w,
    required this.h,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas c, Size s) {
    if (style == 2) return;
    final spectrum = getSpectrum();
    if (spectrum.isEmpty) return;
    final peaks = getPeaks();
    c.save();
    c.clipRect(Rect.fromLTWH(30, 14, w, h));
    final step = w / spectrum.length;
    final barWidth = m.max(2.0, step * .74);
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accent.withValues(alpha: .46),
          accent.withValues(alpha: .16),
        ],
      ).createShader(Rect.fromLTWH(30, 14, w, h));
    final peakPaint = Paint()..color = accent.withValues(alpha: .72);
    final dotPaint = Paint()..color = muted;
    final wave = style == 1 ? (Path()..moveTo(30, h + 14)) : null;

    for (int i = 0; i < spectrum.length; i++) {
      final a = spectrum[i];
      final left = 30 + step * i + (step - barWidth) * 0.5;
      final top = 14 + (1 - a) * h;
      final barH = (h + 14) - top;
      if (style == 0) {
        if (barH > 0.5) {
          c.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(left, top, barWidth, barH),
              topLeft: const Radius.circular(2),
              topRight: const Radius.circular(2),
            ),
            fill,
          );
        }
        if (i < peaks.length && peaks[i] > 0.01) {
          final py = 14 + h * (1 - peaks[i]);
          c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(left, py - 1.5, barWidth, 2.2),
              const Radius.circular(1),
            ),
            peakPaint,
          );
        }
      } else if (wave != null) {
        final nextA = spectrum[m.min(i + 1, spectrum.length - 1)];
        wave.quadraticBezierTo(
          30 + step * i,
          top,
          30 + step * i + step / 2,
          14 + h * (1 - (a + nextA) * 0.5),
        );
        if (i < peaks.length) {
          c.drawCircle(
              Offset(30 + step * i + step / 2, 14 + h * (1 - peaks[i])),
              1.2,
              dotPaint);
        }
      }
    }
    if (wave != null) {
      wave
        ..lineTo(w + 30, h + 14)
        ..close();
      c.drawPath(wave, fill);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant _FluidSpectrumPainter old) =>
      old.style != style ||
      old.accent != accent ||
      old.muted != muted ||
      old.w != w ||
      old.h != h;
}
