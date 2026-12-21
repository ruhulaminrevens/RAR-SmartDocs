import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';

/// True when the user asked the OS for reduced motion.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.xl - 2),
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Palette.of(context).panelRaised, Palette.of(context).panel],
        ),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: highlight ? const Color(0x8C5DD8FF) : Palette.of(context).line,
        ),
        boxShadow: const [
          BoxShadow(color: Color(0x19000000), blurRadius: 14, offset: Offset(0, 5)),
        ],
      ),
      child: child,
    );
  }
}

enum Tone { ok, review, error, info, accent, muted }

Color toneColor(BuildContext context, Tone tone) => switch (tone) {
      Tone.ok => Palette.of(context).green,
      Tone.review => Palette.of(context).amber,
      Tone.error => Palette.of(context).red,
      Tone.info => Palette.of(context).cyan,
      Tone.accent => Palette.of(context).violetText,
      Tone.muted => Palette.of(context).muted,
    };

Tone toneForStatus(DocStatus status) => switch (status) {
      DocStatus.verified => Tone.ok,
      DocStatus.filed => Tone.accent,
      DocStatus.review => Tone.review,
      DocStatus.uploading => Tone.info,
      DocStatus.failed => Tone.error,
    };

String labelForStatus(DocStatus status) => switch (status) {
      DocStatus.verified => 'Verified',
      DocStatus.filed => 'Filed',
      DocStatus.review => 'Review',
      DocStatus.uploading => 'Waiting for Drive',
      DocStatus.failed => 'Drive failed',
    };

Color confidenceColor(BuildContext context, int pct) {
  if (pct >= 95) return Palette.of(context).green;
  if (pct < 70) return Palette.of(context).amber;
  return Palette.of(context).cyan;
}

/// Status pill: always a dot plus words, never colour alone.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.tone, required this.label});

  final Tone tone;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = toneColor(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: c.withAlpha(31),
        borderRadius: BorderRadius.circular(AppRadii.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class ConfidenceRing extends StatelessWidget {
  const ConfidenceRing({
    super.key,
    required this.percent,
    this.size = 64,
    this.color,
    this.label = 'Confidence',
  });

  final int percent;
  final double size;
  final Color? color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Palette.of(context).cyan;
    return Semantics(
      label: '$label $percent percent',
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(percent / 100, color),
            child: Center(
              child: Text(
                '$percent%',
                style: monoStyle(context).copyWith(
                  color: Palette.of(context).text,
                  fontSize: math.max(12.0, size / 4.4),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color);

  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = const Color(0x1F94A3FF);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, track);
    canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2 * value.clamp(0.0, 1.0), false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.control),
        gradient: const LinearGradient(colors: [AppColors.violetDeep, AppColors.blue]),
        boxShadow: const [BoxShadow(color: Color(0x306D35FF), blurRadius: 12, offset: Offset(0, 8))],
      ),
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon ?? Icons.arrow_forward_rounded, size: 18, color: Colors.white),
        label: Text(label),
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.control)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Palette.of(context).text;
    final style = OutlinedButton.styleFrom(
      foregroundColor: color,
      backgroundColor: Palette.of(context).wash,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      side: BorderSide(color: color == Palette.of(context).text ? Palette.of(context).lineStrong : color.withAlpha(102)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.control)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );
    if (icon == null) {
      return OutlinedButton(onPressed: onPressed, style: style, child: Text(label));
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: style,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

/// Small upward lift on hover (RAR MOTION-11). Off when reduced motion is on.
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child});

  final Widget child;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedSlide(
        offset: (_hover && !still) ? const Offset(0, -0.012) : Offset.zero,
        duration: still ? Duration.zero : const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Pulsing "live" dot. Static when reduced motion is on.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, this.color = const Color(0xFF19AD79)});

  final Color color;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: widget.color.withAlpha(((1 - t) * 140).round()),
                spreadRadius: t * 6,
              ),
            ],
          ),
        );
      },
    );
  }
}

class TrendBars extends StatelessWidget {
  const TrendBars({super.key, required this.values, required this.color});

  final List<int> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 84,
        height: 36,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final v in values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Container(
                    height: 36 * v.clamp(4, 100) / 100,
                    decoration: BoxDecoration(
                      color: color.withAlpha((90 + 165 * v / 100).round()),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.color, this.size = 34});

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Palette.of(context).muted;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0x1494A3FF),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: size * 0.52, color: color),
    );
  }
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.kicker, required this.title, this.actions = const []});

  final String kicker;
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Wrap(
      spacing: Space.lg,
      runSpacing: Space.md,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(kicker, style: t.labelSmall?.copyWith(color: Palette.of(context).cyan)),
            const SizedBox(height: 6),
            Text(title, style: t.displaySmall),
          ],
        ),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
      ],
    );
  }
}

/// Deep navy canvas with two soft glows and a faint 48 px grid.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BackgroundPainter(Palette.of(context).background),
      child: child,
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  _BackgroundPainter(this.background);
  final Color background;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = background);
    final glowA = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x386D35FF), Color(0x006D35FF)],
      ).createShader(Rect.fromCircle(center: Offset(size.width * 0.85, -40), radius: 620));
    canvas.drawRect(rect, glowA);
    final glowB = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x1A5DD8FF), Color(0x005DD8FF)],
      ).createShader(Rect.fromCircle(center: Offset(size.width * 0.08, size.height + 60), radius: 520));
    canvas.drawRect(rect, glowB);
    final grid = Paint()
      ..color = const Color(0x0994A3FF)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 48) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(_BackgroundPainter oldDelegate) => background != oldDelegate.background;
}

/// A sample-data notice, so preview numbers are never mistaken for real ones.
class SampleBanner extends StatelessWidget {
  const SampleBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x1AF5B849),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0x59F5B849)),
      ),
      child: Text(
        'Preview · sample data',
        style: TextStyle(color: Palette.of(context).amber, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Shared page frame: scrollable, padded, centred up to a comfortable width.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 32, 28, narrow ? 16 : 32, 48),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(height: 22),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

typedef NotReady = void Function(String what);

/// Runs a repository action and shows its message, if any.
typedef RunAction = void Function(Future<String?> Function() action);
