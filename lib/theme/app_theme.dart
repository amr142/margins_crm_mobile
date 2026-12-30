import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../l10n/l10n.dart';

/// Margins brand colors, sampled from the company logo.
class AppColors {
  static const espresso = Color(0xFF291A16);
  static const espresso2 = Color(0xFF3A2822);
  static const espressoLine = Color(0xFF4A3730);
  static const gold = Color(0xFFC6A45A);
  static const goldSoft = Color(0xFFF3EAD6);
  static const goldText = Color(0xFF5C4310);
  static const goldDark = Color(0xFF7A5B12);
  static const cream = Color(0xFFF7F3EC);
  static const surface = Color(0xFFFFFFFF);
  static const line = Color(0xFFE8E0D4);
  static const lineSoft = Color(0xFFF0E9DE);
  static const ink = Color(0xFF1F1512);
  static const muted = Color(0xFF6B5E55);
  static const mutedOnDark = Color(0xFFBFB2A5);

  static const green = Color(0xFF1F6340);
  static const greenSoft = Color(0xFFE3F1E8);
  static const red = Color(0xFF8C3517);
  static const redSoft = Color(0xFFF8E3DA);
  static const amber = Color(0xFF6B4F0E);
  static const amberSoft = Color(0xFFF6EDCF);
  static const blue = Color(0xFF2F4A63);
  static const blueSoft = Color(0xFFE2EAF2);
  static const grey = Color(0xFF4A3B34);
  static const greySoft = Color(0xFFE7E1DC);
}

class AppText {
  /// Tests turn this off: Google Fonts are downloaded at run time.
  static bool useGoogleFonts = true;

  /// Jost (titles) and Inter (text); Cairo for both in Arabic, which they do not cover.
  static TextStyle _font(String family, TextStyle style) {
    if (!useGoogleFonts) {
      return style.copyWith(fontFamily: L10n.isArabic ? 'Cairo' : family);
    }
    if (L10n.isArabic) return GoogleFonts.cairo(textStyle: style);
    return family == 'Jost'
        ? GoogleFonts.jost(textStyle: style)
        : GoogleFonts.inter(textStyle: style);
  }

  static TextStyle display(
    double size, {
    Color color = AppColors.ink,
    FontWeight weight = FontWeight.w500,
  }) => _font(
    'Jost',
    TextStyle(fontSize: size, fontWeight: weight, color: color, height: 1.15),
  );

  static TextStyle body(
    double size, {
    Color color = AppColors.ink,
    FontWeight weight = FontWeight.w400,
    double? height,
  }) => _font(
    'Inter',
    TextStyle(fontSize: size, fontWeight: weight, color: color, height: height),
  );

  static TextStyle label({Color color = AppColors.muted}) => _font(
    'Inter',
    TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: color,
      letterSpacing: 0.9,
    ),
  );
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.gold,
      primary: AppColors.espresso,
      onPrimary: AppColors.cream,
      secondary: AppColors.gold,
      onSecondary: AppColors.espresso,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      error: AppColors.red,
    ),
    scaffoldBackgroundColor: AppColors.cream,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: AppColors.line),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: !AppText.useGoogleFonts
          ? (L10n.isArabic ? 'Cairo' : 'Inter')
          : (L10n.isArabic
                ? GoogleFonts.cairo().fontFamily
                : GoogleFonts.inter().fontFamily),
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.cream,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: AppText.display(22),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.cream,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppColors.gold, width: 1.5),
      ),
      labelStyle: AppText.body(13, color: AppColors.muted),
      hintStyle: AppText.body(14, color: AppColors.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.espresso,
        foregroundColor: AppColors.cream,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: AppText.body(15, weight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.espresso,
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: AppColors.espresso),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: AppText.body(15, weight: FontWeight.w600),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.espresso,
      contentTextStyle: AppText.body(14, color: AppColors.cream),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.lineSoft,
      space: 1,
      thickness: 1,
    ),
  );
}
