import 'package:flutter/material.dart';

/// Builds the bar for one frame of its entrance.
///
/// [widthFactor] is how much of the emoji area is uncovered (0..1).
/// [scaleOf] gives the scale of the emoji in [slot] (0 = not there yet,
/// above 1 = mid-bounce, 1 = settled).
typedef ReactionBarRevealBuilder = Widget Function(
  BuildContext context,
  double widthFactor,
  double Function(int slot) scaleOf,
);

/// The entrance of the chat long-press bar: the bar opens sideways from the
/// message's edge and each emoji pops in as the bar reaches it, big first,
/// then settling (the profile star's bounce: 0 -> 1.4 -> 1 with an elastic
/// settle). One controller drives everything, so the emojis and the bar's
/// width can never drift apart.
///
/// Plays once, when the bar is shown.
class ReactionBarReveal extends StatefulWidget {
  /// How many slots pop in, in order.
  final int slots;

  /// True: the bar is anchored on its right, so the LAST slot pops first and
  /// the bar opens to the left. False: the first slot pops first.
  final bool fromEnd;

  /// The time between one emoji and the next.
  final Duration step;

  /// How long one emoji's bounce lasts.
  final Duration pop;

  final ReactionBarRevealBuilder builder;

  const ReactionBarReveal({
    super.key,
    required this.slots,
    required this.fromEnd,
    required this.builder,
    this.step = const Duration(milliseconds: 35),
    this.pop = const Duration(milliseconds: 520),
  });

  @override
  State<ReactionBarReveal> createState() => _ReactionBarRevealState();
}

class _ReactionBarRevealState extends State<ReactionBarReveal>
    with SingleTickerProviderStateMixin {
  late final int _stepMs = widget.step.inMilliseconds;
  late final int _popMs = widget.pop.inMilliseconds;
  late final int _totalMs = _stepMs * widget.slots + _popMs;

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _totalMs),
  )..forward();

  /// 0 -> 1.4 -> 1, with the settle doing the bounce (as `StarButton`).
  static final Animatable<double> _bounce = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 0.0, end: 1.4)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.4, end: 1.0)
          .chain(CurveTween(curve: Curves.elasticOut)),
      weight: 70,
    ),
  ]);

  double _scaleOf(int slot) {
    if (slot < 0 || slot >= widget.slots) return 1.0;
    final order = widget.fromEnd ? widget.slots - 1 - slot : slot;
    final elapsed = _c.value * _totalMs;
    final local = (elapsed - order * _stepMs) / _popMs;
    if (local <= 0) return 0.0;
    if (local >= 1) return 1.0;
    return _bounce.transform(local);
  }

  /// The bar runs one step ahead of the emojis, so a slot is fully uncovered
  /// by the time its emoji starts to pop.
  double get _widthFactor {
    if (widget.slots == 0) return 1.0;
    final elapsed = _c.value * _totalMs;
    return ((elapsed + _stepMs) / (_stepMs * widget.slots)).clamp(0.0, 1.0);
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
      builder: (context, _) => widget.builder(context, _widthFactor, _scaleOf),
    );
  }
}
