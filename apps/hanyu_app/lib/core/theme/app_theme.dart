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
    return ThemeData(
      useMaterial3: true,
      visualDensity: learner ? VisualDensity.standard : null,
      materialTapTargetSize: learner ? MaterialTapTargetSize.padded : null,
      fontFamily: learner ? 'Inter' : null,
      fontFamilyFallback: [
        if (learner) 'Noto Sans SC',
        'Microsoft YaHei',
        'Noto Sans CJK SC',
        'sans-serif',
      ],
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
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          backgroundColor: brandTeal,
          foregroundColor: onBrand,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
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
      textTheme: TextTheme(
        bodyLarge: TextStyle(
          fontSize: 16,
          height: 1.5,
          color: dark ? c.ink : c.heading,
        ),
        bodyMedium: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: dark ? c.ink : c.heading,
        ),
        headlineLarge: TextStyle(fontWeight: FontWeight.w800, color: c.heading),
        headlineMedium: TextStyle(
          fontWeight: FontWeight.w800,
          color: c.heading,
        ),
        titleLarge: TextStyle(fontWeight: FontWeight.w700, color: c.heading),
      ),
    );
  }
}
