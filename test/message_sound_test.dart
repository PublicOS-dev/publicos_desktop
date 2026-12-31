import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/messages/sheets/message_sound_sheet.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_core/publicos_core.dart';

/// Picking the sound of a message. With `SOUND_SHOTS` set to a folder the
/// sheet is saved as a picture.
void main() {
  setUpAll(() async {
    await (FontLoader('SpaceGrotesk')..addFont(rootBundle.load('assets/fonts/SpaceGrotesk-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  test('every sound is in the app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(MessageSounds.all, hasLength(20));
    for (final s in MessageSounds.all) {
      expect((await MessageSounds.bytesOf(s)).length, greaterThan(20000), reason: s.id);
    }
  });

  for (final lang in ['en', 'es']) {
    testWidgets('press: it plays, it is kept; not kept: back to the one before ($lang)', (t) async {
      t.view
        ..physicalSize = const Size(360, 800)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final played = <String>[], told = <String>[];
      var works = true;
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(brightness: Brightness.dark, extensions: const [GlassTokens.dark]),
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: MessageSoundSheet(
                  picked: MessageSounds.standard, onPicked: (s) => told.add(s.id), play: (s) async => played.add(s.id), keep: (s) async => works),
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsNWidgets(20));
      await t.ensureVisible(find.text('Uplink'));
      await t.tap(find.text('Uplink'));
      await t.pumpAndSettle();
      expect([played, told], [['uplink'], ['uplink']]);
      await t.tap(find.byIcon(Icons.notifications_off_outlined));
      await t.pumpAndSettle();
      expect(told.removeLast(), 'silence');
      expect(played.removeLast(), 'silence');
      expect(find.byIcon(Icons.notifications_off_outlined), findsNothing, reason: 'it has the check now');
      await t.tap(find.text('Uplink'));
      await t.pumpAndSettle();
      told.removeLast();
      played.removeLast();
      works = false;
      await t.tap(find.text('Warp'));
      await t.pumpAndSettle();
      expect([played, told], [['uplink', 'warp'], ['uplink']]);
      final on = find.ancestor(of: find.byIcon(Icons.check_circle_rounded), matching: find.byType(Row)).first;
      expect(find.descendant(of: on, matching: find.text('Uplink')), findsOneWidget);
      works = true;
      await t.tap(find.text('Uplink'));
      await t.pumpAndSettle();
      final heights = {for (final e in find.byType(InkWell).evaluate()) if (e.size!.width > 60) e.size!.height};
      expect(heights, hasLength(1), reason: 'every row as tall as the next');
      final to = Platform.environment['SOUND_SHOTS'];
      if (to != null) {
        await t.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
          await File('$to/desktop_$lang.png').writeAsBytes((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }
    });
  }
}
