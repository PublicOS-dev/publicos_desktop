import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/messages/end_anchored_scroll.dart';

/// The chat's own shape: per day a pinned header over an eager Column.
Widget _chat(ScrollController c, List<(String, double)> rows, {double height = 600}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: height,
          child: CustomScrollView(controller: c, slivers: [
            for (final day in ['a', 'b'])
              SliverMainAxisGroup(key: ValueKey(day), slivers: [
                const PinnedHeaderSliver(child: SizedBox(height: 40)),
                SliverToBoxAdapter(
                  child: Column(children: [
                    for (final (id, h) in rows)
                      if (id.startsWith(day)) SizedBox(key: ValueKey(id), height: h, child: Text(id)),
                  ]),
                ),
              ]),
          ]),
        ),
      ),
    );

List<(String, double)> _rows(int a, int b, {double first = 80}) => [
      for (var i = a; i > 0; i--) ('a$i', i == a ? first : 80),
      for (var i = 0; i < b; i++) ('b$i', 80),
    ];

void main() {
  // One pump is one painted frame: what is measured is what the eye gets.
  double bottom(WidgetTester t, String id) => t.getBottomLeft(find.byKey(ValueKey(id))).dy;
  double top(WidgetTester t, String id) => t.getTopLeft(find.byKey(ValueKey(id))).dy;

  testWidgets('the first frame is already at the end', (t) async {
    await t.pumpWidget(_chat(EndAnchoredScrollController(), _rows(10, 10)));
    expect(bottom(t, 'b9'), 600);
  });

  testWidgets('a picture that loads above does not move the end, not for one frame', (t) async {
    final c = EndAnchoredScrollController();
    await t.pumpWidget(_chat(c, _rows(10, 10)));
    await t.pumpWidget(_chat(c, _rows(10, 10, first: 300)));
    expect(bottom(t, 'b9'), 600);
    await t.pumpWidget(_chat(c, _rows(10, 10, first: 20)));
    expect(bottom(t, 'b9'), 600);
  });

  testWidgets('the keyboard: a smaller view stays at the end', (t) async {
    final c = EndAnchoredScrollController();
    await t.pumpWidget(_chat(c, _rows(10, 10)));
    await t.pumpWidget(_chat(c, _rows(10, 10), height: 350));
    expect(bottom(t, 'b9'), 350);
  });

  testWidgets('older messages come in above: what is read stays put', (t) async {
    final c = EndAnchoredScrollController();
    await t.pumpWidget(_chat(c, _rows(10, 10)));
    await t.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await t.pumpAndSettle();
    final before = top(t, 'b2');
    c.holdPlace();
    await t.pumpWidget(_chat(c, _rows(25, 10)));
    expect(top(t, 'b2'), before);
  });

  testWidgets('scrolled up, a new message below does not move the view', (t) async {
    final c = EndAnchoredScrollController();
    await t.pumpWidget(_chat(c, _rows(10, 10)));
    await t.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await t.pumpAndSettle();
    final before = top(t, 'b2');
    await t.pumpWidget(_chat(c, _rows(10, 11)));
    expect(top(t, 'b2'), before);
  });

  testWidgets('a chat shorter than the screen grows into a long one, at the end', (t) async {
    final c = EndAnchoredScrollController();
    await t.pumpWidget(_chat(c, _rows(0, 2)));
    c.holdPlace();
    await t.pumpWidget(_chat(c, _rows(20, 2)));
    expect(bottom(t, 'b1'), 600);
  });
}
