import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/screens/create_org_page.dart';
import 'package:publicos_desktop/router.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_core/src/database/database.dart' as db;
import 'package:shared_preferences/shared_preferences.dart';

/// The "create an organization" page, both steps, at large text on narrow
/// phones: nothing overflows, and in Spanish none of its English is left.
/// `--dart-define=SHOTS=<folder>` also saves a picture of each step.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  final me = '0x${'22' * 20}', session = '0x${'33' * 20}';

  setUpAll(() async {
    // the real letters: the test font is twice as wide
    final bytes = File('assets/fonts/SpaceGrotesk-SemiBold.ttf').readAsBytesSync();
    for (final family in ['SpaceGrotesk', 'Roboto']) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  for (final lang in ['en', 'es']) {
    for (final width in [320.0, 412.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        final name = '${lang}_${width.toInt()}_$scale';
        testWidgets('create org $name', (t) async {
          SharedPreferences.setMockInitialValues({});
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
          t.view
            ..devicePixelRatio = 1
            ..physicalSize = Size(width, 900);
          addTearDown(t.view.reset);

          final base = db.AppDatabase(NativeDatabase.memory());
          PublicOS.database = base;
          PublicOS.myPublicosAddress = me;
          PublicOS.sessionBlockchainAddress = session;
          addTearDown(() {
            PublicOS.myPublicosAddress = null;
            PublicOS.sessionBlockchainAddress = null;
          });
          AppStateNotifier.instance = AppStateNotifier();
          AppStateNotifier.setMyContact(Contact(
              displayName: 'jmsl', publicosAddress: EthereumAddress.fromHex(me), isCitizen: true));
          await t.runAsync(() => PublicOSContacts.saveContact(Contact(
              displayName: 'Pantera', publicosDisplayName: 'Pantera', isCitizen: false,
              publicosAddress: EthereumAddress.fromHex('0x${'44' * 20}'))));

          final key = GlobalKey();
          Future<void> pass() async {
            for (var i = 0; i < 8; i++) {
              await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
              await t.pump(const Duration(milliseconds: 100));
            }
          }

          final seen = <String>{};
          Future<void> step(String s) async {
            await pass();
            for (final w in t.widgetList<Text>(find.byType(Text))) {
              seen.add(w.data ?? '');
            }
            if (_shots.isEmpty) return;
            await t.runAsync(() async {
              final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
              final data = await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png);
              File('$_shots/${name}_$s.png')
                ..createSync(recursive: true)
                ..writeAsBytesSync(data!.buffer.asUint8List());
            });
          }

          await t.pumpWidget(RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData.dark(),
              locale: Locale(lang),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: const CreateOrgPage(),
            ),
          ));
          final l10n = lookupAppLocalizations(Locale(lang));
          await step('1_members');
          await t.tap(find.text('Pantera'));
          await t.tap(find.byType(Switch));
          await step('2_picked');
          await t.tap(find.text(l10n.createOrgNext));
          await step('3_details');
          await t.enterText(find.byType(TextField).last, 'a_');
          await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -3000));
          await step('4_bottom');
          expect(find.text(l10n.createOrgCantJoin), findsOneWidget);
          expect(find.text(l10n.createOrgPublicNote), findsOneWidget);
          expect(t.takeException(), isNull);
          if (lang == 'es') {
            final english = RegExp(r'\b(the|your|members?|name|must|create|organization|vote|next)\b', caseSensitive: false);
            expect(seen.where(english.hasMatch), isEmpty);
          }
          await t.pumpWidget(const SizedBox());
          await t.runAsync(base.close);
        });
      }
    }
  }
}
