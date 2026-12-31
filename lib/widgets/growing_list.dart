import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

const _kGrow = Duration(milliseconds: 240);

/// Something that comes and goes on a screen: it grows into its place, and
/// shrinks out of it, instead of popping in. A null [child] = not there.
class GrowIn extends StatefulWidget {
  final Widget? child;

  /// Grow at the first build too; otherwise what is there from the start is
  /// just there.
  final bool fromStart;
  const GrowIn({super.key, required this.child, this.fromStart = false});

  @override
  State<GrowIn> createState() => _GrowInState();
}

class _GrowInState extends State<GrowIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _kGrow,
    value: widget.child == null || widget.fromStart ? 0 : 1,
  );
  late final Animation<double> _size =
      CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  Widget? _last; // still drawn while it shrinks

  @override
  void initState() {
    super.initState();
    _last = widget.child;
    if (widget.child != null) _c.forward();
  }

  @override
  void didUpdateWidget(GrowIn old) {
    super.didUpdateWidget(old);
    if (widget.child != null) {
      _last = widget.child;
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: _last,
        builder: (context, child) => _c.isDismissed
            ? const SizedBox(width: double.infinity)
            : IgnorePointer(
                ignoring: widget.child == null,
                child: SizeTransition(
                  sizeFactor: _size,
                  child: FadeTransition(
                    opacity: _size,
                    child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(_size), child: child),
                  ),
                ),
              ),
      );
}

class _Row {
  final String id;
  final bool fresh;
  bool leaving = false;
  _Row(this.id, {this.fresh = false});
}

/// A list of rows that grow in and shrink out as [ids] changes. It is as tall
/// as its rows, up to [maxHeight]; past that it scrolls inside.
class GrowingList extends StatefulWidget {
  final List<String> ids;
  final Widget Function(BuildContext context, String id) row;
  final double rowHeight, maxHeight;

  /// False = the change is shown at once (a search being typed).
  final bool animate;

  /// More than this at once is a list being filled, not people arriving: it is
  /// just there.
  final int crowd;
  final EdgeInsets padding;
  const GrowingList({
    super.key,
    required this.ids,
    required this.row,
    required this.rowHeight,
    required this.maxHeight,
    this.animate = true,
    this.crowd = 12,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<GrowingList> createState() => _GrowingListState();
}

class _GrowingListState extends State<GrowingList> {
  final ScrollController _scroll = ScrollController();
  late List<_Row> _rows = [for (final id in widget.ids) _Row(id)];
  Timer? _settle;

  @override
  void didUpdateWidget(GrowingList old) {
    super.didUpdateWidget(old);
    final now = widget.ids.toSet();
    final before = {for (final r in _rows) if (!r.leaving) r.id: r};
    final come = now.where((id) => !before.containsKey(id)).length;
    final gone = before.keys.where((id) => !now.contains(id)).length;
    final animate = widget.animate && old.animate && come + gone <= widget.crowd;
    final rows = [for (final id in widget.ids) before[id] ?? _Row(id, fresh: animate)];
    if (animate) {
      // who leaves shrinks where they stood
      for (final (i, r) in _rows.indexed) {
        if (now.contains(r.id)) continue;
        r.leaving = true;
        rows.insert(math.min(i, rows.length), r);
      }
      if (come + gone > 0) {
        _settle?.cancel();
        _settle = Timer(_kGrow + const Duration(milliseconds: 60), () {
          if (!mounted) return;
          setState(() => _rows = [for (final r in _rows) if (!r.leaving) r.fresh ? _Row(r.id) : r]);
        });
      }
    }
    _rows = rows;
  }

  @override
  void dispose() {
    _settle?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: ListView.builder(
          controller: _scroll,
          primary: false,
          shrinkWrap: true,
          padding: widget.padding,
          // while it all fits, a drag moves the page it is on
          physics: _rows.length * widget.rowHeight + widget.padding.vertical > widget.maxHeight ? null : const NeverScrollableScrollPhysics(),
          itemCount: _rows.length,
          itemBuilder: (context, i) {
            final r = _rows[i];
            return GrowIn(
              key: ValueKey(r.id),
              fromStart: r.fresh,
              child: r.leaving ? null : widget.row(context, r.id),
            );
          },
        ),
      );
}
