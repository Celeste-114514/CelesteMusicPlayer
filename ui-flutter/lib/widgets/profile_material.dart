import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/ui_profile.dart';

class ProfileMaterial extends StatelessWidget {
  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  const ProfileMaterial(
      {super.key,
      required this.child,
      required this.color,
      this.borderRadius = const BorderRadius.all(Radius.circular(16))});
  @override
  Widget build(BuildContext context) {
    final mode = UiProfileController.instance.profile.surfaceMaterial;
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
