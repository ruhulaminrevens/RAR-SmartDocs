import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import 'motion.dart';

/// True when the user asked the OS for reduced motion.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final radius = BorderRadius.circular(AppRadii.card);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: highlight ? [palette.accent, palette.secondary.withAlpha(160), palette.accent] : palette.edge,
        ),
        boxShadow: [
          ...palette.lift,
          if (highlight) BoxShadow(color: palette.accent.withAlpha(palette.light ? 40 : 70), blurRadius: 32),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Material(
          color: palette.glass,
          borderRadius: BorderRadius.circular(AppRadii.card - 1),
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            // A faint sheen along the top edge gives the glass some depth.
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: palette.light
                    ? const [Color(0x0D6D35FF), Color(0x006D35FF)]
                    : const [Color(0x0FFFFFFF), Color(0x00FFFFFF)],
              ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

enum Tone { ok, review, error, info, accent, muted }

Color toneColor(BuildContext context, Tone tone) => switch (tone) {
      Tone.ok => Palette.of(context).green,
      Tone.review => Palette.of(context).amber,
      Tone.error => Palette.of(context).red,
      Tone.info => Palette.of(context).accent,
      Tone.accent => Palette.of(context).secondary,
      Tone.muted => Palette.of(context).muted,
    };

Tone toneForStatus(DocStatus status) => switch (status) {
      DocStatus.verified => Tone.ok,
      DocStatus.filed => Tone.accent,
      DocStatus.review => Tone.review,
      DocStatus.uploading => Tone.review,
      DocStatus.sending => Tone.info,
      DocStatus.failed => Tone.error,
    };

String labelForStatus(DocStatus status) => switch (status) {
      DocStatus.verified => 'Verified',
      DocStatus.filed => 'Filed',
      DocStatus.review => 'Review',
      DocStatus.uploading => 'Upload pending',
      DocStatus.sending => 'Uploading…',
      DocStatus.failed => 'Drive failed',
    };

Color confidenceColor(BuildContext context, int pct) {
  if (pct >= 95) return Palette.of(context).green;
  if (pct < 70) return Palette.of(context).amber;
  return Palette.of(context).accent;
}

/// Status pill: always a dot plus words, never colour alone.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.tone, required this.label, this.dense = false});

  final Tone tone;
  final String label;

  /// Slimmer side padding, so a row of chips fits a phone width.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = toneColor(context, tone);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: 3),
      decoration: BoxDecoration(
        color: c.withAlpha(24),
        borderRadius: BorderRadius.circular(AppRadii.chip),
        border: Border.all(color: c.withAlpha(64)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: c.withAlpha(150), blurRadius: 6)])),
          SizedBox(width: dense ? 5 : 6),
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
    final color = this.color ?? Palette.of(context).accent;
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
      ..color = color.withAlpha(32);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [color.withAlpha(140), color],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(arcRect);
    canvas.drawArc(arcRect, 0, math.pi * 2, false, track);
    canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2 * value.clamp(0.0, 1.0), false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.icon, this.dense = false});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Tighter side padding, for buttons that share one row.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final p = Palette.of(context);
    // Disabled: a soft tinted slab with readable text, so a waiting button is
    // still legible (the old slate fill hid its label in light mode).
    final fg = enabled ? Colors.white : p.disabledText;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.control),
        color: enabled ? null : p.disabledFill,
        gradient: enabled ? AppGradients.action : null,
        border: enabled ? null : Border.all(color: p.disabledLine),
        boxShadow: enabled
            ? [BoxShadow(color: AppColors.action.withAlpha(p.light ? 60 : 110), blurRadius: 18, offset: const Offset(0, 6))]
            : null,
      ),
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon ?? Icons.arrow_forward_rounded, size: 18, color: fg),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false),
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          disabledForegroundColor: fg,
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.control)),
          textStyle: const TextStyle(fontFamily: AppFonts.body, fontFamilyFallback: AppFonts.fallback, fontWeight: FontWeight.w600, fontSize: 14),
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
    this.dense = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;

  /// Tighter side padding, for buttons that share one row.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = this.color ?? p.text;
    final style = OutlinedButton.styleFrom(
      foregroundColor: color,
      backgroundColor: p.glass,
      disabledForegroundColor: p.disabledText,
      disabledBackgroundColor: p.disabledFill,
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.control)),
      textStyle: const TextStyle(fontFamily: AppFonts.body, fontFamilyFallback: AppFonts.fallback, fontWeight: FontWeight.w600, fontSize: 14),
    ).copyWith(
      side: WidgetStateProperty.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? p.disabledLine
                : color == p.text
                    ? p.lineStrong
                    : color.withAlpha(p.light ? 150 : 120),
          )),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false);
    if (icon == null) {
      return OutlinedButton(onPressed: onPressed, style: style, child: text);
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: style,
      icon: Icon(icon, size: 18),
      label: text,
    );
  }
}

/// Square outlined icon button with a tooltip, matching [SecondaryButton].
class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed, this.color});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      button: true,
      label: tooltip,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          foregroundColor: color ?? p.text,
          backgroundColor: p.glass,
          disabledForegroundColor: p.disabledText,
          disabledBackgroundColor: p.disabledFill,
          fixedSize: const Size(44, 44),
          minimumSize: const Size(44, 44),
          side: BorderSide(color: onPressed == null ? p.disabledLine : p.lineStrong),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.control)),
        ),
      ),
    );
  }
}

/// One tidy row of buttons. On a narrow width the buttons share the row by
/// [flex] (labels shorten with an ellipsis rather than wrap onto new lines);
/// on a wide one they keep their natural size, left aligned.
class ButtonRow extends StatelessWidget {
  const ButtonRow({super.key, required this.children, this.flex, this.spacing = 8, this.stretchBelow = 560});

  final List<Widget> children;

  /// Share of the row for each child when stretched; 0 keeps natural width
  /// (for square icon buttons). Defaults to 1 for every child.
  final List<int>? flex;
  final double spacing;
  final double stretchBelow;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final stretch = c.maxWidth < stretchBelow;
      final items = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        if (i > 0) items.add(SizedBox(width: spacing));
        final f = flex == null ? 1 : flex![i];
        items.add(stretch && f > 0 ? Expanded(flex: f, child: children[i]) : children[i]);
      }
      return Row(mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min, children: items);
    });
  }
}

/// Equal-width selectable tiles in a compact grid, for a short list of
/// mutually exclusive options. Replaces long, ragged rows of chips.
class ChoiceGrid<T> extends StatelessWidget {
  const ChoiceGrid({
    super.key,
    required this.options,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.minTileWidth = 150,
  });

  final List<T> options;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T>? onSelected;
  final double minTileWidth;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return LayoutBuilder(builder: (context, c) {
      const gap = 8.0;
      final cols = math.max(2, ((c.maxWidth + gap) / (minTileWidth + gap)).floor()).clamp(2, options.length).toInt();
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final o in options)
            SizedBox(
              width: w,
              child: _ChoiceTile(
                label: label(o),
                selected: o == selected,
                onTap: onSelected == null ? null : () => onSelected!(o),
                palette: p,
              ),
            ),
        ],
      );
    });
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.label, required this.selected, required this.onTap, required this.palette});

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Palette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final enabled = onTap != null;
    final fg = !enabled ? p.disabledText : selected ? p.accent : p.text;
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? p.selection : p.glass,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: selected ? p.accent : p.lineStrong.withAlpha(p.light ? 120 : 160), width: selected ? 1.4 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              child: Row(children: [
                Icon(selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 18,
                    color: selected ? p.accent : p.dim),
                const SizedBox(width: 7),
                Expanded(
                  // Long names (WebDAV / Nextcloud) shrink a little rather
                  // than lose their ending.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(label, maxLines: 1, softWrap: false,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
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
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [color.withAlpha(50), color.withAlpha((120 + 135 * v / 100).round())],
                      ),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withAlpha(46), color.withAlpha(14)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(56)),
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
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 18, height: 3, decoration: BoxDecoration(
                gradient: AppGradients.brandSoft, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 8),
              Flexible(child: Text(kicker, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: t.labelSmall?.copyWith(color: Palette.of(context).secondary, letterSpacing: 1.2))),
            ]),
            const SizedBox(height: 6),
            Semantics(header: true, child: Text(title, style: MediaQuery.sizeOf(context).width < 600 ? t.headlineSmall : t.displaySmall)),
          ],
        ),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
      ],
    );
  }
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
/// Sections glide in one after another, and mouse wheeling is smoothed.
class PageFrame extends StatefulWidget {
  const PageFrame({super.key, required this.children});

  final List<Widget> children;

  @override
  State<PageFrame> createState() => _PageFrameState();
}

class _PageFrameState extends State<PageFrame> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final children = widget.children;
    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 32, narrow ? 16 : 28, narrow ? 16 : 32, 48),
      child: SmoothWheel(
        controller: _scroll,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) SizedBox(height: narrow ? Space.lg : Space.xl),
                  Reveal(delay: Duration(milliseconds: math.min(i, 6) * 55), child: children[i]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef NotReady = void Function(String what);

/// Runs a repository action and shows its message, if any.
typedef RunAction = void Function(Future<String?> Function() action);

/// Thin progress bar filled with the brand gradient.
class GradientBar extends StatelessWidget {
  const GradientBar({super.key, required this.value, this.height = 6});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      value: '${(value * 100).round()} percent',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: p.line),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0.0, 1.0),
              child: const DecoratedBox(decoration: BoxDecoration(gradient: AppGradients.brandSoft)),
            ),
          ]),
        ),
      ),
    );
  }
}
