import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'common.dart';

enum ArchiveScene { intake, filed, reviewed }

/// A paper index drawer. Only the loose sheet moves, once per hover.
class ArchiveArt extends StatefulWidget {
  const ArchiveArt(this.scene, {super.key, required this.width});
  final ArchiveScene scene;
  final double width;

  @override
  State<ArchiveArt> createState() => _ArchiveArtState();
}

class _ArchiveArtState extends State<ArchiveArt> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final still = reduceMotion(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: MouseRegion(
          onEnter: still ? null : (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: _hover && !still ? 1.0 : 0.0),
            curve: Curves.easeOutCubic,
            duration: still ? Duration.zero : const Duration(milliseconds: 220),
            builder: (_, lift, child) => CustomPaint(
              size: Size(widget.width, widget.width * .7),
              painter: _DrawerDrawing(widget.scene, lift, p),
            ),
          ),
        ),
      ),
    );
  }
}

class _DrawerDrawing extends CustomPainter {
  const _DrawerDrawing(this.scene, this.lift, this.p);
  final ArchiveScene scene;
  final double lift;
  final Palette p;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 300);
    final pen = Paint()
      ..color = p.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width < 150 ? 3.4 : 1.9
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    void line(double x, double y, double x2, double y2) =>
        canvas.drawLine(Offset(x, y), Offset(x2, y2), pen);
    void block(Path path, Color fill) {
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(path, pen);
    }
    void rect(double x, double y, double w, double h, Color fill) =>
        block(Path()..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(x,y,w,h), const Radius.circular(5))), fill);

    canvas.drawOval(const Rect.fromLTWH(31,171,245,25),
        Paint()..color = p.accent.withAlpha(24));
    block(Path()..moveTo(42,102)..lineTo(97,62)..lineTo(262,62)
      ..lineTo(207,102)..close(), p.selection);
    block(Path()..moveTo(207,102)..lineTo(262,62)..lineTo(262,143)
      ..lineTo(207,183)..close(), p.accent.withAlpha(42));
    for (var i = 0; i < 6; i++) {
      line(241 + 3.0*i, 147 - 2.2*i, 241 + 3.0*i, 138 - 2.2*i);
    }
    for (var i = 0; i < 3; i++) {
      final x = 91.0 - i * 14;
      final y = 50.0 + i * 13;
      block(Path()..moveTo(x,y+65)..lineTo(x,y)..lineTo(x+80,y)
        ..lineTo(x+88,y-9)..lineTo(x+134,y-9)..lineTo(x+142,y)
        ..lineTo(x+158,y)..lineTo(x+158,y+65)..close(),
        i == 1 ? p.wash : p.selection);
    }
    canvas.save();
    canvas.translate(107, (scene == ArchiveScene.filed ? 49 : 23) - 14*lift);
    canvas.rotate(-.08);
    rect(0,0,95,112,p.panel);
    rect(12,12,18,18,p.selection);
    line(41,16,77,16);
    line(41,25,64,25);
    for (final y in [44.0,54.0,64.0]) {
      line(12,y,y == 64 ? 56 : 82,y);
    }
    canvas.restore();
    rect(42,102,165,81,p.panel);
    rect(90,120,70,22,p.selection);
    line(106,131,144,131);
    line(111,162,139,162);
    if (scene != ArchiveScene.filed) {
      canvas.drawCircle(const Offset(208,148), 27, Paint()..color = p.accent);
      pen..color = p.panel..strokeWidth = 4;
      if (scene == ArchiveScene.reviewed) {
        line(196,149,204,157);
        line(204,157,221,139);
      } else {
        line(208,137,208,160);
        line(197,148,208,137);
        line(208,137,219,148);
      }
    }
  }

  @override
  bool shouldRepaint(_DrawerDrawing old) =>
      scene != old.scene || lift != old.lift || p.light != old.p.light;
}

class ArchiveEmpty extends StatelessWidget {
  const ArchiveEmpty(this.scene, this.title, this.detail, {super.key, this.action});
  final ArchiveScene scene;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Panel(child: Column(children: [
      ArchiveArt(scene, width: 116),
      const SizedBox(height: Space.md),
      Text(title, textAlign: TextAlign.center, style: t.titleLarge),
      const SizedBox(height: Space.sm),
      Text(detail, textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(
          color: Palette.of(context).muted)),
      if (action != null) ...[const SizedBox(height: Space.md), action!],
    ]));
  }
}
