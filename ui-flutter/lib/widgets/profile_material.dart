import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import '../models/ui_profile.dart';

/// 参照 BiliPai 液态玻璃 / 磨砂光学模型构建的统一材质容器：
/// - solid：纯净高对比 Material 3 实心表面
/// - frosted：高模糊度（16~26px）+ 柔和磨砂底色 + 细腻顶部柔光边
/// - liquidGlass：低模糊高透（3~10px，保留背景内容清晰折射感）+ 背景饱和度提振（Vibrancy）
///   + 顶部/左上高光镜面折射边 + 极细棱镜色散光晕 + 内阴影纵深感 + 自适应可读性保护底色
class ProfileMaterial extends StatelessWidget {
  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  final String? surfaceModeOverride;
  final bool interactive;

  const ProfileMaterial({
    super.key,
    required this.child,
    required this.color,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.surfaceModeOverride,
    this.interactive = false,
  });

  static List<double> _saturationMatrix(double sat) {
    final inv = 1.0 - sat;
    final r = 0.2126 * inv;
    final g = 0.7152 * inv;
    final b = 0.0722 * inv;
    return <double>[
      r + sat, g, b, 0, 0,
      r, g + sat, b, 0, 0,
      r, g, b + sat, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final profile = UiProfileController.instance.profile;
    final mode = surfaceModeOverride ?? profile.surfaceMaterial;
    if (mode == 'solid') {
      return ClipRRect(
        borderRadius: borderRadius,
        child: Material(color: color, child: child),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glass = mode == 'liquidGlass';
    final blurNorm = (profile.glassBlurIntensity / 100.0).clamp(0.0, 1.0);
    final tintNorm = (profile.glassTintOpacity / 100.0).clamp(0.10, 0.92);
    final highlightNorm = (profile.glassHighlight / 100.0).clamp(0.0, 1.0);
    final glassPreset = profile.glassStyle; // clear | balanced | frosted

    // BiliPai 光学核心：液态玻璃保持较低模糊让背后画面产生晶莹透射，磨砂采用大半径柔焦
    final double sigma = glass
        ? switch (glassPreset) {
            'clear' => 3.5 + blurNorm * 4.5,
            'frosted' => 11.0 + blurNorm * 10.0,
            _ => 5.5 + blurNorm * 7.5,
          }
        : 12.0 + blurNorm * 14.0;

    // 浅色模式文字为深色，需要更高白色可读性保护底色；深色模式保留轻遮透明度防变死板黑块
    final double baseAlpha = glass
        ? (isDark
            ? (interactive ? 0.24 : 0.36) + tintNorm * 0.30
            : 0.56 + tintNorm * 0.28)
        : (isDark ? 0.52 + tintNorm * 0.34 : 0.66 + tintNorm * 0.24);
    final surfaceAlpha = baseAlpha.clamp(0.18, 0.92);

    final double saturation = glass
        ? (glassPreset == 'clear' ? 1.32 : 1.22)
        : 1.12;

    final filter = ImageFilter.compose(
      outer: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      inner: ColorFilter.matrix(_saturationMatrix(saturation)),
    );

    final accent = Theme.of(context).colorScheme.primary;
    final surfaceTint = isDark
        ? Color.lerp(color, Colors.white, glass ? 0.05 : 0.03)!
        : Color.lerp(color, Colors.white, glass ? 0.42 : 0.25)!;

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: filter,
        child: CustomPaint(
          foregroundPainter: _BiliPaiGlassRimPainter(
            borderRadius: borderRadius,
            isLiquidGlass: glass,
            isDark: isDark,
            highlightStrength: highlightNorm,
            accentColor: accent,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: glass
                    ? [
                        Colors.white.withValues(
                            alpha: (isDark ? 0.14 : 0.36) * highlightNorm),
                        surfaceTint.withValues(alpha: surfaceAlpha),
                        Color.lerp(surfaceTint, accent, isDark ? 0.08 : 0.04)!
                            .withValues(alpha: surfaceAlpha),
                      ]
                    : [
                        Colors.white.withValues(
                            alpha: (isDark ? 0.06 : 0.18) * highlightNorm),
                        surfaceTint.withValues(alpha: surfaceAlpha),
                      ],
                stops: glass ? const [0.0, 0.42, 1.0] : const [0.0, 1.0],
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// BiliPai 液态玻璃双层镜面折射边 + 极细棱镜色散光晕 + 柔和内阴影描边。
class _BiliPaiGlassRimPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final bool isLiquidGlass;
  final bool isDark;
  final double highlightStrength;
  final Color accentColor;

  const _BiliPaiGlassRimPainter({
    required this.borderRadius,
    required this.isLiquidGlass,
    required this.isDark,
    required this.highlightStrength,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 2 || highlightStrength <= 0.01) {
      return;
    }
    final rect = Offset.zero & size;
    final outerRRect = borderRadius.toRRect(rect).deflate(0.6);

    // 1. 顶部-左上镜面高光渐变描边（模拟玻璃倒角受光）
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isLiquidGlass ? 1.25 : 0.9
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isLiquidGlass
            ? [
                Colors.white.withValues(
                    alpha: (isDark ? 0.52 : 0.85) * highlightStrength),
                Colors.white.withValues(
                    alpha: (isDark ? 0.14 : 0.28) * highlightStrength),
                accentColor.withValues(
                    alpha: (isDark ? 0.24 : 0.18) * highlightStrength),
                Colors.white.withValues(
                    alpha: (isDark ? 0.30 : 0.55) * highlightStrength),
              ]
            : [
                Colors.white.withValues(
                    alpha: (isDark ? 0.20 : 0.55) * highlightStrength),
                Colors.white.withValues(
                    alpha: (isDark ? 0.06 : 0.16) * highlightStrength),
              ],
        stops: isLiquidGlass ? const [0.0, 0.38, 0.72, 1.0] : const [0.0, 1.0],
      ).createShader(rect);
    canvas.drawRRect(outerRRect, rimPaint);

    // 2. 液态玻璃专属：内侧微弱棱镜色散光边与顶部晶莹高光线
    if (isLiquidGlass) {
      final innerRRect = borderRadius.toRRect(rect).deflate(1.7);
      final chromaPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            const Color(0xFF7DD3FC)
                .withValues(alpha: (isDark ? 0.22 : 0.18) * highlightStrength),
            Colors.transparent,
            const Color(0xFFF9A8D4)
                .withValues(alpha: (isDark ? 0.18 : 0.14) * highlightStrength),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect);
      canvas.drawRRect(innerRRect, chromaPaint);

      // 顶部柔和内光弧（模拟透镜厚度感）
      final sheenH = math.min(24.0, size.height * 0.28);
      final sheenRect = Rect.fromLTWH(0, 0, size.width, sheenH);
      canvas.save();
      canvas.clipRRect(outerRRect);
      final sheenPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
                alpha: (isDark ? 0.11 : 0.26) * highlightStrength),
            Colors.transparent,
          ],
        ).createShader(sheenRect);
      canvas.drawRect(sheenRect, sheenPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _BiliPaiGlassRimPainter old) =>
      old.borderRadius != borderRadius ||
      old.isLiquidGlass != isLiquidGlass ||
      old.isDark != isDark ||
      old.highlightStrength != highlightStrength ||
      old.accentColor != accentColor;
}

/// 2F · 可读性保护遮罩层（Protection Scrim）。
/// 支持 none / solid / verticalBottom / verticalTop 四种模式，保证花哨封面上文字永远清晰。
class ProtectionScrim extends StatelessWidget {
  final String mode;
  final double opacityPercent;
  final Color color;

  const ProtectionScrim({
    super.key,
    required this.mode,
    required this.opacityPercent,
    this.color = Colors.black,
  });

  @override
  Widget build(BuildContext context) {
    final alpha = (opacityPercent.clamp(0, 90) / 100.0);
    if (mode == 'none' || alpha <= 0) return const SizedBox.shrink();
    if (mode == 'solid') {
      return IgnorePointer(
        child: ColoredBox(color: color.withValues(alpha: alpha)),
      );
    }
    final isBottom = mode == 'verticalBottom';
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: isBottom ? Alignment.topCenter : Alignment.bottomCenter,
            end: isBottom ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: alpha * 0.45),
              color.withValues(alpha: alpha),
            ],
            stops: const [0.0, 0.55, 1.0],
          ),
        ),
      ),
    );
  }
}
