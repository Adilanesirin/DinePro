import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// ── Colors (ported 1:1 from theme.ts) ──────────────────────────────────────
class AppColors {
  static const primary = Color(0xFF3A7D44);
  static const primaryLight = Color(0xFF5A9E5A);
  static const primaryDark = Color(0xFF2C5F2E);

  static const green = Color(0xFF3D7A2A); // used across screens as the "brand" green
  static const blue = Color(0xFF1565C0);
  static const purple = Color(0xFF6A1B9A);

  static const background = Color(0xFFF5F5F0);
  static const white = Colors.white;
  static const card = Colors.white;

  static const textPrimary = Color(0xFF1A1A1A);
  static const textSecondary = Color(0xFF6B6B6B);
  static const textMuted = Color(0xFFA0A0A0);

  static const border = Color(0xFFEEEDE8);
  static const error = Color(0xFFE53935);
  static const success = Color(0xFF43A047);
}

class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;
}

/// ── Responsive scale helper ─────────────────────────────────────────────────
/// Mirrors your RN `rs()/fs()` functions: (screenWidth / 390) * n
double rs(BuildContext context, double n) {
  final width = MediaQuery.of(context).size.width;
  return (width / 390) * n;
}

/// App headline font. Inter has a clear, standard Indian rupee glyph on Android.
TextStyle headlineFont({
  required double fontSize,
  FontWeight fontWeight = FontWeight.w800,
  Color color = AppColors.textPrimary,
  double? height,
}) {
  return GoogleFonts.inter(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
  );
}

final ThemeData appTheme = ThemeData(
  useMaterial3: true,
  scaffoldBackgroundColor: AppColors.background,
  fontFamily: GoogleFonts.inter().fontFamily,
  colorScheme: ColorScheme.fromSeed(seedColor: AppColors.green),
);
