import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/messages/message_widget.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/codecs.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_core/src/database/database.dart' as db;
import 'package:shared_preferences/shared_preferences.dart';

/// Every address asked for; each answers 404.
class _Net extends HttpOverrides {
  final asked = <Uri>[];
  @override
  HttpClient createHttpClient(SecurityContext? c) => _Client(asked);
}

class _Client implements HttpClient {
  final List<Uri> asked;
  _Client(this.asked);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    asked.add(url);
    throw const SocketException('test');
  }
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// A file in a chat that is not on its sender's own server waits for a tap.
void main() {
  final me = '0x${'22' * 20}', ana = '0x${'33' * 20}';
  const home = 'https://feeds.example.org', other = 'https://files.elsewhere.net';
  late _Net net;

  RemoteAttachmentContent file(int n, String server, {String? caption, String ext = 'png'}) => RemoteAttachmentContent(
      url: '$server/m/$n', contentDigest: '$n' * 64, secret: Uint8List(32), salt: Uint8List(32), nonce: Uint8List(12),
      scheme: 'https', contentLength: 100, filename: 'p$n.$ext', description: caption);

  Future<void> show(WidgetTester t, String from, MessageType type, Object value,
      {String lang = 'en', double text = 1}) async {
    net = _Net();
    HttpOverrides.global = net;
    addTearDown(() => HttpOverrides.global = null);
    SharedPreferences.setMockInitialValues({
      'messages_home_$ana': home,
      'messages_home_${ana}_at': DateTime.now().millisecondsSinceEpoch,
    });
    PublicOS.database = db.AppDatabase(NativeDatabase.memory());
    t.view
      ..physicalSize = const Size(412, 500)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)), child: w!),
      home: RepaintBoundary(
        key: const Key('shot'),
        child: Scaffold(
          body: MessageWidget(
            message: Message(
                id: 1, idXmtp: 'm1', xmtpConversationTopic: ana, senderAddress: from, senderInboxId: from,
                content: MessageContent(type: type, value: value), timestamp: DateTime(2026, 12, 29)),
            myInboxId: me,
            isGroupChat: false,
          ),
        ),
      ),
    ));
    await settle(t);
  }

  testWidgets('elsewhere: nothing is asked until the tap, the caption shows', (t) async {
    await show(t, ana, MessageType.remoteAttachment, file(1, other, caption: 'look at this'));
    expect(find.text('Tap to download'), findsOneWidget);
    expect(find.text('files.elsewhere.net'), findsOneWidget);
    expect(find.textContaining('look at this', findRichText: true), findsWidgets);
    expect(net.asked, isEmpty);
    await t.tap(find.text('Tap to download'));
    await settle(t);
    expect(net.asked.map((u) => u.host).toSet(), {'files.elsewhere.net'});
    expect(find.text('Tap to download'), findsNothing);
  });

  testWidgets('on the sender\'s own server, or mine: loads by itself', (t) async {
    await show(t, ana, MessageType.remoteAttachment, file(1, home));
    expect(find.text('Tap to download'), findsNothing);
    expect(net.asked, isNotEmpty);
    await t.pumpWidget(const SizedBox());
    await show(t, me, MessageType.remoteAttachment, file(2, other));
    expect(find.text('Tap to download'), findsNothing);
    expect(net.asked, isNotEmpty);
  });

  for (final (lang, text) in const [('en', 1.0), ('es', 1.0), ('en', 2.0), ('es', 2.0)]) {
    testWidgets('gallery: each file on its own, $lang, text x$text', (t) async {
      final many = MultiRemoteAttachmentContent(
          attachments: [file(1, other), file(2, home), file(3, other), file(4, other, ext: 'pdf')]);
      await show(t, ana, MessageType.multiRemoteAttachment, many, lang: lang, text: text);
      final word = lang == 'en' ? 'Tap to download' : 'Toca para descargar';
      expect(find.text(word), findsNWidgets(3));
      expect(net.asked.map((u) => u.host).toSet(), {'feeds.example.org'});
      expect(t.takeException(), isNull);
      final dir = Platform.environment['SHOTS'];
      if (dir != null) {
        await t.runAsync(() async {
          final i = await t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot'))).toImage();
          File('$dir/${lang}_$text.png')
              .writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }
      await t.tap(find.text(word).first);
      await settle(t);
      expect(find.text(word), findsNWidgets(2));
    });
  }

  setUpAll(() async {
    final font = File('assets/fonts/SpaceGrotesk-Regular.ttf');
    if (!font.existsSync()) return;
    final b = ByteData.sublistView(font.readAsBytesSync());
    for (final f in ['Roboto', 'Segoe UI']) {
      await (FontLoader(f)..addFont(Future.value(b))).load();
    }
  });
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 60));
  }
}
