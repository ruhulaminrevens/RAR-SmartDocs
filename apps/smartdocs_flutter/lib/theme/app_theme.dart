import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData buildAppTheme() {
  const scheme = ColorScheme.dark(
    primary: AppColors.violetDeep,
    onPrimary: Colors.white,
    secondary: AppColors.cyan,
    onSecondary: AppColors.background,
    surface: AppColors.panel,
    onSurface: AppColors.text,
    error: AppColors.red,
    onError: AppColors.background,
    outline: AppColors.lineStrong,
  );

  const base = TextStyle(
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.fallback,
    color: AppColors.text,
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
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.fallback,
    textTheme: TextTheme(
      displaySmall: display(32, FontWeight.w500),
      headlineSmall: display(22, FontWeight.w500),
      titleLarge: display(18, FontWeight.w500),
      titleMedium: base.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      bodyLarge: base.copyWith(fontSize: 15, height: 1.5),
      bodyMedium: base.copyWith(fontSize: 14, height: 1.5),
      bodySmall: base.copyWith(fontSize: 12, height: 1.45, color: AppColors.muted),
      labelLarge: base.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
      labelMedium: base.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted),
      labelSmall: base.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.4,
        color: AppColors.dim,
      ),
    ),
    dividerColor: AppColors.line,
    iconTheme: const IconThemeData(color: AppColors.muted, size: 20),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.panelRaised,
      contentTextStyle: const TextStyle(color: AppColors.text, fontSize: 14, fontFamilyFallback: AppFonts.fallback),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.lineStrong),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0x99060A14),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.lineStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.cyan, width: 1.5),
      ),
      hintStyle: const TextStyle(color: AppColors.dim),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.panelRaised,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      textStyle: TextStyle(color: AppColors.text, fontSize: 12),
    ),
    focusColor: const Color(0x335DD8FF),
    hoverColor: const Color(0x1494A3FF),
    splashFactory: InkRipple.splashFactory,
  );
}

const monoStyle = TextStyle(
  fontFamily: AppFonts.mono,
  fontFamilyFallback: AppFonts.fallback,
  fontSize: 12,
  color: AppColors.muted,
);
