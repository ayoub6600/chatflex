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

    final dark = brightness == Brightness.dark;
    final base = ThemeData(brightness: brightness, useMaterial3: true);
    // Arabic letters need more room between lines than Latin ones, and a
    // touch more weight on titles so they read at a glance.
    final text = base.textTheme
        .apply(
          fontFamily: 'packages/design_system/ChatFlexArabic',
          bodyColor: onSurface,
          displayColor: onSurface,
        )
        .copyWith(
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontFamily: 'packages/design_system/ChatFlexArabic',
            fontWeight: FontWeight.w800,
            height: 1.35,
            color: onSurface,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontFamily: 'packages/design_system/ChatFlexArabic',
            fontWeight: FontWeight.w700,
            height: 1.4,
            color: onSurface,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontFamily: 'packages/design_system/ChatFlexArabic',
            fontWeight: FontWeight.w700,
            height: 1.4,
            color: onSurface,
          ),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(
            fontFamily: 'packages/design_system/ChatFlexArabic',
            height: 1.6,
            color: onSurface,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            fontFamily: 'packages/design_system/ChatFlexArabic',
            height: 1.55,
            color: onSurface,
          ),
        );
    final muted = onSurface.withValues(alpha: .62);

    return ThemeData(
      useMaterial3: true,
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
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
      // One soft look for every sheet, chip, dialog and snackbar in the app.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: onSurface.withValues(alpha: .22),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceContainer,
        side: BorderSide(color: outline),
        shape: const StadiumBorder(),
        // Without the bundled font and its line height, Arabic labels are cut
        // off inside the chip.
        labelStyle: TextStyle(
          fontFamily: 'packages/design_system/ChatFlexArabic',
          fontSize: 14,
          height: 1.5,
          color: onSurface,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF2C2826) : ChatFlexColors.text,
        contentTextStyle: const TextStyle(
          fontFamily: 'packages/design_system/ChatFlexArabic',
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dividerTheme: DividerThemeData(
        color: outline.withValues(alpha: .7),
        thickness: 1,
        space: 1,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF3A3532) : ChatFlexColors.text,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: const TextStyle(
          fontFamily: 'packages/design_system/ChatFlexArabic',
          color: Colors.white,
          fontSize: 13,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: ChatFlexColors.orange,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: ChatFlexColors.orange,
        selectionColor: ChatFlexColors.orange.withValues(alpha: .28),
        selectionHandleColor: ChatFlexColors.orange,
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
