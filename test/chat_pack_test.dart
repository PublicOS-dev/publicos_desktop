import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_core/codecs.dart' show TextCodec;
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_core/src/database/database.dart' as db;
import 'package:publicos_core/src/utils/messages_client.dart' show OpenedMessage;
import 'package:publicos_core/src/utils/messages_wire.dart' show WireMessage;
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/router.dart';
import 'package:publicos_desktop/screens/chat_screen.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/animated_emoji.dart';
import 'package:publicos_desktop/widgets/messages/message_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 200 messages come in at once while a chat is open: they are told of one
/// time, the chat shows the newest, and someone reading further up stays there.
void main() {
  final me = '0x${'22' * 20}', peer = '0x${'11' * 20}', session = '0x${'33' * 20}', third = '0x${'44' * 20}';

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AnimatedEmojiStore.instance.ensureReady();
    await (FontLoader('SpaceGrotesk')..addFont(rootBundle.load('assets/fonts/SpaceGrotesk-Bold.ttf'))).load();
  });

  for (final up in [false, true]) {
    testWidgets(up ? 'reading further up: nothing moves' : 'at the end: the newest is on the screen', (t) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final tmp = Directory.systemTemp.createTempSync('chat_pack');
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

      Future<List<OpenedMessage>> some(String id, int n, int from, {String? by}) async => [
            for (var i = 0; i < n; i++)
              OpenedMessage(
                  message: WireMessage.fromJson({
                    'id': '$id$i', 'from': by ?? peer, 'to': me, 'signer': by ?? peer, 'sent_at': from + i * 60000, 'body': '', 'sig': ''}),
                  content: await PublicOSMessages.encode(TextCodec(), 'message $id $i'),
                  outgoing: false),
          ];
      await t.runAsync(() async {
        await PublicOSContacts.saveContact(mine);
        await PublicOSContacts.saveContact(other);
        await PublicOSMessages.storeAllOpened(session, await some('old', 120, now - 900 * 60000));
      });
      await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark().copyWith(extensions: [GlassTokens.dark]),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SimpleChatScreen(contact: other, inboxId: peer),
      ));
      Future<void> pass(int times) async {
        for (var i = 0; i < times; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await t.pump(const Duration(milliseconds: 30));
        }
      }

      Finder said(String id) => find.byWidgetPredicate((w) => w is MessageWidget && w.message.idXmtp == id, skipOffstage: false);
      bool onScreen(String id) =>
          said(id).evaluate().isNotEmpty && t.getRect(said(id)).bottom > 0 && t.getRect(said(id)).top < 860;
      await pass(60);
      expect(onScreen('old119'), isTrue);
      const kept = 'old100';
      if (up) {
        final chat = Scrollable.of(t.element(said(kept)));
        chat.position.jumpTo(chat.position.pixels + t.getRect(said(kept)).top - 300);
        await pass(5);
        expect(onScreen('old119'), isFalse);
      }
      final before = t.getRect(said(kept)).top;

      final together = <int>[], single = <Message>[];
      final a = PublicOSMessages.together.listen((l) => together.add(l.length)), b = PublicOS.messageStream.listen(single.add);
      addTearDown(() => Future.wait([a.cancel(), b.cancel()]));
      await t.runAsync(() async {
        final all = [...await some('new', 200, now - 300 * 60000), ...await some('else', 3, now, by: third)];
        // not waited for: the chat reads meanwhile, and needs the clock to run
        unawaited(PublicOSMessages.storeAllOpened(session, all));
      });
      for (var i = 0; i < 100 && said('new199').evaluate().isEmpty; i++) {
        await pass(5);
      }
      await pass(40);
      expect([together, single], [[203], isEmpty]);
      expect(said('else0'), findsNothing);
      if (up) {
        expect(t.getRect(said(kept)).top, closeTo(before, 1));
        expect(said('new199'), findsOneWidget, reason: 'it is there, further down');
      } else {
        expect(onScreen('new199'), isTrue);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
