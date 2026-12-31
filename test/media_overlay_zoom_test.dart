import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/widgets/media_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Zoom and drag in the focused screen, with a tall strip and a wide picture,
/// on a phone of 448 x 997 points.
Future<Uint8List> _picture(WidgetTester t, int w, int h) async =>
    (await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawRect(Rect.fromLTWH(0, 0, w * 1.0, h * 1.0), Paint()..color = Colors.teal);
      final img = await r.endRecording().toImage(w, h);
      return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    }))!;

const _screen = Size(448, 997);

Future<void> _show(WidgetTester t, Uint8List png, {int count = 3}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = _screen * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final items = [
    for (var i = 0; i < count; i++)
      ChatMediaItem(
          heroTag: 'm$i', filename: 'a.png', isVideo: false, bytes: png,
          load: () async => png, header: const SizedBox()),
  ];
  await t.pumpWidget(MaterialApp(
    theme: ThemeData.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const Scaffold(),
  ));
  final nav = t.state<NavigatorState>(find.byType(Navigator));
  nav.push(PageRouteBuilder(
    opaque: false,
    pageBuilder: (c, _, __) => count == 0
        ? MediaOverlay(imageData: png, heroTag: 'm', onClose: () => Navigator.pop(c))
        : MediaOverlay(
        chat: items, initialIndex: count ~/ 2, heroTag: 'm${count ~/ 2}', onClose: () => Navigator.pop(c)),
  ));
  await t.pump(); await t.pump(const Duration(milliseconds: 50));
  await t.runAsync(() => precacheImage(MemoryImage(png), t.element(find.byType(Navigator))));
  await t.pumpAndSettle();
}

/// The picture nearest the middle of the screen.
Rect _rect(WidgetTester t) {
  final all = find.byType(RawImage).evaluate().map((e) => e.renderObject! as RenderBox).map(_box).toList()
    ..sort((a, b) => (a.center.dx - 224).abs().compareTo((b.center.dx - 224).abs()));
  return all.first;
}

Rect _box(RenderBox b) {
  return MatrixUtils.transformRect(b.getTransformTo(null), Offset.zero & b.size);
}

Future<void> _doubleTap(WidgetTester t, Offset p) async {
  await t.tapAt(p);
  await t.pump(const Duration(milliseconds: 80));
  await t.tapAt(p);
  await t.pumpAndSettle();
}

Future<void> _drag(WidgetTester t, Offset from, Offset by) async {
  final g = await t.startGesture(from);
  for (var i = 0; i < 20; i++) {
    await g.moveBy(by / 20);
    await t.pump(const Duration(milliseconds: 16));
  }
  await t.pump(const Duration(milliseconds: 200));
  await g.up();
  await t.pumpAndSettle();
}

/// Two fingers going apart around [c]; the first one slides [lead] points
/// before the second lands.
Future<void> _pinch(WidgetTester t, Offset c, {double lead = 0, double by = 80}) async {
  final a = await t.startGesture(c + const Offset(-20, 0), pointer: 7);
  if (lead > 0) {
    await a.moveBy(Offset(-lead, 0));
    await t.pump(const Duration(milliseconds: 16));
  }
  final b = await t.startGesture(c + const Offset(20, 0), pointer: 8);
  for (var i = 0; i < 20; i++) {
    await a.moveBy(Offset(-by / 20, 0));
    await b.moveBy(Offset(by / 20, 0));
    await t.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await t.pumpAndSettle();
}

void main() {
  for (final (name, w, h) in const [('strip', 270, 1330), ('board', 270, 696), ('wide', 640, 360)]) {
    testWidgets('$name: any edge reaches the middle, from any finger position', (t) async {
      await _show(t, await _picture(t, w, h));
      final fit = _rect(t);
      final c = fit.center;
      await _doubleTap(t, c);
      expect(_rect(t).width, greaterThanOrEqualTo(447));
      await _drag(t, c, const Offset(900, 0));
      expect(_rect(t).left, closeTo(c.dx, 1));
      await _drag(t, c, const Offset(-3000, 0));
      expect(_rect(t).right, closeTo(c.dx, 1));
      await _drag(t, c, const Offset(0, 4000));
      expect(_rect(t).top, closeTo(c.dy, 1));
      final from = _rect(t).top;
      await _drag(t, const Offset(12, 500), const Offset(0, -150));
      expect(_rect(t).top - from, closeTo(-150, 1));
      await _drag(t, const Offset(436, 160), const Offset(0, -100));
      expect(_rect(t).top - from, closeTo(-250, 1));
      await _doubleTap(t, c);
      expect(_rect(t).center.dx, closeTo(c.dx, 0.5));
      expect(_rect(t).width, closeTo(fit.width, 0.5));
    });

    for (final lead in const [0.0, 24.0, 60.0]) {
      testWidgets('$name: a pinch zooms when the first finger led by ${lead.round()}', (t) async {
        await _show(t, await _picture(t, w, h));
        final fit = _rect(t);
        await _pinch(t, fit.center, lead: lead);
        expect(_rect(t).width, greaterThan(fit.width * 1.8));
        await _pinch(t, fit.center, by: -15);
        await _pinch(t, fit.center, by: -15);
        await _pinch(t, fit.center, by: -15);
        expect(_rect(t).width, closeTo(fit.width, 1));
        expect(_rect(t).center.dx, closeTo(fit.center.dx, 1));
      });
    }
  }

  testWidgets('not zoomed, a swipe still turns the page; zoomed, it does not', (t) async {
    await _show(t, await _picture(t, 270, 696));
    final pages = t.widget<PageView>(find.byType(PageView)).controller!;
    await _drag(t, const Offset(224, 460), const Offset(-300, 0));
    expect(pages.page, 2);
    await _doubleTap(t, const Offset(224, 460));
    await _drag(t, const Offset(224, 460), const Offset(300, 0));
    expect(pages.page, 2);
    await _doubleTap(t, const Offset(224, 460));
    await _drag(t, const Offset(224, 460), const Offset(300, 0));
    expect(pages.page, 1);
  });

  testWidgets('a lone picture: a tap beside it closes, not on it, not zoomed', (t) async {
    final png = await _picture(t, 270, 1330);
    await _show(t, png, count: 0);
    expect(find.byType(MediaOverlay), findsOneWidget);
    await t.tapAt(const Offset(224, 460));
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byType(MediaOverlay), findsOneWidget);
    await _doubleTap(t, const Offset(224, 460));
    await t.tapAt(const Offset(12, 460));
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byType(MediaOverlay), findsOneWidget);
    await _doubleTap(t, const Offset(224, 460));
    await t.tapAt(const Offset(12, 460));
    await t.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byType(MediaOverlay), findsNothing);
  });

  testWidgets('mouse wheel: zooms on the pointer, and back to the center', (t) async {
    await _show(t, await _picture(t, 270, 696));
    final fit = _rect(t);
    const at = Offset(150, 300);
    final under = (at - fit.topLeft) / fit.width;
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
    for (var i = 0; i < 2; i++) {
      await t.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      await t.pump();
    }
    final now = _rect(t);
    expect(now.width / fit.width, closeTo(2.718, 0.01));
    expect(now.topLeft.dx + under.dx * now.width, closeTo(at.dx, 1));
    expect(now.topLeft.dy + under.dy * now.width, closeTo(at.dy, 1));
    for (var i = 0; i < 4; i++) {
      await t.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      await t.pump();
    }
    expect(_rect(t).center.dx, closeTo(fit.center.dx, 0.5));
    expect(_rect(t).width, closeTo(fit.width, 0.5));
  });

  for (final (name, steps) in const [('quick', 10), ('slow', 200)]) {
    testWidgets('touchpad: a $name pinch zooms, two fingers then move it', (t) async {
      await _show(t, await _picture(t, 270, 696));
      final pages = t.widget<PageView>(find.byType(PageView)).controller!;
      final fit = _rect(t);
      final pad = TestPointer(1, PointerDeviceKind.trackpad);
      await t.sendEventToBinding(pad.panZoomStart(fit.center));
      for (var i = 1; i <= steps; i++) {
        await t.sendEventToBinding(pad.panZoomUpdate(fit.center, scale: 1 + i / steps));
        await t.pump(const Duration(milliseconds: 8));
      }
      await t.sendEventToBinding(pad.panZoomEnd());
      await t.pumpAndSettle();
      expect(_rect(t).width / fit.width, closeTo(2, 0.05));
      final from = _rect(t).center;
      await t.sendEventToBinding(pad.panZoomStart(fit.center));
      for (var i = 1; i <= 20; i++) {
        await t.sendEventToBinding(pad.panZoomUpdate(fit.center, pan: Offset(-5.0 * i, -3.0 * i)));
        await t.pump(const Duration(milliseconds: 8));
      }
      await t.sendEventToBinding(pad.panZoomEnd());
      await t.pumpAndSettle();
      expect(_rect(t).center.dx - from.dx, closeTo(-100, 1));
      expect(_rect(t).center.dy - from.dy, closeTo(-60, 1));
      expect(pages.page, 1);
    });
  }

  testWidgets('touchpad: not zoomed, two fingers sideways turn the page', (t) async {
    await _show(t, await _picture(t, 270, 696));
    final pages = t.widget<PageView>(find.byType(PageView)).controller!;
    final pad = TestPointer(1, PointerDeviceKind.trackpad);
    await t.sendEventToBinding(pad.panZoomStart(const Offset(224, 460)));
    for (var i = 1; i <= 20; i++) {
      await t.sendEventToBinding(pad.panZoomUpdate(const Offset(224, 460), pan: Offset(-15.0 * i, 0)));
      await t.pump(const Duration(milliseconds: 8));
    }
    await t.sendEventToBinding(pad.panZoomEnd());
    await t.pumpAndSettle();
    expect(pages.page, 2);
  });
}
