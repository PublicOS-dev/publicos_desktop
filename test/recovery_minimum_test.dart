import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/recovery_minimum.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How many recovery contacts must agree: the row, its button and the picture,
/// at large text on narrow phones, in both languages.
/// `--dart-define=SHOTS=<folder>` also saves a picture of each.
const _shots = String.fromEnvironment('SHOTS');

List<Contact> _people(int n) => [
      for (var i = 0; i < n; i++)
        Contact(
          displayName: ['ana', 'beto', 'carla', 'dario', 'elena', 'fer'][i % 6],
          publicosAddress: EthereumAddress.fromHex('0x${(0xa1 + i * 7919).toRadixString(16).padLeft(40, '0')}'),
          records: [],
        ),
    ];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
  });

  setUpAll(() async {
    final bytes = File('assets/fonts/SpaceGrotesk-SemiBold.ttf').readAsBytesSync();
    for (final family in ['SpaceGrotesk', 'Roboto']) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
  });

  final key = GlobalKey();
  Future<void> show(WidgetTester t, Widget child, {String lang = 'en', double width = 412, double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 900);
    addTearDown(t.view.reset);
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
        home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child)),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (_shots.isEmpty) return;
    await t.runAsync(() async {
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final data = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  for (final lang in ['en', 'es']) {
    for (final width in [320.0, 412.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final (total, minimum) in [(1, 1), (2, 1), (4, 1), (4, 3), (4, 4), (30, 16)]) {
          final name = '${lang}_${width.toInt()}_${scale}_${minimum}of$total';
          testWidgets(name, (t) async {
            await show(t, RecoveryMinimumCard(contacts: _people(total), minimum: minimum, onSave: (_) {}),
                lang: lang, width: width, scale: scale);
            await shot(t, 'card_$name');
            expect(t.takeException(), isNull);
            await t.tap(find.byIcon(Icons.help_outline_rounded));
            await t.pump();
            await t.pump(const Duration(milliseconds: 1900)); // somebody agreed
            await shot(t, 'half_$name');
            for (var i = 0; i < 24; i++) {
              await t.pump(const Duration(milliseconds: 200));
            }
            await shot(t, 'dialog_$name');
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  }

  testWidgets('nothing is sent until SAVE, and the number stays between 1 and all', (t) async {
    final sent = <int>[];
    await show(t, RecoveryMinimumCard(contacts: _people(3), minimum: 1, onSave: sent.add));
    expect(find.text('SAVE'), findsNothing);
    await t.tap(find.byIcon(Icons.remove_rounded));
    await t.pump();
    expect(find.text('1 of 3'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await t.tap(find.byIcon(Icons.add_rounded));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('3 of 3'), findsOneWidget);
    await t.tap(find.byIcon(Icons.remove_rounded));
    await t.pump(const Duration(milliseconds: 300));
    expect(sent, isEmpty);
    await t.tap(find.text('SAVE'));
    expect(sent, [2]);
  });

  testWidgets('a contact added or removed puts back the number of the chain', (t) async {
    await show(t, RecoveryMinimumCard(contacts: _people(3), minimum: 2, onSave: (_) {}));
    await t.tap(find.byIcon(Icons.add_rounded));
    await t.pump();
    expect(find.text('3 of 3'), findsOneWidget);
    await show(t, RecoveryMinimumCard(contacts: _people(2), minimum: 2, onSave: (_) {}));
    expect(find.text('2 of 2'), findsOneWidget);
  });
}
