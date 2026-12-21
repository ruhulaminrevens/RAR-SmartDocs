import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// App-wide backdrop: two soft light fields (violet and cyan) and a faint
/// measurement grid that fades out from the top. Static, so it costs one
/// paint and never moves for people who prefer reduced motion.
class AuroraBackdrop extends StatelessWidget {
  const AuroraBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: p.background),
        RepaintBoundary(
          child: IgnorePointer(
            child: CustomPaint(painter: _AuroraPainter(light: p.light)),
          ),
        ),
        child,
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({required this.light});

  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    void glow(Offset c, double r, Color color) {
      final rect = Rect.fromCircle(center: c, radius: r);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withAlpha(0)])
              .createShader(rect),
      );
    }

    final w = size.width;
    final h = size.height;
    glow(Offset(w * 0.18, -h * 0.05), w * 0.55,
        light ? const Color(0x2E7A5CFF) : const Color(0x426D35FF));
    glow(Offset(w * 0.92, h * 0.08), w * 0.42,
        light ? const Color(0x2445C8F0) : const Color(0x2E2FC4F0));
    glow(Offset(w * 0.6, h * 1.05), w * 0.5,
        light ? const Color(0x143D6BFF) : const Color(0x223D6BFF));

    // Grid, strongest near the top edge and gone by 60 % of the height.
    const step = 36.0;
    final fade = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: light
            ? const [Color(0x0F6D35FF), Color(0x006D35FF)]
            : const [Color(0x10FFFFFF), Color(0x00FFFFFF)],
        stops: const [0, 0.6],
      ).createShader(Offset.zero & size)
      ..strokeWidth = 1;
    for (var x = 0.0; x < w; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h * 0.6), fade);
    }
    for (var y = 0.0; y < h * 0.6; y += step) {
      canvas.drawLine(Offset(0, y), Offset(w, y), fade);
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => old.light != light;
}

/// Text painted with the brand gradient. Use for short headline figures only.
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, required this.style, this.gradient, this.maxLines});

  final String text;
  final TextStyle? style;
  final Gradient? gradient;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final g = gradient ?? AppGradients.ink(Palette.of(context).light);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => g.createShader(Offset.zero & bounds.size),
      child: Text(text, style: style, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis),
    );
  }
}
