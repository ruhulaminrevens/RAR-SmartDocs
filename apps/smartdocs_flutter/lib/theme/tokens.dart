import 'package:flutter/painting.dart';

/// Colour tokens. Palette follows RAR AI Project OS DESIGN_GUIDE.md:
/// P07 Deep Navy as the base, P02 Electric Purple / Signal Cyan as
/// restrained accents. Every status colour is paired with a text label.
abstract final class AppColors {
  static const background = Color(0xFF060A14);
  static const panel = Color(0xFF0C1222);
  static const panelRaised = Color(0xFF111A2E);
  static const line = Color(0x2494A3FF);
  static const lineStrong = Color(0x3894A3FF);
  static const wash = Color(0x0D94A3FF);

  static const text = Color(0xFFE8EDF8);
  static const muted = Color(0xFF9AA6C0);
  static const dim = Color(0xFF7D89A6);

  static const cyan = Color(0xFF5DD8FF);
  static const violet = Color(0xFF8B6CFF);
  static const violetDeep = Color(0xFF6D35FF);
  static const blue = Color(0xFF3D8BFF);
  static const violetText = Color(0xFFB7A6FF);

  static const green = Color(0xFF3DDC97);
  static const amber = Color(0xFFF5B849);
  static const red = Color(0xFFFF7A85);

  static const paper = Color(0xFFFBF6E7);
  static const paperShade = Color(0xFFEFE5CA);
  static const ink = Color(0xFF2E2A22);
}

abstract final class AppFonts {
  static const body = 'Inter';
  static const display = 'SpaceGrotesk';
  static const mono = 'JetBrainsMono';
  static const bangla = 'NotoSansBengali';
  static const fallback = <String>[bangla];
}

abstract final class AppRadii {
  static const card = 16.0;
  static const control = 12.0;
  static const chip = 999.0;
}

/// Spacing scale (4 px unit).
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 28.0;
}
