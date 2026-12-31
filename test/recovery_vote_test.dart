import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/recovery_vote.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An open recovery vote: who agreed, my answer, and what the chain said, at
/// large text on narrow phones, in both languages.
/// `--dart-define=SHOTS=<folder>` also saves a picture of each.
const _shots = String.fromEnvironment('SHOTS');

EthereumAddress _a(int i) => EthereumAddress.fromHex('0x${(0xa1 + i * 7919).toRadixString(16).padLeft(40, '0')}');
Contact _person(EthereumAddress a) => Contact(
      displayName: [for (var i = 0; i < 40; i++) i].map((i) => _a(i) == a
          ? ['ana', 'beto', 'carla', 'dario', 'elena', 'fer'][i % 6] + (i < 6 ? '' : '$i')
          : '').join(),
      publicosAddress: a,
      records: [],
    );
final _ana = _a(0), _phone = _a(500), _otherPhone = _a(501);

/// ana is being recovered; her contacts are 1..total, and I am the last one.
RecoveryStatus _status(int total, int minimum, {int yes = 1, int no = 0, Set<int>? iSaid, bool names = true}) {
  final voters = {
    for (var i = 1; i <= yes; i++) _a(i).eip55With0x.toLowerCase(): true,
    for (var i = yes + 1; i <= yes + no; i++) _a(i).eip55With0x.toLowerCase(): false,
  };
  return RecoveryStatus(
    account: _ana,
    contacts: [for (var i = 1; i <= total; i++) _a(i)],
    minimum: minimum,
    vote: RecoveryVote(
      newSession: _phone,
      startedBy: _a(1),
      endsAt: DateTime.now().add(const Duration(hours: 9, minutes: 41)),
      minimum: minimum,
      yes: yes,
      no: no,
      voters: names ? voters : null,
    ),
  );
}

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

  final sent = <bool>[];
  setUp(sent.clear);
  Widget panel(RecoveryStatus status, int me,
          {RecoveryVoteResult result = const RecoveryVoteResult(RecoveryVoteOutcome.counted),
          EthereumAddress? scanned,
          Future<RecoveryStatus> Function()? read,
          ValueChanged<RecoveryVoteOutcome>? onEnded}) =>
      RecoveryVotePanel(
        status: status,
        name: 'ana',
        me: _a(me),
        scannedKey: scanned,
        onEnded: onEnded,
        person: (a) async => _person(a),
        read: read ?? () async => throw Exception('offline'),
        vote: (yes) async {
          sent.add(yes);
          return result;
        },
      );
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  for (final lang in ['en', 'es']) {
    for (final width in [320.0, 412.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final (name, status, me, scanned) in [
          ('ask', _status(4, 3), 4, null),
          ('agreed', _status(4, 3, yes: 2), 2, null),
          ('rejected', _status(4, 2, no: 1), 2, null),
          ('other_phone', _status(3, 2), 3, _otherPhone),
          ('no_names', _status(4, 3, yes: 2, no: 1, names: false), 4, null),
          ('thirty', _status(30, 16, yes: 9, no: 3), 30, null),
        ]) {
          final id = '${name}_${lang}_${width.toInt()}_$scale';
          testWidgets(id, (t) async {
            await show(t, panel(status, me, scanned: scanned), lang: lang, width: width, scale: scale);
            await settle(t);
            await shot(t, id);
            expect(t.takeException(), isNull);
          });
        }
        testWidgets('row ${lang}_${width.toInt()}_$scale', (t) async {
          await show(t, OpenRecoveryRow(status: _status(4, 3), contact: _person(_ana), me: _a(4), onTap: () {}),
              lang: lang, width: width, scale: scale);
          await settle(t);
          await shot(t, 'row_${lang}_${width.toInt()}_$scale');
          expect(t.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('my yes shows as counted even when the next read is older or fails', (t) async {
    await show(t, panel(_status(4, 3), 4, read: () async => _status(4, 3)));
    await settle(t);
    await t.tap(find.text('APPROVE'));
    await settle(t);
    expect(sent, [true]);
    expect(find.text('2 of 3 agreed'), findsOneWidget);
    expect(find.textContaining('One more is needed'), findsOneWidget);
    expect(find.text('Agreed: beto, you'), findsOneWidget);
    expect(find.text('APPROVE'), findsNothing);
    await shot(t, 'after_yes');
  });

  testWidgets('the last yes says the account is recovered', (t) async {
    final ended = <RecoveryVoteOutcome>[];
    await show(t, panel(_status(4, 2), 4,
        result: const RecoveryVoteResult(RecoveryVoteOutcome.recovered), onEnded: ended.add));
    await settle(t);
    await t.tap(find.text('APPROVE'));
    await settle(t);
    expect(find.textContaining("ana's account is recovered"), findsOneWidget);
    expect(find.text('2 of 2 agreed'), findsOneWidget);
    expect(find.text('REJECT'), findsNothing);
    expect(ended, [RecoveryVoteOutcome.recovered]);
    await shot(t, 'after_recovered');
  });

  testWidgets('a refused vote is not counted, says why, and can be tried again', (t) async {
    await show(t, panel(_status(4, 3), 4,
        result: const RecoveryVoteResult(RecoveryVoteOutcome.refused,
            'RecoveryModule: Recovery contact has already voted in this vote')));
    await settle(t);
    await t.tap(find.text('APPROVE'));
    await settle(t);
    expect(find.text('1 of 3 agreed'), findsOneWidget);
    expect(find.text("You've already voted on this."), findsOneWidget);
    expect(find.text('APPROVE'), findsOneWidget);
  });

  testWidgets('no answer in time is not called a vote', (t) async {
    await show(t, panel(_status(4, 3), 4, result: const RecoveryVoteResult(RecoveryVoteOutcome.unconfirmed)));
    await settle(t);
    await t.tap(find.text('APPROVE'));
    await settle(t);
    expect(find.text('1 of 3 agreed'), findsOneWidget);
    expect(find.textContaining("don't know if your vote went in"), findsOneWidget);
  });

  testWidgets('a vote for another phone than the one I scanned only takes a no', (t) async {
    final ended = <RecoveryVoteOutcome>[];
    await show(t, panel(_status(3, 2, no: 1), 3,
        scanned: _otherPhone, result: const RecoveryVoteResult(RecoveryVoteOutcome.stopped), onEnded: ended.add));
    await settle(t);
    expect(find.text('APPROVE'), findsNothing);
    expect(find.textContaining('another phone'), findsOneWidget);
    await t.tap(find.text('REJECT'));
    await settle(t);
    expect(sent, [false]);
    expect(ended, [RecoveryVoteOutcome.stopped]);
    expect(find.textContaining('The vote was stopped'), findsOneWidget);
  });
}
