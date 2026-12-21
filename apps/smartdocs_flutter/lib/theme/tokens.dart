import 'package:flutter/material.dart';

/// Workspace surfaces, ink and functional colours. Pair status with text.
abstract final class AppColors {
  static const action = Color(0xFF1957DB);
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
  static const card = 18.0;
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

class Palette {
  const Palette(this.light);
  final bool light;
  static Palette of(BuildContext context) => Palette(Theme.of(context).brightness == Brightness.light);

  Color get background => _tone(0xFFF2F5FC, 0xFF080F20);
  Color get panel => _tone(0xFFFFFFFF, 0xFF101C33);
  Color get panelRaised => _tone(0xFFFFFFFF, 0xFF162440);
  Color get line => _tone(0xFFDDE5F3, 0xFF253759);
  Color get lineStrong => _tone(0xFF7587A3, 0xFF657CA1);
  Color get wash => _tone(0xFFECF1FA, 0xFF1A2B47);
  Color get selection => _tone(0xFFE1ECFF, 0xFF183767);
  Color get text => _tone(0xFF101F40, 0xFFECFAFF);
  Color get muted => _tone(0xFF425479, 0xFFBDCCE7);
  Color get dim => _tone(0xFF526484, 0xFFA4B7D6);
  Color get accent => _tone(0xFF124DC7, 0xFF81CDFF);
  Color get secondary => _tone(0xFF096575, 0xFF68E6DE);
  Color get green => _tone(0xFF216440, 0xFF88E4AA);
  Color get amber => _tone(0xFF8A4609, 0xFFF5BF70);
  Color get red => _tone(0xFFAC293B, 0xFFFF9BA8);

  Color _tone(int day, int night) => Color(light ? day : night);
}
