import 'package:flutter/material.dart';

/// Archive surfaces, ink and functional colours. Pair status with text.
abstract final class AppColors {
  static const action = Color(0xFF09675C);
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
  static const card = 12.0;
  static const control = 8.0;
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

  Color get background => _tone(0xFFF5F6F3, 0xFF101617);
  Color get panel => _tone(0xFFFFFFFF, 0xFF192123);
  Color get panelRaised => _tone(0xFFFFFFFF, 0xFF212D30);
  Color get line => _tone(0xFFDCE2DD, 0xFF314244);
  Color get lineStrong => _tone(0xFF87958F, 0xFF687F82);
  Color get wash => _tone(0xFFEEF2EF, 0xFF253133);
  Color get selection => _tone(0xFFDCEFE9, 0xFF173F39);
  Color get text => _tone(0xFF162925, 0xFFEDF5F2);
  Color get muted => _tone(0xFF465B55, 0xFFB6C9C6);
  Color get dim => _tone(0xFF53665F, 0xFFA0B5B3);
  Color get accent => _tone(0xFF075E53, 0xFF80DDC6);
  Color get secondary => _tone(0xFF335D81, 0xFFA0CBF3);
  Color get green => _tone(0xFF216440, 0xFF88E4AA);
  Color get amber => _tone(0xFF8A4609, 0xFFF5BF70);
  Color get red => _tone(0xFFAC293B, 0xFFFF9BA8);

  Color _tone(int day, int night) => Color(light ? day : night);
}
