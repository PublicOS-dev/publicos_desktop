import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

/// Plays the "grow from the tail" entrance once: the bubble starts as a dot at
/// its tail corner (bottom-left when it comes in, bottom-right when it is mine)
/// and stretches open while it fades in. With [animate] false it draws the
/// child as is, so history and rebuilds never replay it.
class MessageArrival extends StatefulWidget {
  final bool animate;
  final bool isMe;
  final Widget child;

  const MessageArrival({
    super.key,
    required this.animate,
    required this.isMe,
    required this.child,
  });

  @override
  State<MessageArrival> createState() => _MessageArrivalState();
}

class _MessageArrivalState extends State<MessageArrival>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;

  static const _curve = Cubic(0.2, 0.9, 0.3, 1.0);

  @override
  void initState() {
    super.initState();
    if (widget.animate) Log.i('Arrival', 'mounted animating isMe=${widget.isMe}');
    if (widget.animate) {
      _c = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 380),
      )..forward();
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
    return AnimatedBuilder(
      animation: c,
      child: widget.child,
      builder: (context, child) {
        if (c.isCompleted) return child!;
        final t = _curve.transform(c.value);
        final sx = 0.1 + 0.9 * t;
        final sy = 0.3 + 0.7 * t;
        final opacity = (c.value / 0.6).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform(
            alignment: widget.isMe
                ? Alignment.bottomRight
                : Alignment.bottomLeft,
            transform: Matrix4.diagonal3Values(sx, sy, 1),
            child: child,
          ),
        );
      },
    );
  }
}
