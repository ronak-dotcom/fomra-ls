import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppColors {
  // ── Brand ── corporate navy ─────────────────────────────────────────────────
  // The accent colours below change with the theme: a deep navy family on
  // white, lighter tints on dark surfaces (navy text on near-black is
  // unreadable). [dark] is set by the app's builder whenever the theme
  // changes, and the whole tree rebuilds (see main.dart). Theme data itself
  // reads the fixed `*Light` / `*Dark` values, never these getters.
  static bool dark = false;

  static const Color primaryOnLight = Color(0xFF1F4E9C);
  static const Color primaryOnDark  = Color(0xFF5B8DEF);
  /// Button fill on dark: deep enough for white text (5:1).
  static const Color buttonOnDark   = Color(0xFF2F6BD1);
  static const Color successOnLight = Color(0xFF15803D);
  static const Color successOnDark  = Color(0xFF34C27A);
  static const Color warningOnLight = Color(0xFFB45309);
  static const Color warningOnDark  = Color(0xFFF0A53A);
  static const Color errorOnLight   = Color(0xFFB91C1C);
  static const Color errorOnDark    = Color(0xFFF87171);

  static Color get primary      => dark ? primaryOnDark : primaryOnLight;
  static Color get primaryLight => dark ? const Color(0xFF8FB2F5) : const Color(0xFF3E6DB5);
  static Color get primaryDark  => dark ? const Color(0xFF3B6FD4) : const Color(0xFF173E7A);
  static Color get secondary    => purple;
  static Color get accent       => primary;
  static const Color accentLight = Color(0xFFD9A21B);
  static Color get purple       => dark ? const Color(0xFFA493F0) : const Color(0xFF5E4DB2);
  static Color get cyan         => dark ? const Color(0xFF22B8CF) : const Color(0xFF0E7490);

  /// Navy chrome: the side bar, drawer and dark buttons.
  static const Color navy        = Color(0xFF0F1E36);
  static const Color navySoft    = Color(0xFF1E3358);

  // ── Accents ─────────────────────────────────────────────────────────────────
  // "Ink" is the navy chrome; gold marks a point of contact / top performer.
  static const Color ink          = navy;
  static const Color inkSoft      = navySoft;
  static const Color gold         = Color(0xFFC9A45C);
  static const Color goldLight    = Color(0xFFE7CF97);

  // ── Surface (light) ─────────────────────────────────────────────────────────
  // Cool grey page, white cards edged by a hairline border.
  static const Color background   = Color(0xFFF4F6F9);
  static const Color surface      = Color(0xFFFFFFFF);
  static const Color surfaceVar   = Color(0xFFEEF1F5);
  static const Color border       = Color(0xFFDDE2E9);

  // ── Text (light) ─────────────────────────────────────────────────────────────
  // One cool-grey family, each step readable on white.
  static const Color textPrimary   = Color(0xFF111827); // 17.7:1
  static const Color textSecondary = Color(0xFF4B5563); // 7.6:1
  static const Color textTertiary  = Color(0xFF6B7280); // 4.8:1

  // ── Dark surfaces ──────────────────────────────────────────────────────────────
  // Deep navy-charcoal, so dark mode reads as the same brand.
  static const Color darkBackground    = Color(0xFF0B1120);
  static const Color darkBackgroundEnd = Color(0xFF0B1120);
  static const Color darkSurface       = Color(0xFF151C2C);
  static const Color darkSurfaceVar    = Color(0xFF1E2738);
  static const Color darkBorder        = Color(0xFF29344A);
  static const Color darkDivider       = Color(0xFF232D40);
  static const Color sidebarDark       = Color(0xFF0A1222);
  static const Color darkNavBar        = Color(0xF20F1729);
  static const Color darkTextPrimary   = Color(0xFFF1F5F9);
  static const Color darkTextSecondary = Color(0xFFAAB4C3); // 8.0:1 on cards
  static const Color darkTextTertiary  = Color(0xFF8792A5); // 5.0:1 on cards

  /// Subtle modal scrim for centered dialogs — lighter than Flutter's default black54.
  static const Color modalScrim = Color(0x40000000); // black @ 25%

  // ── Semantic ─────────────────────────────────────────────────────────────────
  // Deep tones on white (all 5:1 or better), lighter ones on dark.
  static Color get success => dark ? successOnDark : successOnLight;
  static Color get warning => dark ? warningOnDark : warningOnLight;
  static Color get error   => dark ? errorOnDark : errorOnLight;
  static Color get info    => primary;

  // ── Gradients ────────────────────────────────────────────────────────────────
  // Flat on purpose: the corporate look uses solid fills.
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primaryOnLight, primaryOnLight],
  );

  /// Navy hero surfaces (the Home welcome card).
  static const LinearGradient heroGradient = LinearGradient(
    colors: [Color(0xFF16294A), navy],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Deep charcoal page background for dark dashboard.
  static const LinearGradient darkPageGradient = LinearGradient(
    colors: [darkBackground, darkBackgroundEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Subtle dark navbar wash (used under backdrop blur).
  static const LinearGradient darkNavGradient = LinearGradient(
    colors: [Color(0xFF111A2D), Color(0xFF111A2D)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // ── Radius tokens ───────────────────────────────────────────────────────────
  // Slightly rounded: crisp, corporate.
  static const double radiusXs = 6;  // chips, small controls
  static const double radiusSm = 8;  // buttons, inputs
  static const double radiusMd = 8;  // cards
  static const double radiusLg = 10; // large cards, bottom sheets
  static const double radiusXl = 12; // hero surfaces

  // ── Shadow tokens ─────────────────────────────────────────────────────────────
  // Cards sit on a hairline border; the shadow only hints at lift.
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x0A0F1E36), blurRadius: 2, offset: Offset(0, 1)),
  ];

  static const List<BoxShadow> elevatedShadow = [
    BoxShadow(color: Color(0x140F1E36), blurRadius: 16, offset: Offset(0, 6)),
    BoxShadow(color: Color(0x0A0F1E36), blurRadius: 3,  offset: Offset(0, 1)),
  ];

  /// Soft elevation for dark cards — no heavy glows.
  static const List<BoxShadow> darkCardShadow = [
    BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x1A000000), blurRadius: 4,  offset: Offset(0, 1)),
  ];

  static const List<BoxShadow> darkElevatedShadow = [
    BoxShadow(color: Color(0x50000000), blurRadius: 24, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x26000000), blurRadius: 8,  offset: Offset(0, 2)),
  ];

  static List<BoxShadow> coloredShadow(Color color) => [
    BoxShadow(color: color.withValues(alpha: 0.12), blurRadius: 6, offset: const Offset(0, 2)),
  ];
}

/// Spacing scale from the design brief: 4 · 8 · 12 · 16 · 24 · 32 · 48.
/// Use these instead of magic numbers so gaps stay consistent app-wide.
class AppSpacing {
  const AppSpacing._();
  static const double xxs = 4;
  static const double xs  = 8;
  static const double sm  = 12;
  static const double md  = 16;
  static const double lg  = 24;
  static const double xl  = 32;
  static const double xxl = 48;

  // Ready-made SizedBox gaps for column/row layouts.
  static const SizedBox gapXxs = SizedBox(height: xxs, width: xxs);
  static const SizedBox gapXs  = SizedBox(height: xs,  width: xs);
  static const SizedBox gapSm  = SizedBox(height: sm,  width: sm);
  static const SizedBox gapMd  = SizedBox(height: md,  width: md);
  static const SizedBox gapLg  = SizedBox(height: lg,  width: lg);
  static const SizedBox gapXl  = SizedBox(height: xl,  width: xl);
}

/// Consistent icon sizing from the brief: primary 28 · secondary 22 · small 18.
class AppIconSize {
  const AppIconSize._();
  static const double primary   = 28;
  static const double secondary = 22;
  static const double small     = 18;
}

/// Motion tokens — brief calls for 150–250ms with easing.
class AppMotion {
  const AppMotion._();
  static const Duration fast   = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 200);
  static const Duration slow   = Duration(milliseconds: 250);
  static const Curve curve     = Curves.easeOutCubic;
}

const _fontFamily = 'Inter';
const _tabular = [FontFeature.tabularFigures()];

TextTheme _textTheme({
  required Color primary,
  required Color secondary,
  required Color tertiary,
}) =>
    TextTheme(
      // Semibold headings with light tracking; tabular figures on the big
      // numbers so counts line up.
      displayLarge:  TextStyle(fontSize: 40, fontWeight: FontWeight.w600, letterSpacing: -0.8, height: 1.1,  color: primary, fontFeatures: _tabular),
      displayMedium: TextStyle(fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: -0.6, height: 1.15, color: primary, fontFeatures: _tabular),
      headlineLarge: TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.5, height: 1.2,  color: primary),
      headlineMedium:TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3, height: 1.25, color: primary),
      titleLarge:    TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.2, height: 1.3,  color: primary),
      titleMedium:   TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.1, height: 1.35, color: primary),
      titleSmall:    TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.0,  height: 1.35, color: primary),
      bodyLarge:     TextStyle(fontSize: 16, fontWeight: FontWeight.w400, letterSpacing: 0.0, height: 1.5, color: primary),
      bodyMedium:    TextStyle(fontSize: 15, fontWeight: FontWeight.w400, letterSpacing: 0.0, height: 1.5, color: secondary),
      bodySmall:     TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, letterSpacing: 0.0, height: 1.45, color: secondary),
      labelLarge:    TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, letterSpacing: 0.0, color: primary),
      labelMedium:   TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.2,  color: secondary),
      labelSmall:    TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5,  color: tertiary),
    );

ThemeData appTheme() {
  const fontFamily = _fontFamily;

  final textTheme = _textTheme(
    primary: AppColors.textPrimary,
    secondary: AppColors.textSecondary,
    tertiary: AppColors.textTertiary,
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: fontFamily,
    textTheme: textTheme,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primaryOnLight,
      primary:   AppColors.primaryOnLight,
      secondary: AppColors.navySoft,
      tertiary:  AppColors.primaryOnLight,
      surface:   AppColors.surface,
      error:     AppColors.errorOnLight,
    ),
    scaffoldBackgroundColor: AppColors.background,
    // White bars with navy text and a hairline underneath.
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      shape: Border(bottom: BorderSide(color: AppColors.border)),
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: AppColors.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      iconTheme: IconThemeData(color: AppColors.textPrimary),
    ),
    drawerTheme: const DrawerThemeData(backgroundColor: AppColors.navy),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusMd),
        side: const BorderSide(color: AppColors.border, width: 1),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primaryOnLight,
        foregroundColor: Colors.white,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSm)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.0),
      ),
    ),
    // FilledButton had no theme, so in dark mode Material derived a dark
    // label colour for the blue fill (grey "Create Task" text). Match the
    // elevated button: white text, same size and shape.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primaryOnLight,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSm)),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.0),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primaryOnLight,
        side: const BorderSide(color: AppColors.border, width: 1),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSm)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primaryOnLight,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.primaryOnLight, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.errorOnLight),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.errorOnLight, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: const TextStyle(
          fontFamily: fontFamily,
          color: AppColors.textTertiary,
          fontSize: 14),
      labelStyle: const TextStyle(
          fontFamily: fontFamily,
          color: AppColors.textSecondary,
          fontSize: 14),
    ),
    chipTheme: ChipThemeData(
      // Colour is required: without it a chip whose label sets no colour
      // paints white, invisible on light surfaces.
      labelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.textPrimary),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusXs)),
      side: const BorderSide(color: AppColors.border),
    ),
    tabBarTheme: const TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.tab,
      labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w600),
      unselectedLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w400),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.primaryOnLight,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusSm)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.textPrimary,
      contentTextStyle: const TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
          fontSize: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusSm)),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: const DividerThemeData(
        color: AppColors.border, thickness: 1, space: 1),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusLg)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusSm)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppColors.radiusXl))),
    ),
  );
}

ThemeData appThemeDark() {
  const fontFamily = _fontFamily;

  final textTheme = _textTheme(
    primary: AppColors.darkTextPrimary,
    secondary: AppColors.darkTextSecondary,
    tertiary: AppColors.darkTextTertiary,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: fontFamily,
    textTheme: textTheme,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primaryOnDark,
      brightness: Brightness.dark,
      primary:   AppColors.primaryOnDark,
      secondary: AppColors.navySoft,
      tertiary:  AppColors.primaryOnDark,
      surface:   AppColors.darkSurface,
      onSurface: AppColors.darkTextPrimary,
      error:     AppColors.errorOnDark,
    ),
    scaffoldBackgroundColor: AppColors.darkBackground,
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF111A2D),
      foregroundColor: AppColors.darkTextPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      shape: Border(bottom: BorderSide(color: AppColors.darkBorder)),
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: AppColors.darkTextPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      iconTheme: IconThemeData(color: AppColors.darkTextPrimary),
    ),
    drawerTheme: const DrawerThemeData(backgroundColor: AppColors.sidebarDark),
    cardTheme: CardThemeData(
      color: AppColors.darkSurface,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusMd),
        side: const BorderSide(color: AppColors.darkBorder, width: 1),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.buttonOnDark,
        foregroundColor: Colors.white,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSm)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.0),
      ),
    ),
    // FilledButton had no theme, so in dark mode Material derived a dark
    // label colour for the blue fill (grey "Create Task" text). Match the
    // elevated button: white text, same size and shape.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.buttonOnDark,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSm)),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.0),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primaryOnDark,
        side: const BorderSide(color: AppColors.darkBorder, width: 1),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppColors.radiusSm)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primaryOnDark,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.darkSurfaceVar,
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.darkBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.darkBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.primaryOnDark, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.errorOnDark),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        borderSide: const BorderSide(color: AppColors.errorOnDark, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: const TextStyle(
          fontFamily: fontFamily,
          color: AppColors.darkTextTertiary,
          fontSize: 14),
      labelStyle: const TextStyle(
          fontFamily: fontFamily,
          color: AppColors.darkTextSecondary,
          fontSize: 14),
    ),
    chipTheme: ChipThemeData(
      labelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.darkTextPrimary),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusXs)),
      side: const BorderSide(color: AppColors.darkBorder),
    ),
    tabBarTheme: const TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.tab,
      labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w600),
      unselectedLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w400),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.buttonOnDark,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusSm)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.darkSurface,
      contentTextStyle: const TextStyle(
          fontFamily: fontFamily,
          color: AppColors.darkTextPrimary,
          fontSize: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusSm)),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: const DividerThemeData(
        color: AppColors.darkDivider, thickness: 1, space: 1),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusLg)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppColors.radiusSm)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppColors.radiusXl))),
    ),
  );
}
