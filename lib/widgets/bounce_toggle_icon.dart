import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// An icon that celebrates being turned ON: the profile star's animation
/// ([StarButton]: a bounce to 1.4 that settles, and three dots that leave
/// upward and fade), for any two-state glyph. Turning it off just swaps the
/// glyph. Used by the post card's bookmark.
///
/// It draws only; the host keeps its own tap target and ripple. The dots take
/// the icon's colour, and are drawn outside the icon's box.
class BounceToggleIcon extends StatefulWidget {
  final bool on;
  final IconData onIcon;
  final IconData offIcon;
  final double size;
  final Color color;

  /// For an icon that is only there while it is on: it celebrates as it
  /// appears, once whatever turned it on has closed.
  final bool playAtStart;

  const BounceToggleIcon({
    super.key,
    required this.on,
    required this.onIcon,
    required this.offIcon,
    required this.size,
    required this.color,
    this.playAtStart = false,
  });

  @override
  State<BounceToggleIcon> createState() => _BounceToggleIconState();
}

class _BounceToggleIconState extends State<BounceToggleIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  /// 1 -> 1.4 -> 1, with the settle doing the bounce (the star's numbers).
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 1.4)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.4, end: 1.0)
          .chain(CurveTween(curve: Curves.elasticOut)),
      weight: 70,
    ),
  ]).animate(_c);

  Timer? _start;

  @override
  void initState() {
    super.initState();
    if (widget.on && widget.playAtStart) {
      _start = Timer(const Duration(milliseconds: 140), () => _c.forward(from: 0));
    }
  }

  @override
  void didUpdateWidget(covariant BounceToggleIcon old) {
    super.didUpdateWidget(old);
    // Only a turn ON celebrates.
    if (!old.on && widget.on) {
      _c.forward(from: 0);
    } else if (old.on && !widget.on) {
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _start?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => CustomPaint(
        foregroundPainter: _DotsPainter(
          _c.isAnimating ? _c.value : -1,
          widget.color,
        ),
        child: Transform.scale(
          scale: _c.isAnimating ? _scale.value : 1.0,
          child: Icon(
            widget.on ? widget.onIcon : widget.offIcon,
            size: widget.size,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

/// Three dots that leave the icon, upward and to the sides, and fade.
class _DotsPainter extends CustomPainter {
  /// 0..1 while playing; negative = nothing to draw.
  final double t;
  final Color color;
  const _DotsPainter(this.t, this.color);

  static const _angles = [-150.0, -90.0, -30.0]; // degrees, up and outward

  @override
  void paint(Canvas canvas, Size size) {
    if (t < 0 || t >= 1) return;
    final center = size.center(Offset.zero);
    final travel = Curves.easeOutCubic.transform(t);
    final fade = (1 - Curves.easeIn.transform(t)).clamp(0.0, 1.0);
    for (final deg in _angles) {
      final a = deg * math.pi / 180;
      final r = 8 + 16 * travel;
      final p = center + Offset(math.cos(a) * r, math.sin(a) * r);
      canvas.drawCircle(
        p,
        2.2 - 0.8 * travel,
        Paint()..color = color.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.t != t || old.color != color;
}
