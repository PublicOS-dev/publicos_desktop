import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Scroll controller of a chat: the list opens at its end and stays there.
///
/// The place is worked out inside layout, in the same frame the content or the
/// viewport changes size, so no frame is ever painted at the wrong place. A
/// correction after the frame (a jumpTo in a post-frame callback or in a
/// metrics notification) always shows one wrong frame first.
///
/// Twin: the same file in the other app (client `components/messages/`,
/// desktop `widgets/messages/`).
class EndAnchoredScrollController extends ScrollController {
  EndAnchoredScrollController() : super(keepScrollOffset: false);

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics,
          ScrollContext context, ScrollPosition? oldPosition) =>
      _EndAnchoredPosition(
          physics: physics, context: context, oldPosition: oldPosition);

  /// Call right before content is added ABOVE what is on screen: the next
  /// layout keeps the distance to the end, so what is being read stays put.
  void holdPlace() {
    for (final p in positions) {
      (p as _EndAnchoredPosition).holdPlace();
    }
  }
}

class _EndAnchoredPosition extends ScrollPositionWithSingleContext {
  _EndAnchoredPosition(
      {required super.physics, required super.context, super.oldPosition})
      : super(keepScrollOffset: false);

  /// This close to the end counts as being at the end.
  static const double _slack = 4;

  bool _hold = false;

  void holdPlace() {
    _hold = true;
    // For the coming frame only: when the content turns out not to change
    // size, a later change of another kind must not use it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _hold = false);
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final double target;
    if (!haveDimensions) {
      target = maxScrollExtent; // the first layout: open at the end
    } else {
      final double grown = maxScrollExtent - this.maxScrollExtent;
      final bool atEnd = pixels >= this.maxScrollExtent - _slack;
      if (grown == 0) {
        target = pixels;
      } else if (atEnd) {
        target = maxScrollExtent;
      } else if (_hold) {
        target = (pixels + grown).clamp(minScrollExtent, maxScrollExtent);
      } else {
        target = pixels;
      }
    }
    // The viewport lays out again for the place it is given here, so the new
    // size is recorded together with it.
    final bool moved = (target - pixels).abs() > precisionErrorTolerance;
    if (moved) correctPixels(target);
    final bool accepted =
        super.applyContentDimensions(minScrollExtent, maxScrollExtent);
    return accepted && !moved;
  }
}
