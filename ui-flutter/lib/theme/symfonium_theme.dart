import '../models/ui_profile.dart';
import 'package:flutter/material.dart';

/// 纯正 Symfonium Material Design 3 色板（初版深/浅两套，保持极简干净与高对比度）。
class SymfoniumPalette {
  final ColorScheme? scheme;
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

  /// 底部播放条前景色：深色底栏用白色，亮色主题浅色底栏用深灰黑（onBg）。
  final Color barFg;
  final String fontFamilyChoice;

  Color get border => muted.withValues(alpha: 0.22);

  Color get barFgMuted => barFg.withValues(alpha: 0.68);

  const SymfoniumPalette({
    this.scheme,
    this.fontFamilyChoice = 'system',
    this.barFg = Colors.white,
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
    barFg: Color(0xFF16181D),
    defaultBarFill: Color(0xFFE4B4B8),
    defaultBarAccent: Color(0xFFA6323B),
  );

  factory SymfoniumPalette.fromProfile(
      UiProfile profile, Brightness systemBrightness,
      {Color? dynamicCoverSeed}) {
    final brightness = profile.themeMode == 'system'
        ? systemBrightness
        : profile.isDark
            ? Brightness.dark
            : Brightness.light;
    final seed = profile.colorSource == 'dynamicCover'
        ? dynamicCoverSeed ?? const Color(0xff5b8cff)
        : profile.colorSource == 'customSeed'
            ? Color(profile.seedColorValue)
            : const Color(0xff5b8cff);
    final variant = switch (profile.paletteStyle) {
      'neutral' => DynamicSchemeVariant.neutral,
      'vibrant' => DynamicSchemeVariant.vibrant,
      'expressive' => DynamicSchemeVariant.expressive,
      'monochrome' => DynamicSchemeVariant.monochrome,
      _ => DynamicSchemeVariant.tonalSpot
    };
    final c = ColorScheme.fromSeed(
        seedColor: seed,
        brightness: brightness,
        dynamicSchemeVariant: variant,
        contrastLevel: switch (profile.contrastLevel) {
          'low' => -0.5,
          'high' => 0.8,
          _ => 0
        });
    final opacity = switch (profile.surfaceMaterial) {
      'frosted' => 0.88,
      'liquidGlass' => 0.72,
      _ => 1.0
    };
    return SymfoniumPalette(
        fontFamilyChoice: profile.fontFamilyChoice,
        scheme: c.copyWith(
            surface: profile.themeMode == 'amoled' ? Colors.black : c.surface),
        bg: profile.themeMode == 'amoled' ? Colors.black : c.surface,
        rail: c.surfaceContainer,
        surfaceHigh: c.surfaceContainerHigh.withValues(alpha: opacity),
        tonal: c.primaryContainer,
        tonalText: c.onPrimaryContainer,
        accent: c.primary,
        onBg: c.onSurface,
        muted: c.onSurfaceVariant,
        barBg: c.surfaceContainer,
        barFg: brightness == Brightness.dark ? Colors.white : c.onSurface,
        defaultBarFill: c.secondaryContainer,
        defaultBarAccent: c.onSecondaryContainer);
  }
  /// 1F · 字体族群：中文永远回退到雅黑，保证永不缺字。
  (String, List<String>) get _fontFamily => switch (fontFamilyChoice) {
        'sans' => (
            'Segoe UI Variable',
            ['Segoe UI', 'Inter', 'Microsoft YaHei UI']
          ),
        'geometric' => (
            'Bahnschrift',
            ['Outfit', 'Segoe UI', 'Microsoft YaHei UI']
          ),
        'mono' => ('Consolas', ['Microsoft YaHei UI']),
        _ => ('Microsoft YaHei UI', ['Microsoft YaHei UI'])
      };

  ThemeData toTheme(Brightness brightness) {
    final (family, fallback) = _fontFamily;
    return ThemeData(
        useMaterial3: true,
        brightness: brightness,
        scaffoldBackgroundColor: bg,
        colorScheme: scheme ??
            ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
                .copyWith(
                    primary: accent,
                    onSurface: onBg,
                    surface: bg,
                    primaryContainer: tonal,
                    onPrimaryContainer: tonalText),
        fontFamily: family,
        fontFamilyFallback: fallback);
  }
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
