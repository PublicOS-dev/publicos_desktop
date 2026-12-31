import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/attachment_icon.dart';
import 'package:publicos_desktop/widgets/message_input.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The attachment row shows its drawings, in both themes and languages.
/// `EDITOR_SHOTS=<dir>` also writes the pictures.
void main() {
  for (final light in [false, true]) {
    testWidgets('attachment row, ${light ? 'light' : 'dark'}', (t) async {
      t.view.physicalSize = const Size(520, 260);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final shot = GlobalKey();
      final tokens = light ? GlassTokens.light : GlassTokens.dark;
      await t.pumpWidget(RepaintBoundary(
        key: shot,
        child: MaterialApp(
          theme: ThemeData(
            brightness: light ? Brightness.light : Brightness.dark,
            extensions: [tokens],
          ),
          locale: Locale(light ? 'es' : 'en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Align(
                alignment: Alignment.bottomCenter,
                child: MessageInput(canMoney: true)),
          ),
        ),
      ));
      await t.tap(find.byIcon(Icons.attach_file_rounded));
      for (var i = 0; i < 5; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(
          t.widgetList<AttachmentIcon>(find.byType(AttachmentIcon)).map((w) => w.art),
          // the row's five (no location on desktop), then the voice note button
          [...AttachmentArt.values.take(5), AttachmentArt.mic]);
      expect(t.getSize(find.byType(AttachmentIcon).last), const Size(26, 26));
      final field = t.getRect(find.ancestor(
          of: find.byType(TextField), matching: find.byType(Material)).first);
      final mic = t.getRect(find.byType(AttachmentIcon).last);
      // Within half a pixel: the test font makes the field 41, not 40.
      expect(mic.center.dy, closeTo(field.center.dy, 0.5));
      expect(t.takeException(), isNull);
      final dir = Platform.environment['EDITOR_SHOTS'];
      if (dir != null) {
        await t.runAsync(() async {
          final o = shot.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final d = await (await o.toImage(pixelRatio: 2))
              .toByteData(format: ui.ImageByteFormat.png);
          await File('$dir/publicos_desktop_attach_${light ? 'light' : 'dark'}.png')
              .writeAsBytes(d!.buffer.asUint8List());
        });
      }
    });
  }

  // The real font: the test font's letters are far wider.
  Future<void> open(WidgetTester t, double width,
      {double text = 1, bool money = true, String locale = 'es', String? shotName}) async {
    t.view.physicalSize = Size(width, 200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final bytes = await File('assets/fonts/SpaceGrotesk-SemiBold.ttf').readAsBytes();
      await (FontLoader('SpaceGrotesk')
            ..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    });
    final shot = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: shot,
      child: MaterialApp(
        theme: ThemeData(
            brightness: Brightness.dark, extensions: const [GlassTokens.dark]),
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!),
        home: Scaffold(
          body: Align(
              alignment: Alignment.bottomCenter,
              child: MessageInput(canMoney: money)),
        ),
      ),
    ));
    await t.tap(find.byIcon(Icons.attach_file_rounded));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 200));
    }
    final dir = Platform.environment['EDITOR_SHOTS'];
    if (dir != null && shotName != null) {
      await t.runAsync(() async {
        final o =
            shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final d = await (await o.toImage(pixelRatio: 2))
            .toByteData(format: ui.ImageByteFormat.png);
        await File('$dir/publicos_desktop_$shotName.png')
            .writeAsBytes(d!.buffer.asUint8List());
      });
    }
  }

  for (final (width, text) in [(360.0, 1.0), (360.0, 1.3), (412.0, 1.3), (900.0, 1.0)]) {
    testWidgets('all five fit $width, text x$text', (t) async {
      await open(t, width, text: text, shotName: 'fit_${width.toInt()}_$text');
      final last = find.text('Contacto');
      expect(t.getRect(last).right, lessThanOrEqualTo(width));
      for (final label in ['Imagen', 'Docs', 'Enviar', 'Solicitar', 'Contacto']) {
        final p = t.renderObject<RenderParagraph>(find.text(label));
        expect(p.didExceedMaxLines, isFalse, reason: label);
        expect(p.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(p.size.width),
            reason: label);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('four start at the left, spaced like five', (t) async {
    await open(t, 360);
    final five = t.getCenter(find.text('Docs'));
    await t.pumpWidget(const SizedBox());
    await open(t, 360, money: false, shotName: 'four');
    expect(find.text('Solicitar'), findsNothing);
    expect(find.text('Ubicación'), findsNothing);
    expect(t.getCenter(find.text('Docs')), five);
  });
}
