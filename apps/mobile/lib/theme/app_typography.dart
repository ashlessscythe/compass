import 'package:compass/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Typography tokens for Compass.
///
/// Display: Space Grotesk · Body/UI: Inter. Both are bundled in
/// `assets/fonts` and declared in `pubspec.yaml`, so every weight resolves to
/// a real font file offline (no runtime download, no synthesized bold).
abstract final class AppTypography {
  static const String displayFamily = 'Space Grotesk';
  static const String bodyFamily = 'Inter';

  static TextTheme darkTextTheme() => _build(Brightness.dark);

  static TextTheme lightTextTheme() => _build(Brightness.light);

  /// Tabular figures for counts and quantities, so digits line up.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextTheme _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? AppColors.foreground : AppColors.foregroundOnLight;
    final muted = isDark
        ? AppColors.foregroundMuted
        : AppColors.foregroundMutedOnLight;

    TextStyle display(
      double size,
      FontWeight weight, {
      double letterSpacing = 0,
      double height = 1.2,
    }) => TextStyle(
      fontFamily: displayFamily,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: primary,
    );

    TextStyle body(
      double size,
      FontWeight weight, {
      Color? color,
      double letterSpacing = 0,
      double height = 1.4,
    }) => TextStyle(
      fontFamily: bodyFamily,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: color ?? primary,
    );

    return TextTheme(
      displayLarge: display(
        48,
        FontWeight.w600,
        letterSpacing: -1.5,
        height: 1.1,
      ),
      displayMedium: display(
        36,
        FontWeight.w600,
        letterSpacing: -1,
        height: 1.15,
      ),
      displaySmall: display(
        30,
        FontWeight.w600,
        letterSpacing: -0.6,
        height: 1.15,
      ),
      headlineLarge: display(
        24,
        FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.25,
      ),
      headlineMedium: display(
        20,
        FontWeight.w600,
        letterSpacing: -0.2,
        height: 1.3,
      ),
      headlineSmall: display(
        18,
        FontWeight.w600,
        letterSpacing: -0.1,
        height: 1.3,
      ),
      titleLarge: body(18, FontWeight.w600, letterSpacing: -0.2, height: 1.3),
      titleMedium: body(16, FontWeight.w500, letterSpacing: -0.1, height: 1.35),
      titleSmall: body(14, FontWeight.w600, color: muted, height: 1.35),
      bodyLarge: body(16, FontWeight.w400, height: 1.5),
      bodyMedium: body(14, FontWeight.w400, color: muted, height: 1.45),
      bodySmall: body(12.5, FontWeight.w400, color: muted, height: 1.4),
      labelLarge: body(14, FontWeight.w500, letterSpacing: 0.1, height: 1.3),
      labelMedium: body(12, FontWeight.w500, color: muted, height: 1.3),
      // Section overlines ("PLACES"), badges and metric captions.
      labelSmall: body(
        11,
        FontWeight.w600,
        color: muted,
        letterSpacing: 0.8,
        height: 1.3,
      ),
    );
  }
}
