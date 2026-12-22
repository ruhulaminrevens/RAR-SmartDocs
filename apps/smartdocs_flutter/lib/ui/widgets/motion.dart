import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'common.dart';

/// Shared motion curve: fast start, long soft landing (the "premium" feel).
const Curve kGlide = Cubic(0.16, 1, 0.3, 1);

/// App-wide scrolling: elastic overscroll on every device and thin bars.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// Turns stepwise mouse-wheel jumps into one continuous glide.
///
/// Wheel notches arrive as large jumps (about 100 px). Each one moves a
/// target, and the view eases towards it, so fast wheeling stays fluid.
/// Small deltas (trackpads, already smooth) and reduced motion pass straight
/// through. Place this inside the scroll view, around its content: the
/// innermost listener claims the wheel event first, so nested scroll views
/// keep handling their own wheel.
class SmoothWheel extends StatefulWidget {
  const SmoothWheel({super.key, required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  State<SmoothWheel> createState() => _SmoothWheelState();
}

class _SmoothWheelState extends State<SmoothWheel> {
  double? _target;

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final c = widget.controller;
    if (!c.hasClients) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0 || dy.abs() < 40 || reduceMotion(context)) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final pos = c.position;
      final from = (_target != null && (_target! - pos.pixels).abs() < 2000) ? _target! : pos.pixels;
      final to = (from + (e as PointerScrollEvent).scrollDelta.dy * 1.15)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (to == pos.pixels) return;
      _target = to;
      final distance = (to - pos.pixels).abs();
      final ms = (380 + math.min(distance, 900) * 0.25).round();
      c.animateTo(to, duration: Duration(milliseconds: ms), curve: Curves.easeOutCubic)
          .whenComplete(() { if (_target == to) _target = null; });
    });
  }

  @override
  Widget build(BuildContext context) =>
      // On the web the page script already eases every wheel notch; easing it
      // here as well made long pages overshoot and spring back.
      kIsWeb ? widget.child : Listener(onPointerSignal: _onSignal, behavior: HitTestBehavior.translucent, child: widget.child);
}

/// Fades and lifts its child into place once, after [delay].
/// Used to stagger page sections like a reveal. Instant under reduced motion.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.delay = Duration.zero, this.offset = 18});

  final Widget child;
  final Duration delay;
  final double offset;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  // The delay is part of the animation (an Interval), so no timers linger.
  late final int _delayMs = widget.delay.inMilliseconds;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: 640 + _delayMs));
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(_delayMs / (640 + _delayMs), 1, curve: kGlide),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the same widget structure for the whole life of the child, so a
    // finished reveal never rebuilds the section and loses its state.
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, (1 - _t.value) * widget.offset), child: child),
      ),
    );
  }
}

/// Section change: the new screen fades in while settling from a slight
/// lift and scale. The old one fades out quickly underneath.
Widget sectionTransition(Widget child, Animation<double> animation) {
  final t = CurvedAnimation(parent: animation, curve: kGlide);
  return FadeTransition(
    opacity: t,
    child: AnimatedBuilder(
      animation: t,
      child: child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, (1 - t.value) * 14),
        child: Transform.scale(scale: 0.985 + 0.015 * t.value, child: child),
      ),
    ),
  );
}

/// Lifts a card a few pixels with a soft glow while the pointer rests on it.
/// Touch screens never hover, so phones keep the card still.
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child, this.glow, this.radius = 18});

  final Widget child;
  final Color? glow;
  final double radius;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final glow = widget.glow ?? Theme.of(context).colorScheme.primary;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _hover ? 1 : 0),
        duration: still ? Duration.zero : const Duration(milliseconds: 260),
        curve: kGlide,
        child: widget.child,
        builder: (context, v, child) => Transform.translate(
          offset: Offset(0, -3 * v),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              boxShadow: [
                BoxShadow(color: glow.withAlpha((44 * v).round()), blurRadius: 26 * v, offset: Offset(0, 10 * v)),
              ],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// [showDialog] with the app's glide: the dialog fades in, rises a little
/// and settles from 96% scale on [kGlide], and eases out faster on close.
Future<T?> showGlideDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final still = reduceMotion(context);
  final themes = InheritedTheme.capture(from: context, to: Navigator.of(context, rootNavigator: useRootNavigator).context);
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: Duration(milliseconds: still ? 1 : 360),
    pageBuilder: (ctx, _, __) => themes.wrap(SafeArea(child: Builder(builder: builder))),
    transitionBuilder: (ctx, animation, _, child) {
      if (still) return child;
      final curve = CurvedAnimation(parent: animation, curve: kGlide, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curve,
        child: AnimatedBuilder(
          animation: curve,
          builder: (_, c) => Transform.translate(
            offset: Offset(0, 14 * (1 - curve.value)),
            child: Transform.scale(scale: 0.96 + 0.04 * curve.value, child: c),
          ),
          child: child,
        ),
      );
    },
  );
}
