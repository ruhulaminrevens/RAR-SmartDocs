import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData buildAppTheme({bool light = false}) {
  final palette = Palette(light);
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.action,
    brightness: light ? Brightness.light : Brightness.dark,
  ).copyWith(
    primary: palette.accent,
    onPrimary: palette.panel,
    secondary: palette.secondary,
    secondaryContainer: palette.selection,
    onSecondaryContainer: palette.accent,
    surface: palette.panel,
    onSurface: palette.text,
    onSurfaceVariant: palette.muted,
    outline: palette.lineStrong,
    outlineVariant: palette.line,
    error: palette.red,
  );

  final base = TextStyle(
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.fallback,
    color: palette.text,
  );

  TextStyle display(double size, FontWeight weight) => base.copyWith(
        fontFamily: AppFonts.display,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: -0.4,
        height: 1.15,
      );

  return ThemeData(
    useMaterial3: true,
    brightness: scheme.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.fallback,
    textTheme: TextTheme(
      displaySmall: display(32, FontWeight.w700),
      headlineSmall: display(22, FontWeight.w500),
      titleLarge: display(18, FontWeight.w500),
      titleMedium: base.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      bodyLarge: base.copyWith(fontSize: 15, height: 1.5),
      bodyMedium: base.copyWith(fontSize: 14, height: 1.5),
      bodySmall: base.copyWith(fontSize: 12, height: 1.45, color: palette.muted),
      labelLarge: base.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      labelMedium: base.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: palette.muted),
      labelSmall: base.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.85,
        color: palette.dim,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.glass,
      selectedColor: palette.selection,
      checkmarkColor: palette.accent,
      side: BorderSide(color: palette.line),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      labelStyle: base.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: palette.muted),
      secondaryLabelStyle: base.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: palette.text),
      showCheckmark: true,
      disabledColor: palette.disabledFill,
    ),
    drawerTheme: DrawerThemeData(backgroundColor: palette.panel, surfaceTintColor: Colors.transparent),
    badgeTheme: BadgeThemeData(backgroundColor: palette.accent, textColor: palette.panel),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.accent, linearTrackColor: palette.line),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      textStyle: base.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      disabledForegroundColor: palette.disabledText,
      disabledBackgroundColor: palette.disabledFill,
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      textStyle: base.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      disabledForegroundColor: palette.disabledText,
    )),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
      textStyle: base.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      disabledForegroundColor: palette.disabledText,
    )),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(disabledForegroundColor: palette.disabledText)),
    dividerColor: palette.line,
    dividerTheme: DividerThemeData(color: palette.line, thickness: 1),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.panelRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: palette.line),
      ),
    ),
    iconTheme: IconThemeData(color: palette.muted, size: 20),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.panelRaised,
      contentTextStyle: TextStyle(color: palette.text, fontSize: 14, fontFamilyFallback: AppFonts.fallback),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.lineStrong),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.wash,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: palette.lineStrong.withAlpha(140)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: palette.accent, width: 1.6),
      ),
      hintStyle: TextStyle(color: palette.dim),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.panelRaised,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      textStyle: TextStyle(color: palette.text, fontSize: 12),
    ),
    focusColor: palette.accent.withAlpha(38),
    hoverColor: palette.accent.withAlpha(18),
    splashFactory: InkRipple.splashFactory,
  );
}

TextStyle monoStyle(BuildContext context) => TextStyle(
  fontFamily: AppFonts.mono,
  fontFamilyFallback: AppFonts.fallback,
  fontSize: 12,
  color: Palette.of(context).muted,
);
