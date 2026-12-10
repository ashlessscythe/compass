import 'package:compass/theme/app_colors.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/theme/app_typography.dart';
import 'package:compass/theme/compass_theme_extras.dart';
import 'package:compass/theme/compass_theme_id.dart';
import 'package:compass/theme/theme_backdrop_specs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Material 3 themes for Compass (dark-first).
abstract final class AppTheme {
  static ThemeData from(
    CompassThemeId id, {
    Color? customAccent,
  }) {
    final accent = customAccent ?? AppColors.accent;
    final accentSoft = Color.lerp(accent, Colors.white, 0.28)!;
    final accentDeep = Color.lerp(accent, Colors.black, 0.22)!;
    final backdrop = backdropForTheme(id);

    return switch (id) {
      CompassThemeId.dark => _dark(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        backdrop: backdrop,
        themeId: id,
      ),
      CompassThemeId.light => _light(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        backdrop: backdrop,
        themeId: id,
      ),
      CompassThemeId.gray => _gray(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        themeId: id,
      ),
      CompassThemeId.steelMist => _dark(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        scaffold: const Color(0xFF0B1018),
        surface: const Color(0xFF141B28),
        themeId: id,
        backdrop: backdrop,
      ),
      CompassThemeId.deepInk => _dark(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        scaffold: const Color(0xFF09080F),
        surface: const Color(0xFF15131F),
        themeId: id,
        backdrop: backdrop,
      ),
      CompassThemeId.auroraQuiet => _dark(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        scaffold: const Color(0xFF0A0E12),
        surface: const Color(0xFF12181F),
        themeId: id,
        backdrop: backdrop,
      ),
      CompassThemeId.fractalSoft => _dark(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        scaffold: const Color(0xFF0C0D12),
        surface: const Color(0xFF161822),
        themeId: id,
        backdrop: backdrop,
      ),
      CompassThemeId.meshHaze => _dark(
        accent: accent,
        accentSoft: accentSoft,
        accentDeep: accentDeep,
        scaffold: const Color(0xFF0B0C10),
        surface: const Color(0xFF15171F),
        themeId: id,
        backdrop: backdrop,
      ),
    };
  }

  /// Legacy helpers kept for call sites / tests.
  static ThemeData dark({Color? customAccent}) =>
      from(CompassThemeId.dark, customAccent: customAccent);

  static ThemeData light({Color? customAccent}) =>
      from(CompassThemeId.light, customAccent: customAccent);

  static ThemeData _gray({
    required Color accent,
    required Color accentSoft,
    required Color accentDeep,
    required CompassThemeId themeId,
  }) {
    const scaffold = AppColors.grayBackground;
    const surface = AppColors.grayElevated;
    final colorScheme = ColorScheme.dark(
      primary: accent,
      onPrimary: AppColors.foreground,
      secondary: accentSoft,
      onSecondary: scaffold,
      surface: surface,
      onSurface: const Color(0xFFE8EAEE),
      onSurfaceVariant: const Color(0xFFA8B0BE),
      error: AppColors.danger,
      onError: AppColors.foreground,
      outline: const Color(0x38FFFFFF),
      outlineVariant: const Color(0x22FFFFFF),
    );

    return _base(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackground: scaffold,
      textTheme: AppTypography.darkTextTheme(),
      systemOverlay: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: scaffold,
      ),
      accent: accent,
      extras: CompassThemeExtras(
        themeId: themeId,
        backdrop: ThemeBackdropSpec.none,
      ),
    );
  }

  static ThemeData _dark({
    required Color accent,
    required Color accentSoft,
    required Color accentDeep,
    required CompassThemeId themeId,
    required ThemeBackdropSpec backdrop,
    Color scaffold = AppColors.darkBackground,
    Color surface = AppColors.darkElevated,
  }) {
    final colorScheme = ColorScheme.dark(
      primary: accent,
      onPrimary: AppColors.foreground,
      secondary: accentSoft,
      onSecondary: scaffold,
      surface: surface,
      onSurface: AppColors.foreground,
      onSurfaceVariant: AppColors.foregroundMuted,
      error: AppColors.danger,
      onError: AppColors.foreground,
      outline: AppColors.borderDarkStrong,
      outlineVariant: AppColors.borderDark,
    );

    return _base(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackground: scaffold,
      textTheme: AppTypography.darkTextTheme(),
      systemOverlay: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: scaffold,
      ),
      accent: accent,
      extras: CompassThemeExtras(themeId: themeId, backdrop: backdrop),
    );
  }

  static ThemeData _light({
    required Color accent,
    required Color accentSoft,
    required Color accentDeep,
    required CompassThemeId themeId,
    required ThemeBackdropSpec backdrop,
  }) {
    final colorScheme = ColorScheme.light(
      primary: accentDeep,
      onPrimary: AppColors.foreground,
      secondary: accent,
      onSecondary: AppColors.foreground,
      surface: AppColors.lightElevated,
      onSurface: AppColors.foregroundOnLight,
      onSurfaceVariant: AppColors.foregroundMutedOnLight,
      error: AppColors.danger,
      onError: AppColors.foreground,
      outline: AppColors.borderLightStrong,
      outlineVariant: AppColors.borderLight,
    );

    return _base(
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackground: AppColors.lightBackground,
      textTheme: AppTypography.lightTextTheme(),
      systemOverlay: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: AppColors.lightBackground,
      ),
      accent: accent,
      extras: CompassThemeExtras(themeId: themeId, backdrop: backdrop),
    );
  }

  static ThemeData _base({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required Color scaffoldBackground,
    required TextTheme textTheme,
    required SystemUiOverlayStyle systemOverlay,
    required Color accent,
    required CompassThemeExtras extras,
  }) {
    final isDark = brightness == Brightness.dark;
    final scheme = _withTonalSurfaces(
      colorScheme,
      scaffold: scaffoldBackground,
      accent: accent,
      isDark: isDark,
    );
    final radius12 = BorderRadius.circular(AppRadius.md);
    final controlShape = RoundedRectangleBorder(borderRadius: radius12);
    const controlSize = Size(64, 48);
    final buttonText = textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBackground,
      canvasColor: scaffoldBackground,
      textTheme: textTheme,
      extensions: [extras],
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBackground.withValues(alpha: 0.92),
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: AppSpacing.xs,
        systemOverlayStyle: systemOverlay,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontFamily: AppTypography.displayFamily,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(color: scheme.onSurface, size: 22),
        actionsIconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: 22,
        ),
      ),
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 22),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(44),
          foregroundColor: scheme.onSurfaceVariant,
          highlightColor: scheme.onSurface.withValues(alpha: 0.08),
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        minVerticalPadding: AppSpacing.sm,
        minLeadingWidth: 24,
        horizontalTitleGap: AppSpacing.md,
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: textTheme.titleMedium,
        subtitleTextStyle: textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        shape: RoundedRectangleBorder(borderRadius: radius12),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scaffoldBackground,
        indicatorColor: accent.withValues(alpha: 0.18),
        labelTextStyle: WidgetStatePropertyAll(textTheme.labelMedium),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: controlSize,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: buttonText,
          shape: controlShape,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: controlSize,
          elevation: 0,
          backgroundColor: scheme.surfaceContainerHigh,
          foregroundColor: scheme.onSurface,
          textStyle: buttonText,
          shape: controlShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: controlSize,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          foregroundColor: scheme.onSurface,
          textStyle: buttonText,
          shape: controlShape,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          foregroundColor: isDark ? scheme.secondary : scheme.primary,
          textStyle: buttonText,
          shape: controlShape,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 44),
          textStyle: buttonText,
          selectedBackgroundColor: accent.withValues(alpha: 0.18),
          selectedForegroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: accent.withValues(alpha: 0.2),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        labelStyle: textTheme.labelLarge,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 14,
        ),
        hintStyle: textTheme.bodyLarge?.copyWith(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
        prefixIconColor: scheme.onSurfaceVariant,
        suffixIconColor: scheme.onSurfaceVariant,
        border: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        titleTextStyle: textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainer,
        modalBackgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.4),
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(
          borderRadius: radius12,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        textStyle: textTheme.bodyLarge,
        labelTextStyle: WidgetStatePropertyAll(textTheme.bodyLarge),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? scheme.surfaceContainerHighest
            : AppColors.foregroundOnLight,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: isDark ? scheme.onSurface : AppColors.foreground,
        ),
        actionTextColor: isDark ? scheme.secondary : AppColors.accentSoft,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.md,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: radius12,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark
              ? scheme.surfaceContainerHighest
              : AppColors.foregroundOnLight,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        textStyle: textTheme.labelMedium?.copyWith(
          color: isDark ? scheme.onSurface : AppColors.foreground,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: Colors.transparent,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : scheme.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? accent
              : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : scheme.outline,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: textTheme.bodyLarge,
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: radius12),
          ),
        ),
      ),
    );
  }

  /// Fills in the Material 3 container roles that [ColorScheme.dark] and
  /// [ColorScheme.light] otherwise default to the purple baseline palette,
  /// so tonal buttons, chips, menus and sheets stay on the steel accent.
  static ColorScheme _withTonalSurfaces(
    ColorScheme scheme, {
    required Color scaffold,
    required Color accent,
    required bool isDark,
  }) {
    final surface = scheme.surface;
    final ink = scheme.onSurface;
    Color step(double t) => Color.lerp(surface, ink, t)!;
    return scheme.copyWith(
      surfaceTint: Colors.transparent,
      surfaceDim: scaffold,
      surfaceBright: step(isDark ? 0.08 : 0.0),
      surfaceContainerLowest: scaffold,
      surfaceContainerLow: Color.lerp(scaffold, surface, isDark ? 0.7 : 1)!,
      surfaceContainer: surface,
      surfaceContainerHigh: step(isDark ? 0.045 : 0.03),
      surfaceContainerHighest: step(isDark ? 0.09 : 0.06),
      primaryContainer: accent.withValues(alpha: isDark ? 0.22 : 0.14),
      onPrimaryContainer: isDark
          ? Color.lerp(accent, Colors.white, 0.55)!
          : Color.lerp(accent, Colors.black, 0.45)!,
      secondaryContainer: accent.withValues(alpha: isDark ? 0.18 : 0.12),
      onSecondaryContainer: isDark
          ? Color.lerp(accent, Colors.white, 0.6)!
          : Color.lerp(accent, Colors.black, 0.5)!,
      tertiary: AppColors.success,
      onTertiary: AppColors.foregroundOnLight,
      tertiaryContainer: AppColors.success.withValues(alpha: 0.16),
      onTertiaryContainer: isDark
          ? Color.lerp(AppColors.success, Colors.white, 0.4)!
          : Color.lerp(AppColors.success, Colors.black, 0.5)!,
      errorContainer: AppColors.danger.withValues(alpha: 0.16),
      onErrorContainer: isDark
          ? Color.lerp(AppColors.danger, Colors.white, 0.45)!
          : Color.lerp(AppColors.danger, Colors.black, 0.35)!,
      inverseSurface: isDark ? AppColors.lightElevated : AppColors.darkElevated,
      onInverseSurface: isDark
          ? AppColors.foregroundOnLight
          : AppColors.foreground,
      inversePrimary: isDark ? AppColors.accentDeep : AppColors.accentSoft,
      shadow: Colors.black,
      scrim: Colors.black,
    );
  }
}
