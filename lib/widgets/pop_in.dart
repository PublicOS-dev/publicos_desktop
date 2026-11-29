import 'package:flutter/material.dart';

/// Shows [child] with a size bounce when it first appears: from nothing to
/// 1.4 times its size, then settling with an elastic curve (the profile
/// star's bounce, and the long-press bar's).
///
/// The bounce plays once, when this widget is first put on screen, and only
/// if [play] is true at that moment. Give it a stable [key] so a rebuild of
/// the parent does not play it again.
///
/// A transform, never layout: the child keeps its box and paints bigger
/// around its own centre.
class PopIn extends StatefulWidget {
  final bool play;
  final Duration duration;
  final Widget child;

  const PopIn({
    super.key,
    required this.child,
    this.play = true,
    this.duration = const Duration(milliseconds: 520),
  });

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> with SingleTickerProviderStateMixin {
  /// Only made when there is a bounce to play.
  AnimationController? _c;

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

  @override
  void initState() {
    super.initState();
    if (widget.play) {
      _c = AnimationController(vsync: this, duration: widget.duration)
        ..forward();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return widget.child;
    return ScaleTransition(scale: _bounce.animate(c), child: widget.child);
  }
}
