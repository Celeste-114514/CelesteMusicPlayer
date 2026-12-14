import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/ui_profile.dart';

class ProfileMaterial extends StatelessWidget {
  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  final String? surfaceModeOverride;
  const ProfileMaterial(
      {super.key,
      required this.child,
      required this.color,
      this.borderRadius = const BorderRadius.all(Radius.circular(16)),
      this.surfaceModeOverride});
  @override
  Widget build(BuildContext context) {
    final mode = surfaceModeOverride ??
        UiProfileController.instance.profile.surfaceMaterial;
    final glass = mode == 'liquidGlass';
    Widget surface = Container(
        decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: mode == 'solid'
                ? null
                : Border.all(
                    color: Colors.white.withValues(alpha: glass ? 0.35 : 0.12)),
            gradient: glass
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                        Colors.white.withValues(alpha: 0.16),
                        Colors.white.withValues(alpha: 0.02),
                        Colors.white.withValues(alpha: 0.10)
                      ])
                : null),
        child: Material(
            color: color.withValues(
                alpha: mode == 'solid'
                    ? 1
                    : glass
                        ? 0.65
                        : 0.85),
            child: child));
    if (mode != 'solid')
      surface = BackdropFilter(
          filter: ImageFilter.blur(
              sigmaX: glass ? 20 : 12, sigmaY: glass ? 20 : 12),
          child: surface);
    return ClipRRect(borderRadius: borderRadius, child: surface);
  }
}

/// 2F · 可读性保护罩：全屏均匀压暗或顶部/底部渐变压暗，绝不拦截点击。
class ProtectionScrim extends StatelessWidget {
  final String mode;
  final double opacityPercent;
  final Widget? child;
  const ProtectionScrim(
      {super.key,
      required this.mode,
      required this.opacityPercent,
      this.child});
  @override
  Widget build(BuildContext context) {
    final opacity = (opacityPercent / 100).clamp(0.0, 0.9);
    if (mode == 'none' || opacity <= 0) return child ?? const SizedBox.shrink();
    final dark = Colors.black.withValues(alpha: opacity);
    final decoration = switch (mode) {
      'verticalBottom' => BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, dark],
              stops: const [0.25, 1.0])),
      'verticalTop' => BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [dark, Colors.transparent],
              stops: const [0.0, 0.75])),
      _ => BoxDecoration(color: dark)
    };
    return IgnorePointer(
        child: DecoratedBox(decoration: decoration, child: child));
  }
}
