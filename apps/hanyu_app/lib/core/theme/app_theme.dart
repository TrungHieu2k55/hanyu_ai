import 'package:flutter/material.dart';

import '../../shared/ui_tokens.dart';

abstract final class AppTheme {
  static const ink = Color(0xFF123E46);
  static const jade = brandTeal;
  static const rice = Color(0xFFF8FAFC);
  static const vermilion = Color(0xFFB42318);
  static final ThemeData light = _build();
  static final ThemeData learner = _build(learner: true);
  static final ThemeData learnerDark = _build(learner: true, dark: true);

  static ThemeData _build({bool learner = false, bool dark = false}) {
    final c = dark ? HanyuColors.dark : HanyuColors.light;
    const inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    final fontFamily = learner ? 'Inter' : null;
    final fontFallback = [
      if (learner) 'Noto Sans SC',
      'Microsoft YaHei',
      'Noto Sans CJK SC',
      'sans-serif',
    ];
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    // Component styles replace the text theme, so they name the font again.
    TextStyle text(double size, FontWeight weight, Color color) => TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: weight,
      height: 1.4,
      letterSpacing: 0,
      color: color,
    );
    final buttonText = text(15, FontWeight.w600, c.ink);
    return ThemeData(
      useMaterial3: true,
      visualDensity: learner ? VisualDensity.standard : null,
      materialTapTargetSize: learner ? MaterialTapTargetSize.padded : null,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      colorScheme: ColorScheme.fromSeed(
        seedColor: jade,
        brightness: dark ? Brightness.dark : Brightness.light,
        primary: c.interactive,
        onPrimary: dark ? c.page : onBrand,
        primaryContainer: c.soft,
        onPrimaryContainer: c.ink,
        secondaryContainer: c.soft,
        onSecondaryContainer: c.ink,
        surface: c.surface,
        surfaceContainer: c.surface,
        onSurface: c.ink,
        onSurfaceVariant: c.muted,
        outline: c.control,
        outlineVariant: c.border,
        error: c.danger,
        errorContainer: c.dangerSurface,
        onErrorContainer: c.danger,
      ),
      scaffoldBackgroundColor: c.page,
      appBarTheme: AppBarTheme(
        backgroundColor: c.page,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.heading,
        scrolledUnderElevation: 0,
        titleTextStyle: text(20, FontWeight.w700, c.heading),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          backgroundColor: brandTeal,
          foregroundColor: onBrand,
          textStyle: buttonText,
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: buttonText,
          shape: buttonShape,
          side: BorderSide(color: c.control),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: text(14, FontWeight.w600, c.ink),
          shape: buttonShape,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.muted,
        titleTextStyle: text(16, FontWeight.w500, c.ink),
        subtitleTextStyle: text(14, FontWeight.w400, c.muted),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: c.border),
        showCheckmark: false,
        selectedColor: brandTeal,
        labelStyle: text(14, FontWeight.w600, c.ink).copyWith(
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? c.muted
                : states.contains(WidgetState.selected)
                ? onBrand
                : c.ink,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, space: 1, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: c.soft,
        linearMinHeight: 8,
        borderRadius: BorderRadius.circular(8),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: buttonShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text(20, FontWeight.w700, c.heading),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          side: BorderSide(color: c.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        border: inputBorder,
        hintStyle: dark ? TextStyle(color: c.muted) : null,
        enabledBorder: dark
            ? inputBorder.copyWith(borderSide: BorderSide(color: c.control))
            : null,
        focusedBorder: dark
            ? inputBorder.copyWith(
                borderSide: BorderSide(color: c.interactive, width: 2),
              )
            : null,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 76,
        backgroundColor: c.surface,
        indicatorColor: c.soft,
      ),
      // Material adds space between letters, which loosens Vietnamese text.
      textTheme: TextTheme(
        displaySmall: const TextStyle(letterSpacing: 0),
        bodyLarge: TextStyle(
          fontSize: 16,
          height: 1.5,
          letterSpacing: 0,
          color: dark ? c.ink : c.heading,
        ),
        bodyMedium: TextStyle(
          fontSize: 15,
          height: 1.5,
          letterSpacing: 0,
          color: dark ? c.ink : c.heading,
        ),
        bodySmall: const TextStyle(letterSpacing: 0),
        labelLarge: const TextStyle(
          letterSpacing: 0,
          fontWeight: FontWeight.w600,
        ),
        labelMedium: const TextStyle(letterSpacing: 0),
        labelSmall: const TextStyle(letterSpacing: 0),
        headlineLarge: TextStyle(fontWeight: FontWeight.w800, color: c.heading),
        headlineMedium: TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: c.heading,
        ),
        headlineSmall: TextStyle(fontWeight: FontWeight.w700, color: c.heading),
        titleLarge: TextStyle(fontWeight: FontWeight.w700, color: c.heading),
        titleMedium: TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: c.heading,
        ),
        titleSmall: const TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
    );
  }
}
