import 'package:flutter/material.dart';

/// Workspace surfaces, ink and functional colours. Pair status with text.
abstract final class AppColors {
  /// Electric violet (RAR palette P02). Primary action and brand.
  static const action = Color(0xFF6D35FF);
  /// Signal cyan (RAR palette P02). Second brand colour, never body text.
  static const signal = Color(0xFF5DD8FF);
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

/// Brand gradients. Decorative only: every state still carries words.
abstract final class AppGradients {
  static const brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6D35FF), Color(0xFF3D6BFF), Color(0xFF2FC4F0)],
  );
  /// Button fill: keeps white label text above 4.5:1 across its width.
  static const action = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF7036FF), Color(0xFF4B40F2), Color(0xFF2C5FEA)],
  );
  static const brandSoft = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF8E7BFF), Color(0xFF5DD8FF)],
  );

  /// Readable gradient for headline figures on the current surface.
  static LinearGradient ink(bool light) => light
      ? const LinearGradient(colors: [Color(0xFF5B2EE6), Color(0xFF1D4FD8)])
      : const LinearGradient(colors: [Color(0xFFC6BBFF), Color(0xFF7FE3FF)]);
}

abstract final class AppRadii {
  static const card = 20.0;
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

  Color get background => _tone(0xFFF4F5FD, 0xFF05070F);
  Color get panel => _tone(0xFFFFFFFF, 0xFF0C1124);
  Color get panelRaised => _tone(0xFFFFFFFF, 0xFF141B36);
  Color get line => _tone(0xFFE1E4F5, 0xFF1D2547);
  Color get lineStrong => _tone(0xFF7B83A8, 0xFF4A5688);
  Color get wash => _tone(0xFFEEF0FC, 0xFF10162F);
  Color get selection => _tone(0xFFEAE5FF, 0xFF221C55);
  Color get text => _tone(0xFF12142E, 0xFFF2F4FF);
  Color get muted => _tone(0xFF474C70, 0xFFB1B9DB);
  Color get dim => _tone(0xFF585E83, 0xFF8C95BC);
  Color get accent => _tone(0xFF5B2EE6, 0xFFA594FF);
  Color get secondary => _tone(0xFF0A6683, 0xFF5DD8FF);
  Color get green => _tone(0xFF13704A, 0xFF57E3A9);
  Color get amber => _tone(0xFF8C4800, 0xFFFFC46B);
  Color get red => _tone(0xFFB1213D, 0xFFFF8299);

  /// Disabled controls: clearly "not now", yet the label stays readable
  /// (about 5:1 on its fill in both themes).
  Color get disabledFill => _tone(0xFFE9EBF7, 0xFF161C35);
  Color get disabledLine => _tone(0xFFC9CDE3, 0xFF2C3560);
  Color get disabledText => _tone(0xFF5F6587, 0xFF8F98BF);

  /// Backdrop behind a document preview: a soft light pool under the page.
  Gradient get stage => RadialGradient(
        center: const Alignment(0, 0.2),
        radius: 1.1,
        colors: light
            ? const [Color(0xFFEDE8FF), Color(0xFFF4F5FD)]
            : const [Color(0xFF1C1650), Color(0xFF080B1A)],
      );

  /// Translucent panel over the aurora backdrop.
  Color get glass => light ? const Color(0xF2FFFFFF) : const Color(0xD90C1124);
  /// Hairline gradient for glass edges.
  List<Color> get edge => light
      ? const [Color(0xFFE8EAF8), Color(0xFFE1E4F5), Color(0xFFD4CCFB)]
      : const [Color(0x3DFFFFFF), Color(0x12FFFFFF), Color(0x4D8E7BFF)];
  List<BoxShadow> get lift => light
      ? const [BoxShadow(color: Color(0x101F1A6B), blurRadius: 22, offset: Offset(0, 6))]
      : const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 14))];

  Color _tone(int day, int night) => Color(light ? day : night);
}
