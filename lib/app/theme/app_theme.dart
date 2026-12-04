
import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_text_styles.dart';

class AppTheme {
  AppTheme._();

  // DARK THEME
  static ThemeData get dark {
    const c = _DarkPalette();

    return _build(
      brightness: Brightness.dark,
      scaffold: c.background,
      surface: c.surface,
      border: c.cardBorder,
      primary: c.primary,
      secondary: c.secondary,
      error: c.error,
      onPrimary: c.background,
      onSurface: c.textPrimary,
      textMuted: c.textSecondary,
      textFaint: c.textMuted,
      cardShadow: Colors.black.withOpacity(0.28),
    );
  }

  // LIGHT THEME
  static ThemeData get light {
    const c = _LightPalette();

    return _build(
      brightness: Brightness.light,
      scaffold: c.background,
      surface: c.surface,
      border: c.cardBorder,
      primary: c.primary,
      secondary: c.secondary,
      error: c.error,
      onPrimary: Colors.white,
      onSurface: c.textPrimary,
      textMuted: c.textSecondary,
      textFaint: c.textMuted,
      cardShadow: Colors.black.withOpacity(0.04),
    );
  }

  // COMMON THEME BUILDER
  static ThemeData _build({
    required Brightness brightness,
    required Color scaffold,
    required Color surface,
    required Color border,
    required Color primary,
    required Color secondary,
    required Color error,
    required Color onPrimary,
    required Color onSurface,
    required Color textMuted,
    required Color textFaint,
    required Color cardShadow,
  }) {
    final isDark = brightness == Brightness.dark;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      onSecondary: onPrimary,
      error: error,
      onError: Colors.white,
      surface: surface,
      onSurface: onSurface,
      onSurfaceVariant: textMuted,
      outline: border,
      outlineVariant: border,
      surfaceTint: primary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: scaffold,
      colorScheme: colorScheme,

      // GENERAL TEXT
      textTheme: TextTheme(
        headlineLarge: AppTextStyles.h1.copyWith(
          color: onSurface,
        ),
        headlineMedium: AppTextStyles.h2.copyWith(
          color: onSurface,
        ),
        headlineSmall: AppTextStyles.h3.copyWith(
          color: onSurface,
        ),
        bodyLarge: AppTextStyles.body.copyWith(
          color: onSurface,
        ),
        bodyMedium: AppTextStyles.body.copyWith(
          color: onSurface,
        ),
        bodySmall: AppTextStyles.caption.copyWith(
          color: textMuted,
        ),
        labelLarge: AppTextStyles.button.copyWith(
          color: onPrimary,
        ),
        labelMedium: AppTextStyles.label.copyWith(
          color: textMuted,
        ),
      ),

      // GENERAL ICONS
      iconTheme: IconThemeData(
        color: onSurface,
      ),

      // APP BAR
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        foregroundColor: onSurface,
        elevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(
          color: onSurface,
        ),
        titleTextStyle: AppTextStyles.h3.copyWith(
          color: onSurface,
        ),
      ),

      // CARDS
      cardTheme: CardThemeData(
        color: surface,
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: border,
            width: 1,
          ),
        ),
        shadowColor: cardShadow,
      ),

      // INPUT FIELDS
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? surface
            : Color.alphaBlend(
                primary.withOpacity(0.025),
                surface,
              ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: primary,
            width: 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: error,
            width: 1.5,
          ),
        ),
        hintStyle: AppTextStyles.bodyMuted.copyWith(
          color: textFaint,
        ),
        labelStyle: AppTextStyles.bodyMuted.copyWith(
          color: textMuted,
        ),
        prefixIconColor: textMuted,
        suffixIconColor: textMuted,
      ),

      // ELEVATED BUTTONS
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: primary.withOpacity(0.4),
          disabledForegroundColor: onPrimary.withOpacity(0.7),
          padding: const EdgeInsets.symmetric(
            vertical: 16,
            horizontal: 22,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: AppTextStyles.button.copyWith(
            color: onPrimary,
          ),
          elevation: 0,
        ),
      ),

      // TEXT BUTTONS
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: AppTextStyles.button,
        ),
      ),

      // OUTLINED BUTTONS
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: border),
          textStyle: AppTextStyles.button,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),

      // DIVIDERS
      dividerTheme: DividerThemeData(
        color: border,
        thickness: 1,
      ),

      // BOTTOM NAVIGATION
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: textFaint,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),

      // NAVIGATION BAR
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: primary.withOpacity(0.14),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => AppTextStyles.caption.copyWith(
            color: states.contains(WidgetState.selected)
                ? primary
                : textMuted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? primary
                : textMuted,
          ),
        ),
      ),

      // CHECKBOXES
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : Colors.transparent,
        ),
        checkColor: WidgetStateProperty.all(onPrimary),
        side: BorderSide(color: textMuted),
      ),

      // RADIO BUTTONS
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : textMuted,
        ),
      ),

      // SWITCHES
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : textMuted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary.withOpacity(0.35)
              : border,
        ),
      ),

      // PROGRESS INDICATORS
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: border,
        circularTrackColor: border,
      ),

      // DIALOGS
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        titleTextStyle: AppTextStyles.h3.copyWith(
          color: onSurface,
        ),
        contentTextStyle: AppTextStyles.body.copyWith(
          color: textMuted,
        ),
      ),

      // BOTTOM SHEETS
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(20),
          ),
        ),
      ),

      // SNACKBARS
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark
            ? colorScheme.surfaceContainerHighest
            : colorScheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: isDark
              ? colorScheme.onSurface
              : colorScheme.onInverseSurface,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

// DARK PALETTE
class _DarkPalette {
  const _DarkPalette();

  Color get background => AppColors.background;
  Color get surface => AppColors.surface;
  Color get cardBorder => AppColors.cardBorder;
  Color get primary => AppColors.primary;
  Color get secondary => AppColors.secondary;
  Color get error => AppColors.error;
  Color get textPrimary => AppColors.textPrimary;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
}

// LIGHT PALETTE
class _LightPalette {
  const _LightPalette();

  Color get background => AppColors.lBackground;
  Color get surface => AppColors.lSurface;
  Color get cardBorder => AppColors.lCardBorder;
  Color get primary => AppColors.lPrimary;
  Color get secondary => AppColors.lSecondary;
  Color get error => AppColors.lError;
  Color get textPrimary => AppColors.lTextPrimary;
  Color get textSecondary => AppColors.lTextSecondary;
  Color get textMuted => AppColors.lTextMuted;
}
