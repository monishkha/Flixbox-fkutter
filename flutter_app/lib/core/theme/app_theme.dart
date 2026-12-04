import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  AppTheme._();

  static const Color bgDark = Color(0xFF07060F);
  static const Color railBg = Color(0xFF08080D);
  static const Color headerBg = Color(0xF20B0D17);
  static const Color surface = Color(0xFF12141F);
  static const Color surfaceElevated = Color(0xFF1A1D2B);
  static const Color accentPurple = Color(0xFF8B5CF6);
  static const Color accentLavender = Color(0xFFC46BFF);
  static const Color crimson = Color(0xFFE50914);
  static const Color textPrimary = Color(0xFFF5F6FA);
  static const Color textMuted = Color(0xFF9CA3AF);

  static ThemeData buildDarkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    final bodyTheme = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
      bodyColor: textPrimary,
      displayColor: textPrimary,
    );

    return base.copyWith(
      scaffoldBackgroundColor: bgDark,
      canvasColor: bgDark,
      colorScheme: const ColorScheme.dark(
        primary: accentPurple,
        secondary: accentLavender,
        surface: surface,
        onSurface: textPrimary,
      ),
      textTheme: bodyTheme.copyWith(
        displayLarge: GoogleFonts.outfit(
          color: textPrimary,
          fontWeight: FontWeight.w900,
        ),
        headlineLarge: GoogleFonts.outfit(
          color: textPrimary,
          fontWeight: FontWeight.w900,
        ),
        headlineMedium: GoogleFonts.outfit(
          color: textPrimary,
          fontWeight: FontWeight.w800,
        ),
        titleLarge: GoogleFonts.outfit(
          color: textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
      iconTheme: const IconThemeData(color: textPrimary),
      scrollbarTheme: const ScrollbarThemeData(
        thickness: WidgetStatePropertyAll(0),
      ),
    );
  }

  static TextStyle monoStyle({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w600,
    Color color = textPrimary,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}
