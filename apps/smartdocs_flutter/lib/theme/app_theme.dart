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
      displaySmall: display(30, FontWeight.w700),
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
      fillColor: palette.background,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.lineStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent, width: 1.5),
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
