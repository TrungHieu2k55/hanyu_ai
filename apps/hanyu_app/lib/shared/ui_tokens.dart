import 'package:flutter/material.dart';

const brandTeal = Color(0xFF006F79);
const onBrand = Colors.white;
const onBrandMuted = Color(0xFFE6F4F1);

class HanyuColors {
  const HanyuColors({
    required this.page,
    required this.surface,
    required this.ink,
    required this.heading,
    required this.muted,
    required this.soft,
    required this.border,
    required this.control,
    required this.interactive,
    required this.warm,
    required this.warmSurface,
    required this.danger,
    required this.dangerSurface,
    required this.success,
    required this.successSurface,
    required this.grid,
    required this.guide,
  });

  static const light = HanyuColors(
    page: Color(0xFFF8FAFC),
    surface: Colors.white,
    ink: Color(0xFF0F172A),
    heading: Color(0xFF123E46),
    muted: Color(0xFF566E74),
    soft: Color(0xFFE6F4F1),
    border: Color(0xFFE2E8F0),
    control: Color(0xFF718B90),
    interactive: brandTeal,
    warm: Color(0xFF8B4A27),
    warmSurface: Color(0xFFFEF3C7),
    danger: Color(0xFFB91C1C),
    dangerSurface: Color(0xFFFEF2F2),
    success: Color(0xFF047857),
    successSurface: Color(0xFFECFDF5),
    grid: Color(0xFFB4CCD0),
    guide: Color(0xFFDFEBED),
  );

  static const dark = HanyuColors(
    page: Color(0xFF101C24),
    surface: Color(0xFF1B2C35),
    ink: Color(0xFFF0F7F8),
    heading: Color(0xFFE8F4F6),
    muted: Color(0xFFBCD2D7),
    soft: Color(0xFF28454B),
    border: Color(0xFF4B626C),
    control: Color(0xFF93B1BA),
    interactive: Color(0xFF82E7E0),
    warm: Color(0xFFFFD294),
    warmSurface: Color(0xFF49351D),
    danger: Color(0xFFFFB4AA),
    dangerSurface: Color(0xFF422522),
    success: Color(0xFF8AD9B0),
    successSurface: Color(0xFF19392D),
    grid: Color(0xFF58777D),
    guide: Color(0xFF344C51),
  );

  final Color page, surface, ink, heading, muted, soft, border, control;
  final Color interactive, warm, warmSurface, danger, dangerSurface;
  final Color success, successSurface, grid, guide;

  Color get brandPanel => identical(this, dark) ? surface : heading;
}

extension HanyuThemeContext on BuildContext {
  HanyuColors get hanyu => Theme.of(this).brightness == Brightness.dark
      ? HanyuColors.dark
      : HanyuColors.light;
}
