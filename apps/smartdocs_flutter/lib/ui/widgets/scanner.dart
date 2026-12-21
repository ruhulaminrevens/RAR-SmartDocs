import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'common.dart';

/// The sweep follows pointer entry. It never implies that an idle vault is scanning.
class ScanSurface extends StatefulWidget {
  const ScanSurface({super.key, required this.title, required this.description,
    required this.actions, this.compact = false});
  final String title;
  final String description;
  final List<Widget> actions;
  final bool compact;

  @override
  State<ScanSurface> createState() => _ScanSurfaceState();
}

class _ScanSurfaceState extends State<ScanSurface> {
  bool _inside = false;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(builder: (context, c) {
      final tight = c.maxWidth < 660;
      final inset = tight ? 20.0 : 32.0;
      final art = tight ? math.min(175.0, c.maxWidth * .48)
          : math.min(widget.compact ? 270.0 : 405.0, c.maxWidth * .41);
      final heading = Text(widget.title, style: t.headlineSmall?.copyWith(
        color: Colors.white, height: 1.35, fontWeight: FontWeight.w700,
        fontSize: tight ? 23 : widget.compact ? 29 : 34));
      return MouseRegion(
        onEnter: still ? null : (_) => setState(() => _inside = true),
        onExit: (_) => setState(() => _inside = false),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomLeft, end: Alignment.topRight,
                colors: [Color(0xFF091632), Color(0xFF102555), Color(0xFF134994)],
              ),
            ),
            child: Stack(alignment: Alignment.centerRight, children: [
              const Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _Field()))),
              Positioned(
                right: tight ? -10 : c.maxWidth * .035, top: tight ? 0 : null,
                child: RepaintBoundary(child: ExcludeSemantics(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: _inside && !still ? 1.0 : .38),
                    duration: still ? Duration.zero : const Duration(milliseconds: 520),
                    curve: Curves.easeOutCubic,
                    builder: (context, phase, child) => CustomPaint(
                      size: Size(art, art * .72), painter: _Optics(phase),
                    ),
                  ),
                )),
              ),
              Container(
                alignment: Alignment.centerLeft,
                constraints: BoxConstraints(minHeight: tight ? 0 : art * .72),
                padding: EdgeInsets.symmetric(horizontal: inset, vertical: widget.compact ? 18 : 26),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    constraints: BoxConstraints(minHeight: tight ? art * .72 - 34 : 0),
                    alignment: Alignment.centerLeft,
                    padding: EdgeInsets.only(right: tight ? art - 18 : art),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!widget.compact) ...[
                        const Row(children: [
                          Icon(Icons.document_scanner_outlined, size: 17, color: Color(0xFF7BE5FF)),
                          SizedBox(width: 8),
                          Flexible(child: Text('SMART IMPORT', style: TextStyle(fontFamily: AppFonts.mono,
                            color: Color(0xFF9AF0FF), fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w600))),
                        ]),
                        const SizedBox(height: 14),
                      ],
                      heading,
                    ]),
                  ),
                  SizedBox(height: tight ? 18 : 8),
                  Padding(
                    padding: EdgeInsets.only(right: tight ? 0 : art),
                    child: Text(widget.description, style: t.bodyMedium?.copyWith(
                      color: const Color(0xFFD2E4FF), height: 1.6)),
                  ),
                  const SizedBox(height: 20),
                  Wrap(spacing: 10, runSpacing: 8, children: widget.actions),
                ]),
              ),
            ]),
          ),
        ),
      );
    });
  }
}

class _Field extends CustomPainter {
  const _Field();

  @override
  void paint(Canvas canvas, Size s) {
    final glow = Rect.fromCenter(center: Offset(s.width * .78, s.height * .52),
      width: s.width * .72, height: s.height * 1.8);
    canvas.drawRect(Offset.zero & s, Paint()..shader = const RadialGradient(
      colors: [Color(0x80427DFF), Color(0x003578FF)]).createShader(glow));
    final pen = Paint()..style = PaintingStyle.stroke..strokeWidth = .8;
    final x = s.width;
    final y = s.height;
    for (var i = 0; i < 17; i++) {
      final v = i / 16;
      pen.color = Color.lerp(const Color(0x0A63CFFF), const Color(0x4063CFFF), v)!;
      canvas.drawPath(Path()..moveTo(x * .18, y + 4)
        ..cubicTo(x * .57, y * (1.2 - v * .4), x * .77, y * (.04 + v * 1.1),
          x + 4, y * (.12 + v * .67)), pen);
    }
    for (var a = 10.0; a < x * .49; a += 19) {
      for (var b = 12.0; b < y; b += 19) {
        canvas.drawCircle(Offset(x-a,b), .85, Paint()..color = const Color(0x305ACFFF));
      }
    }
  }

  @override
  bool shouldRepaint(_Field old) => false;
}

class ScannerPreview extends StatelessWidget {
  const ScannerPreview({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: CustomPaint(size: Size(156, 112), painter: _Optics(.48)),
  );
}

/// A document, optical plane and light wells projected in the same coordinate space.
class _Optics extends CustomPainter {
  const _Optics(this.phase);
  final double phase;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / 400);
    final pen = Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    void plate(double y, int left, int right, int edge) {
      final path = Path()..moveTo(55, y)..lineTo(188, y-50)
        ..quadraticBezierTo(200,y-54,212,y-50)..lineTo(345,y)
        ..quadraticBezierTo(357,y+5,345,y+10)..lineTo(212,y+61)
        ..quadraticBezierTo(200,y+65,188,y+61)..lineTo(55,y+10)
        ..quadraticBezierTo(43,y+5,55,y)..close();
      canvas.drawPath(path, Paint()..shader = LinearGradient(
        colors: [Color(left), Color(right)]).createShader(path.getBounds()));
      canvas.drawPath(path, pen..strokeWidth=1.6..color=Color(edge));
    }
    plate(211,0xAA091C4C,0xAA266DF5,0x807CBAFF);
    plate(200,0xFF142F77,0xFF258DFF,0xFF78D6FF);
    plate(193,0xFF3063EE,0xFF123478,0xFF8CE9FF);
    plate(174,0x444094FF,0x9953E4FF,0x8877EAFF);
    final shaft = Path()..moveTo(81,190)..lineTo(81,52)..lineTo(318,52)
      ..lineTo(318,190)..lineTo(200,236)..close();
    canvas.drawPath(shaft,Paint()..shader=const LinearGradient(
      begin: Alignment.topCenter,end: Alignment.bottomCenter,
      colors:[Color(0x003EE5FF),Color(0x553EE5FF)]).createShader(shaft.getBounds()));
    canvas.save();
    canvas.translate(200, 117 - phase*8);
    canvas.rotate(-.12);
    for (var i = 2; i >= 0; i--) {
      final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(-69 + i*16.0,-87 + i*7.0,138,174), const Radius.circular(16));
      canvas.drawRRect(rect, Paint()..shader=LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: i == 0 ? const [Color(0xFFFFFFFF),Color(0xFFA4D2FF)]
          : const [Color(0xB276EFFF),Color(0x951955FE)]).createShader(rect.outerRect));
      canvas.drawRRect(rect, pen..color=const Color(0xC3CEFCFF)..strokeWidth=1.5);
    }
    void bar(double x, double y, double width, double height, int color) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,y,width,height),
        const Radius.circular(4)),Paint()..color=Color(color));
    }
    bar(-49,-64,32,32,0xFF2464DE);
    bar(-43,-55,19,3,0xFFFFFFFF);
    bar(-43,-48,12,3,0xFFFFFFFF);
    bar(-7,-60,52,6,0xFF3465A5);
    bar(-7,-48,36,5,0xFF81ADE0);
    for (var i=0;i<5;i++) {
      bar(-49,-12+i*14.0,i == 4 ? 56 : 98,5,0xA67097C7);
    }
    canvas.restore();
    final scan = 58 + phase * 121;
    final plane = Rect.fromLTWH(61, scan-28, 278, 56);
    canvas.drawRect(plane,Paint()..shader=const LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors:[Color(0x0004DDFF),Color(0xD700ECFF),Color(0x0004DDFF)]).createShader(plane));
    canvas.drawLine(Offset(61,scan),Offset(339,scan),pen..color=const Color(0xFFE5FFFF)..strokeWidth=2);
    for (final x in [80.0,320.0]) {
      for (final y in [43.0,209.0]) {
        canvas.drawPath(Path()..moveTo(x+(x<200?18:-18),y)..lineTo(x,y)
          ..lineTo(x,y+(y<100?18:-18)),pen..color=const Color(0xFF88F7FF)..strokeWidth=3);
      }
    }
  }

  @override
  bool shouldRepaint(_Optics old) => old.phase != phase;
}
