import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/messages/history_sync_card.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_core/src/database/database.dart' as db;
import 'package:shared_preferences/shared_preferences.dart';

/// The bubbles of a history sync. With `SYNC_SHOTS` set to a folder, what is on
/// the screen is saved as a picture.
void main() {
  final me = '0x${'22' * 20}', here = '0x${'33' * 20}', other = '0x${'44' * 20}';

  setUpAll(() async {
    await (FontLoader('SpaceGrotesk')..addFont(rootBundle.load('assets/fonts/SpaceGrotesk-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final lang in ['en', 'es']) {
    testWidgets('who sees the button, and what the others see ($lang)', (t) async {
      SharedPreferences.setMockInitialValues({'history_sync_got_r2$lang': 412});
      t.view
        ..physicalSize = const Size(900, 640)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      PublicOS.database = db.AppDatabase(NativeDatabase.memory());
      PublicOS.myPublicosAddress = me;
      PublicOS.sessionBlockchainAddress = here;
      addTearDown(() => PublicOS.myPublicosAddress = PublicOS.sessionBlockchainAddress = null);

      var failed = false;
      HistorySyncCard.look = (id) async {
        if (id.startsWith('r3') && !failed) {
          failed = true;
          throw Exception('no connection');
        }
        return !id.startsWith('r5');
      };
      addTearDown(() => HistorySyncCard.look = PublicOSMessagesSync.isThere);

      final shown = <(String, HistorySync)>[];
      Future<void> store(String id, HistorySync what, String signer, {int hoursAgo = 0}) async {
        final at = DateTime.now().subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch;
        await PublicOS.database.insertOwnMessage(db.OwnMessagesCompanion.insert(
            messageId: '$id$lang', sessionAddress: here, peer: me, outgoing: true, signer: signer, sentAt: at, storedAt: at,
            contentType: 'publicos.dev/history_sync:1.0', content: await PublicOSMessages.encode(HistorySyncCodec(), what), status: const Value(1)));
        shown.add((id, what));
      }

      HistoryReady ready(String ask) => HistoryReady(device: 'Windows', ask: '$ask$lang', files: const ['f'], keyId: 'k', key: Uint8List(3));
      await t.runAsync(() async {
        await store('mine', const HistoryAsk(device: 'Android'), here);
        await store('theirs', const HistoryAsk(device: 'Android'), other);
        await store('answered', const HistoryAsk(device: 'Android'), other);
        await store('r1', ready('answered'), here);
        await store('old', const HistoryAsk(device: 'iPhone'), other, hoursAgo: 25);
        await store('got', const HistoryAsk(device: 'Android'), here);
        await store('r2', ready('got'), other);
        await store('r3', ready('mine'), other);
        await store('r5', ready('mine'), other);
        await store('r4', ready('got'), other, hoursAgo: 25);
      });
      Future<void> pass([int times = 15]) async {
        for (var i = 0; i < times; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await t.pump(const Duration(milliseconds: 60));
        }
      }

      await t.pumpWidget(RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              backgroundColor: const Color(0xFF06060A),
              body: Wrap(spacing: 12, runSpacing: 12, children: [
                for (final (i, (id, what)) in shown.indexed)
                  Container(
                    key: ValueKey(id),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: i.isEven ? const Color(0xFF2456C8) : const Color(0xFFF2D35B), borderRadius: BorderRadius.circular(18)),
                    child: HistorySyncCard(
                        content: what, messageId: '$id$lang',
                        ink: i.isEven ? Colors.white : Colors.black, paper: i.isEven ? const Color(0xFF2456C8) : const Color(0xFFF2D35B)),
                  ),
              ]),
            ),
          )));
      await pass();
      Finder within(String id, Finder f) => find.descendant(of: find.byKey(ValueKey(id)), matching: f);
      Future<void> shot(String name) async {
        final to = Platform.environment['SYNC_SHOTS'];
        if (to == null) return;
        await t.runAsync(() async {
          final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
          final png = await (await b.toImage(pixelRatio: 1.4)).toByteData(format: ui.ImageByteFormat.png);
          File('$to/publicos_desktop_${name}_$lang.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      // a button on the open ask of another device, and on the answer to this
      // one, where the server could not be asked at first
      expect(find.byType(FilledButton), findsNWidgets(2));
      expect(within('theirs', find.byType(FilledButton)), findsOneWidget);
      expect(within('r3', find.byType(FilledButton)), findsOneWidget);
      expect(within('r5', find.byType(FilledButton)), findsNothing, reason: 'its file is gone');
      expect(within('r1', find.byType(FilledButton)), findsNothing, reason: 'it answers another device');
      expect(within('r4', find.byType(FilledButton)), findsNothing, reason: 'over a day old');
      expect(within('theirs', find.textContaining('0x4444')), findsOneWidget, reason: 'the key, which can not be made up');
      expect(within('answered', find.textContaining('Windows')), findsOneWidget);
      expect(within('r2', find.textContaining('412')), findsOneWidget);
      await t.tap(within('r3', find.byType(FilledButton)));
      await pass();
      expect(within('r3', find.text(lang == 'en' ? 'Get backup' : 'Traer respaldo')), findsOneWidget);
      expect(within('r3', find.textContaining('0x4444')), findsOneWidget);
      await shot('states');

      // no messages run in this test: the press fails, says so and can be repeated
      await t.tap(within('theirs', find.byType(FilledButton)));
      await pass(25);
      expect(within('theirs', find.text(lang == 'en' ? 'Try again' : 'Intentar de nuevo')), findsOneWidget);
      expect(t.takeException(), isNull);
      await shot('failed');

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
