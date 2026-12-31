import 'package:flutter/material.dart';

/// Where each message of an open chat is on its list, by network id: the chat
/// scrolls to one and points at it. Twin: the same file in the other app.
class MessageSpots {
  final Map<String, _MessageSpotState> _at = {};

  /// Null = that message is not on the list.
  BuildContext? contextOf(String id) => _at[id]?.context;

  /// Lights up the line of the message for a moment.
  void pointAt(String id) => _at[id]?._light();
}

class MessageSpot extends StatefulWidget {
  final MessageSpots spots;
  final String? id;
  final Color color;
  final Widget child;
  const MessageSpot({super.key, required this.spots, required this.id, required this.color, required this.child});

  @override
  State<MessageSpot> createState() => _MessageSpotState();
}

class _MessageSpotState extends State<MessageSpot> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void initState() {
    super.initState();
    if (widget.id != null) widget.spots._at[widget.id!] = this;
  }

  @override
  void didUpdateWidget(MessageSpot old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    _leave(old.id);
    if (widget.id != null) widget.spots._at[widget.id!] = this;
  }

  void _leave(String? id) {
    if (identical(widget.spots._at[id], this)) widget.spots._at.remove(id);
  }

  void _light() {
    setState(() => _c ??= AnimationController(vsync: this, duration: const Duration(milliseconds: 1500)));
    _c!.forward(from: 0);
  }

  @override
  void dispose() {
    _leave(widget.id);
    _c?.dispose();
    super.dispose();
  }

  // The same tree lit or not, so the bubble inside keeps its state.
  @override
  Widget build(BuildContext context) => CustomPaint(painter: SpotLight(_c, widget.color), child: widget.child);
}

class SpotLight extends CustomPainter {
  final AnimationController? c;
  final Color color;
  SpotLight(this.c, this.color) : super(repaint: c);

  /// 0 = not lit, 1 = fully.
  double get strength {
    final t = c?.value ?? 0;
    if (t == 0 || t == 1) return 0;
    return t < 0.12 ? t / 0.12 : (t < 0.45 ? 1.0 : 1 - Curves.easeOut.transform((t - 0.45) / 0.55));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final a = strength;
    if (a == 0) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.26 * a));
  }

  @override
  bool shouldRepaint(SpotLight old) => old.c != c || old.color != color;
}
