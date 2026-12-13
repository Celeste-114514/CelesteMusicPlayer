import 'package:flutter/material.dart';

/// 纯正 Symfonium Material Design 3 色板（初版深/浅两套，保持极简干净与高对比度）。
class SymfoniumPalette {
  final Color bg;
  final Color rail;
  final Color surfaceHigh;
  final Color tonal;
  final Color tonalText;
  final Color accent;
  final Color onBg;
  final Color muted;
  final Color barBg;
  final Color defaultBarFill;
  final Color defaultBarAccent;

  Color get border => muted.withValues(alpha: 0.22);

  const SymfoniumPalette({
    required this.bg,
    required this.rail,
    required this.surfaceHigh,
    required this.tonal,
    required this.tonalText,
    required this.accent,
    required this.onBg,
    required this.muted,
    required this.barBg,
    required this.defaultBarFill,
    required this.defaultBarAccent,
  });

  static const dark = SymfoniumPalette(
    bg: Color(0xFF111316),
    rail: Color(0xFF1E2024),
    surfaceHigh: Color(0xFF282B33),
    tonal: Color(0xFF354B7A),
    tonalText: Color(0xFFDCE6FF),
    accent: Color(0xFF5B8CFF),
    onBg: Color(0xFFEEF0F4),
    muted: Color(0xFF9AA0AA),
    barBg: Color(0xFF1D1A1B),
    defaultBarFill: Color(0xFFA34148),
    defaultBarAccent: Color(0xFFE56A72),
  );

  static const light = SymfoniumPalette(
    bg: Color(0xFFF6F7FA),
    rail: Color(0xFFEAEDF3),
    surfaceHigh: Color(0xFFDDE3EF),
    tonal: Color(0xFFD7E2FF),
    tonalText: Color(0xFF162B56),
    accent: Color(0xFF2F62D6),
    onBg: Color(0xFF16181D),
    muted: Color(0xFF5E6573),
    barBg: Color(0xFFEBE5E6),
    defaultBarFill: Color(0xFFE4B4B8),
    defaultBarAccent: Color(0xFFA6323B),
  );

  static ThemeData buildTheme(Brightness brightness) {
    final p = brightness == Brightness.dark ? dark : light;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: p.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: p.accent,
        brightness: brightness,
        surface: p.bg,
      ),
      fontFamily: 'Microsoft YaHei UI',
    );
  }
}
