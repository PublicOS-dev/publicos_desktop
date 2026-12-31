import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/animated_emoji.dart';
import 'package:publicos_desktop/widgets/bounce_toggle_icon.dart';
import 'package:publicos_desktop/widgets/messages/bookmarks_list.dart';
import 'package:publicos_desktop/widgets/messages/conversation_settings_sheet.dart';
import 'package:publicos_desktop/widgets/messages/message_spots.dart';
import 'package:publicos_desktop/widgets/messages/message_widget.dart';
import 'package:publicos_desktop/screens/chat_screen.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/router.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_core/codecs.dart' show TextCodec;
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_core/src/database/database.dart' as db;
import 'package:shared_preferences/shared_preferences.dart';

/// The bookmarks of a chat: listed in its settings, and a tap goes there, also
/// when the message is far above what the chat had loaded. `BOOKMARK_SHOTS`
/// set to a folder saves pictures.
void main() {
  final me = '0x${'22' * 20}', peer = '0x${'11' * 20}', session = '0x${'33' * 20}';
  final shots = Platform.environment['BOOKMARK_SHOTS'];

  setUpAll(() async {
    // The hold menu waits for this store; made ready inside one test, the next one waits forever.
    SharedPreferences.setMockInitialValues({});
    await AnimatedEmojiStore.instance.ensureReady();
    await (FontLoader('SpaceGrotesk')..addFont(rootBundle.load('assets/fonts/SpaceGrotesk-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    if (shots != null) {
      await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(File('C:/Windows/Fonts/segoeui.ttf').readAsBytesSync())))).load();
    }
  });

  for (final lang in ['en', 'es']) {
    testWidgets('listed, and a tap goes to the message ($lang)', (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final tmp = Directory.systemTemp.createTempSync('chat_bookmarks');
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
      t.view
        ..physicalSize = const Size(900, 900)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      PublicOS.database = db.AppDatabase(NativeDatabase.memory());
      PublicOS.secureStorage = const FlutterSecureStorage();
      PublicOS.myPublicosAddress = me;
      PublicOS.sessionBlockchainAddress = session;
      PublicOS.isAuthenticated = true;
      addTearDown(() => PublicOS.isAuthenticated = false);
      addTearDown(() => PublicOS.myPublicosAddress = PublicOS.sessionBlockchainAddress = null);
      final mine = Contact(displayName: 'jmsl', publicosAddress: EthereumAddress.fromHex(me), records: []);
      final other = Contact(displayName: 'Ana', publicosAddress: EthereumAddress.fromHex(peer), records: []);
      AppStateNotifier.instance = AppStateNotifier();
      AppStateNotifier.setMyContact(mine);
      final now = DateTime.now().millisecondsSinceEpoch;
      await t.runAsync(() async {
        await PublicOSContacts.saveContact(mine);
        await PublicOSContacts.saveContact(other);
        for (var i = 0; i < 900; i++) {
          final out = i % 3 == 0;
          final said = i == 40 ? 'The gate code is 4489. ${'Keep it safe. ' * 40}' : 'message number $i';
          await PublicOS.database.insertOwnMessage(db.OwnMessagesCompanion(
            messageId: Value('m$i'),
            sessionAddress: Value(session),
            peer: Value(peer),
            outgoing: Value(out),
            signer: Value(out ? session : peer),
            sentAt: Value(now - (900 - i) * 600000),
            storedAt: Value(now),
            readAt: Value(now),
            contentType: const Value('xmtp.org/text:1.0'),
            content: Value(await PublicOSMessages.encode(TextCodec(), said)),
          ));
        }
        await PublicOSSettings.setSetting(
            'message_bookmarks_${PublicOSMessages.topicOf(peer)}',
            Record.asSettings(key: 'message_bookmarks_${PublicOSMessages.topicOf(peer)}', value: '["m40","gone","m890","m300","m889"]', isExpired: false, isSystem: true));
      });

      VoidCallback? settings;
      await t.pumpWidget(RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.dark().copyWith(extensions: [GlassTokens.dark]),
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SimpleChatScreen(contact: other, inboxId: peer, onChatSettingsAvailable: (o) => settings = o),
          )));
      Future<void> pass(int times) async {
        for (var i = 0; i < times; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await t.pump(const Duration(milliseconds: 30));
        }
      }

      Future<void> shot(String name) async {
        if (shots == null) return;
        await t.runAsync(() async {
          final image = await (find.byKey(const ValueKey('shot')).evaluate().single.renderObject as RenderRepaintBoundary).toImage();
          File('$shots/desktop_${name}_$lang.png').writeAsBytesSync((await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }

      Finder said(String id) => find.byWidgetPredicate((w) => w is MessageWidget && w.message.idXmtp == id);
      await pass(60);
      expect(said('m899'), findsOneWidget);
      expect(said('m300'), findsNothing, reason: 'not loaded yet');

      Future<void> openList() async {
        settings!();
        await pass(25);
        await t.tap(find.text(lang == 'en' ? 'Bookmarks' : 'Guardados'));
        await pass(25);
      }

      for (final id in ['m890', 'm300', 'm40']) {
        await openList();
        final inList = find.descendant(of: find.byType(BookmarksList), matching: said(id));
        expect(inList, findsOneWidget);
        if (id == 'm890') {
          expect(t.getTopLeft(inList).dy, lessThan(t.getTopLeft(find.descendant(of: find.byType(BookmarksList), matching: said('m300'))).dy));
          expect(find.descendant(of: find.byType(BookmarksList), matching: find.byType(MessageWidget)), findsNWidgets(4));
          final sheet = t.getSize(find.byType(ConversationSettingsSheet)).height;
          expect(sheet, greaterThan(t.view.physicalSize.height * 0.85), reason: 'the whole height');
          await shot('list');
        }
        await t.ensureVisible(inList);
        await pass(3);
        await t.tap(inList, warnIfMissed: false); // the row on top of the bubble takes it
        // The line lights up once the chat is there.
        final since = Stopwatch()..start();
        bool lit() => find.byWidgetPredicate((w) => w is CustomPaint && w.painter is SpotLight && (w.painter as SpotLight).strength == 1).evaluate().isNotEmpty;
        for (var i = 0; i < 1000 && !lit(); i++) {
          await pass(1);
        }
        expect(lit(), isTrue, reason: 'it points at $id');
        debugPrint('$id reached in ${since.elapsedMilliseconds} ms');
        await shot('lit_$id');
        await pass(60);
        expect(lit(), isFalse);
        expect(find.byType(ConversationSettingsSheet), findsNothing);
        final r = t.getRect(said(id));
        debugPrint('$id at $r');
        expect(r.top, inInclusiveRange(40, t.view.physicalSize.height * 0.75), reason: '$id is on the screen');
        await shot('at_$id');
      }

      // bookmarked now: the mark plays; one from before does not
      bool plays(String id) => t.widget<BounceToggleIcon>(find.descendant(of: said(id), matching: find.byType(BounceToggleIcon))).playAtStart;
      expect(plays('m40'), isFalse);
      await t.longPress(find.descendant(of: said('m41'), matching: find.textContaining('number 41', findRichText: true)).first);
      // The hold menu waits for the emoji files, which are read for real.
      for (var i = 0; i < 200 && find.byIcon(Icons.bookmark_border_rounded).evaluate().isEmpty; i++) {
        await pass(5);
      }
      await pass(20);
      await t.tap(find.byIcon(Icons.bookmark_border_rounded).last);
      await pass(9);
      await shot('mark');
      expect(plays('m41'), isTrue);
      await pass(30);
      late final String kept;
      await t.runAsync(() async => kept = (await PublicOSSettings.getSetting('message_bookmarks_${PublicOSMessages.topicOf(peer)}'))!.value);
      expect(kept, contains('m41'));

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 40));
    });
  }
}
