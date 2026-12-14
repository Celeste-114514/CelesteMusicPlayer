import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import '../models/ui_profile.dart';

/// 参照 BiliPai 液态玻璃 / 磨砂光学模型构建的统一材质容器：
/// - solid：纯净高对比 Material 3 实心表面
/// - frosted：高模糊度柔焦 + 柔和磨砂底色 + 细腻顶部柔光边
/// - liquidGlass：BiliPai 级晶莹柔焦（10~34px）+ 高明度通透底 + 饱和度提振（Vibrancy）
///   + 锐利银白镜面折射边 + 克制冷银蓝内光晕 + 可选悬浮阴影（elevated）
class ProfileMaterial extends StatelessWidget {
  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  final String? surfaceModeOverride;
  final bool interactive;
  final bool elevated;

  const ProfileMaterial({
    super.key,
    required this.child,
    required this.color,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.surfaceModeOverride,
    this.interactive = false,
    this.elevated = false,
  });

  static List<double> _saturationMatrix(double sat,
      [double brightnessLift = 0]) {
    final inv = 1.0 - sat;
    final r = 0.2126 * inv;
    final g = 0.7152 * inv;
    final b = 0.0722 * inv;
    final lift = brightnessLift * 255.0;
    return <double>[
      r + sat,
      g,
      b,
      0,
      lift,
      r,
      g + sat,
      b,
      0,
      lift,
      r,
      g,
      b + sat,
      0,
      lift,
      0,
      0,
      0,
      1,
      0,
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

    // BiliPai 光学核心：液态玻璃用中大半径柔焦产生晶莹水彩虚化，背景色块与封面轮廓依然灵动可见
    final double sigma = glass
        ? switch (glassPreset) {
            'clear' => 10.0 + blurNorm * 8.0,
            'frosted' => 20.0 + blurNorm * 14.0,
            _ => 14.0 + blurNorm * 12.0,
          }
        : 12.0 + blurNorm * 14.0;

    // 通透感核心：深色模式大幅降低遮罩不透明度，让封面与页面内容真正透过玻璃折射；
    // 浅色模式文字为深色，保留更高白色可读性保护底色
    final double surfaceAlpha = glass
        ? (isDark
            ? ((interactive ? 0.16 : 0.22) + tintNorm * 0.20).clamp(0.14, 0.46)
            : (0.46 + tintNorm * 0.24).clamp(0.42, 0.78))
        : (isDark
            ? ((interactive ? 0.36 : 0.44) + tintNorm * 0.26).clamp(0.32, 0.76)
            : (0.58 + tintNorm * 0.22).clamp(0.18, 0.92));

    final double saturation = glass
        ? (isDark ? 1.42 : (glassPreset == 'clear' ? 1.32 : 1.22))
        : (isDark ? 1.18 : 1.12);
    // 深色模式微量提亮，避免暗色封面透过玻璃后变死黑
    final double brightnessLift = isDark ? (glass ? 0.045 : 0.02) : 0.0;

    final filter = ImageFilter.compose(
      outer: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      inner: ColorFilter.matrix(_saturationMatrix(saturation, brightnessLift)),
    );

    final accent = Theme.of(context).colorScheme.primary;
    final surfaceTint = isDark
        ? Color.lerp(color, Colors.white, glass ? 0.05 : 0.03)!
        : Color.lerp(color, Colors.white, glass ? 0.42 : 0.25)!;

    Widget content = child;
    if (glass && isDark) {
      content = DefaultTextStyle.merge(
        style: TextStyle(
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: content,
      );
    }

    final Widget surface = RepaintBoundary(
      child: ClipRRect(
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
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
    if (!elevated) return surface;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.14),
            blurRadius: glass ? 28 : 20,
            spreadRadius: -2,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: surface,
    );
  }
}

/// BiliPai 液态玻璃锐利银白镜面折射边 + 克制冷银蓝内光晕 + 顶部柔和内光弧。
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

    // 1. 左上锐利清亮的银白镜面折射边：左上高光 -> 侧面收敛 -> 底部微反光
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isLiquidGlass ? 1.15 : 0.9
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isLiquidGlass
            ? [
                Colors.white.withValues(
                    alpha: (isDark ? 0.62 : 0.85) * highlightStrength),
                Colors.white.withValues(
                    alpha: (isDark ? 0.18 : 0.28) * highlightStrength),
                Colors.white.withValues(
                    alpha: (isDark ? 0.32 : 0.55) * highlightStrength),
              ]
            : [
                Colors.white.withValues(
                    alpha: (isDark ? 0.20 : 0.55) * highlightStrength),
                Colors.white.withValues(
                    alpha: (isDark ? 0.06 : 0.16) * highlightStrength),
              ],
        stops: isLiquidGlass ? const [0.0, 0.5, 1.0] : const [0.0, 1.0],
      ).createShader(rect);
    canvas.drawRRect(outerRRect, rimPaint);

    // 2. 液态玻璃专属：克制的冷银蓝内光晕与顶部晶莹高光线
    if (isLiquidGlass) {
      final innerRRect = borderRadius.toRRect(rect).deflate(1.7);
      final chromaPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            const Color(0xFFBFD9F2).withValues(alpha: 0.14 * highlightStrength),
            Colors.transparent,
            const Color(0xFFBFD9F2).withValues(alpha: 0.10 * highlightStrength),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect);
      canvas.drawRRect(innerRRect, chromaPaint);

      // 顶部柔和内光弧（模拟透镜厚度感）
      final sheenH = math.min(28.0, size.height * 0.32);
      final sheenRect = Rect.fromLTWH(0, 0, size.width, sheenH);
      canvas.save();
      canvas.clipRRect(outerRRect);
      final sheenPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white
                .withValues(alpha: (isDark ? 0.11 : 0.26) * highlightStrength),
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
