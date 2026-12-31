// How many pieces a chat card draws once every reuse is counted. A card may
// name one piece many times, so a small message can unfold into a tree that
// holds the app; it is counted here before anything is drawn.
//
// The count is an upper estimate: a text equal to a piece's id counts as that
// piece, and a list template counts as the longest list in the card's data.
import 'dart:math' as math;
import 'package:a2ui_core/a2ui_core.dart';

/// Real cards draw tens of pieces. Past this one is not drawn at all.
const int maxDrawnPieces = 4000;

int _longestList(Object? v) {
  int best = 0;
  final todo = <Object?>[v];
  while (todo.isNotEmpty) {
    final x = todo.removeLast();
    if (x is List) {
      best = math.max(best, x.length);
      todo.addAll(x);
    }
    if (x is Map) todo.addAll(x.values);
  }
  return best;
}

/// Pieces drawn from the root, stopping at [maxDrawnPieces] + 1.
int drawnPieces(SurfaceModel surface) {
  const int over = maxDrawnPieces + 1;
  final all = {for (final c in surface.componentsModel.all) c.id: c};
  final int rows = math.max(1, _longestList(surface.dataModel.get('/')));
  final done = <String, int>{};
  final open = <String>{};
  late int Function(String) count;
  int walk(Object? v) {
    if (v is String) return all.containsKey(v) ? count(v) : 0;
    if (v is List) return v.fold(0, (n, x) => math.min(over, n + walk(x)));
    if (v is Map) {
      final bool template = v['componentId'] is String && v['path'] is String;
      final int n = v.values.fold(0, (n, x) => math.min(over, n + walk(x)));
      return math.min(over, template ? n * rows : n);
    }
    return 0;
  }
  count = (id) {
    final int? known = done[id];
    if (known != null) return known;
    if (!open.add(id)) return 0; // a loop: the package refuses it itself
    final int n = math.min(over, 1 + walk(all[id]!.properties));
    open.remove(id);
    return done[id] = n;
  };
  return all.containsKey(surface.rootId) ? count(surface.rootId) : 0;
}
