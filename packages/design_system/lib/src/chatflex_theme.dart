import 'package:flutter/material.dart';

abstract final class ChatFlexColors {
  static const carbon = Color(0xFF171717);
  static const carbonSoft = Color(0xFF24201E);
  static const orange = Color(0xFFF16622);
  static const orangeStrong = Color(0xFFE45716);
  static const amber = Color(0xFFFFA24D);
  static const warmIvory = Color(0xFFFFFAF5);
  static const warmSand = Color(0xFFF4E7DC);
  static const cocoa = Color(0xFF4A2416);
  static const text = Color(0xFF2B211C);
  static const muted = Color(0xFF806E64);
  static const danger = Color(0xFFD32F2F);
}

abstract final class ChatFlexTheme {
  static ThemeData light() => _build(
    brightness: Brightness.light,
    surface: ChatFlexColors.warmIvory,
    onSurface: ChatFlexColors.text,
    surfaceContainer: Colors.white,
    outline: const Color(0xFFE5D4C8),
  );

  static ThemeData dark() => _build(
    brightness: Brightness.dark,
    surface: ChatFlexColors.carbon,
    onSurface: const Color(0xFFF8F5F2),
    surfaceContainer: const Color(0xFF202020),
    outline: const Color(0xFF363230),
  );

  static ThemeData _build({
    required Brightness brightness,
    required Color surface,
    required Color onSurface,
    required Color surfaceContainer,
    required Color outline,
  }) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: ChatFlexColors.orange,
      onPrimary: Colors.white,
      secondary: ChatFlexColors.amber,
      onSecondary: ChatFlexColors.carbon,
      error: const Color(0xFFBA3A35),
      onError: Colors.white,
      surface: surface,
      onSurface: onSurface,
      surfaceContainer: surfaceContainer,
      outline: outline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      fontFamily: 'packages/design_system/ChatFlexArabic',
      fontFamilyFallback: const ['Arial', 'sans-serif'],
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: surface,
        foregroundColor: onSurface,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: outline.withValues(alpha: .72)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceContainer,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(
            color: ChatFlexColors.orange,
            width: 1.5,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ChatFlexColors.orangeStrong,
          foregroundColor: Colors.white,
          minimumSize: const Size(44, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}
