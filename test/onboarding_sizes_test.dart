import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/onboarding/friend_search.dart';
import 'package:publicos_desktop/widgets/onboarding/registry_book.dart';
import 'package:publicos_desktop/widgets/onboarding/rules_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/ssp_inside.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_view.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_core/publicos_core.dart';

/// Every page of the welcome tour on every shape of screen, in both languages,
/// as a citizen and as a private account: nothing overflows and nothing needs
/// scrolling. `--dart-define=SHOTS=<folder>` also saves a picture of each.
const _shots = String.fromEnvironment('SHOTS');

const _screens = {
  'se1': (Size(320, 568), EdgeInsets.only(top: 20)),
  'small': (Size(360, 640), EdgeInsets.only(top: 24)),
  'se3': (Size(375, 667), EdgeInsets.only(top: 20)),
  'android': (Size(360, 740), EdgeInsets.only(top: 28, bottom: 24)),
  'iphone': (Size(390, 844), EdgeInsets.only(top: 47, bottom: 34)),
  'pixel': (Size(412, 915), EdgeInsets.only(top: 48, bottom: 24)),
  'max': (Size(440, 956), EdgeInsets.only(top: 62, bottom: 34)),
  'fold': (Size(673, 841), EdgeInsets.only(top: 32, bottom: 24)),
  'tablet': (Size(800, 1280), EdgeInsets.only(top: 24, bottom: 24)),
  'desktop': (Size(1280, 720), EdgeInsets.zero),
  'desktop_full': (Size(1920, 1010), EdgeInsets.zero),
};

const _bsps = [
  TourHost('publicos', by: 'jmsl', region: 'US'),
  TourHost('publicos-de', by: 'jmsl', region: 'DE'),
  TourHost('a-server-with-a-very-long-name',
      by: 'someone with a long name', region: 'MX'),
];

/// As long as our own servers' rules are.
final _rules = SspRules(
  version: 3,
  effectiveFrom: '2026-12-27',
  rules: {
    'en': [
      'This server is run by its operator as a community service.\n',
      for (var i = 1; i < 10; i++)
        '$i. Behave, and respect other people. Anything in a public channel is public: anyone can read it, copy it and keep it.',
    ].join('\n'),
    'es': [
      'Este servidor lo opera su operador como un servicio a la comunidad.\n',
      for (var i = 1; i < 10; i++)
        '$i. Pórtate bien y respeta a los demás. Lo que está en un canal público es público: cualquiera puede leerlo, copiarlo y guardarlo.',
    ].join('\n'),
  },
  privacy: const {
    'en': 'What this server keeps: what you publish, until you delete it.',
    'es': 'Lo que guarda este servidor: lo que publicas, hasta que lo borras.',
  },
);

class _Tour extends StatefulWidget {
  final bool citizen;
  final String name;
  final TextScaler scaler;
  const _Tour({
    super.key,
    required this.citizen,
    this.name = 'luna',
    this.scaler = TextScaler.noScaling,
  });
  @override
  State<_Tour> createState() => _TourState();
}

class _TourState extends State<_Tour> {
  TourStep step = TourStep.what;
  bool busy = false, failed = false, subscribed = false, claim = false;
  bool own = false, before = false;
  TourHost bsp = _bsps.first, ssp = _bsps.last;
  String? needs, mine;
  int pressed = 0, deposits = 0, backs = 0;
  bool wallet = false, read = false;
  TourRules? rules;
  int retries = 0;

  void set(VoidCallback f) => setState(f);

  @override
  Widget build(BuildContext context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: widget.scaler),
        child: TourSelf(
          name: widget.name,
          child: TourView(
            step: step,
            citizen: widget.citizen,
            busy: busy,
            failed: failed,
            bsps: _bsps,
            ourBsp: 'publicos-de',
            myBsp: mine,
            bsp: bsp,
            ssp: ssp,
            subscribed: subscribed,
            subscribedBefore: before,
            price: '0.6 OX',
            needs: needs,
            onDeposit: wallet ? () => deposits++ : null,
            kit: own ? null : const {},
            domainUntil: '12 ene 2027',
            rules: rules,
            rulesRead: read,
            onRulesRead: () => setState(() => read = true),
            onRulesRetry: () => retries++,
            find: (q, _) async => q == 'ada'
                ? const TourFound('ada', hosts: [
                    TourHost('garagelab', region: 'US', door: TourDoor.full),
                    TourHost('garagelab-2', region: 'US'),
                  ])
                : null,
            onBsp: (h) => setState(() => bsp = h),
            onSsp: (h) => setState(() => ssp = h),
            onNext: () => pressed++,
            onBack: () => backs++,
            onSkip: failed ? () {} : null,
            onClaim: claim ? () {} : null,
          ),
        ),
      );
}

Future<void> _run(WidgetTester t, int ms) async {
  for (var i = 0; i < ms; i += 100) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<_TourState> _open(
  WidgetTester t,
  String lang,
  Size size,
  EdgeInsets safe, {
  required bool citizen,
  String name = 'luna',
  double text = 1,
}) async {
  t.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2
    ..padding = FakeViewPadding(top: safe.top * 2, bottom: safe.bottom * 2)
    ..viewPadding = FakeViewPadding(top: safe.top * 2, bottom: safe.bottom * 2);
  addTearDown(t.view.reset);
  final key = GlobalKey<_TourState>();
  await t.pumpWidget(RepaintBoundary(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        extensions: const [GlassTokens.dark],
        textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'SpaceGrotesk'),
      ),
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: _Tour(
        key: key,
        citizen: citizen,
        name: name,
        scaler: TextScaler.linear(text),
      ),
    ),
  ));
  await _run(t, 300);
  return key.currentState!;
}

/// How far the page on screen scrolls, and how much it was shrunk.
(double, double) _fit(WidgetTester t) {
  final page = find.byType(TourFit).last;
  final view = find.ancestor(of: page, matching: find.byType(Scrollable)).first;
  return (
    t.state<ScrollableState>(view).position.maxScrollExtent,
    t.renderObject<RenderTourFit>(page).scale,
  );
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_shots.isEmpty) return;
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).first);
    final png = await (await b.toImage(pixelRatio: 1))
        .toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    final f = FontLoader('SpaceGrotesk');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      f.addFont(rootBundle.load('assets/fonts/SpaceGrotesk-$w.ttf'));
    }
    final i = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([f.load(), i.load()]);
  });

  for (final MapEntry(key: screen, value: (size, safe)) in _screens.entries) {
    for (final lang in ['en', 'es']) {
      final citizen = (screen.length + lang.codeUnitAt(1)).isEven;
      for (final c in screen == 'se1' || screen == 'iphone'
          ? [true, false]
          : [citizen]) {
        testWidgets('fits: $screen $lang ${c ? 'citizen' : 'private'}',
            (t) async {
          final s = await _open(t, lang, size, safe, citizen: c);
          Future<void> at(String name, VoidCallback set, int ms) async {
            s.set(set);
            await _run(t, ms);
            expect(t.takeException(), isNull, reason: name);
            final (scroll, scale) = _fit(t);
            await _shot(t, '${screen}_${lang}_${c ? 'c' : 'p'}_$name');
            // The smallest phone may scroll a little under a failure's text.
            final room = screen == 'se1' && name.endsWith('failed') ? 60 : 1;
            expect(scroll, lessThan(room), reason: '$name scrolls, at $scale');
          }

          await at('01_what', () {}, 600);
          final title = t.renderObject<RenderParagraph>(find
              .descendant(
                  of: find.text('PublicOS'), matching: find.byType(RichText))
              .first);
          expect(title.textSize.width, lessThanOrEqualTo(title.size.width));
          expect(title.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(title.size.width),
              reason: 'the title is cut');
          await at('02_registry', () => s.step = TourStep.registry, 3000);
          await at('03_lives', () => s.step = TourStep.lives, 2500);
          final w = await AppLocalizations.delegate.load(Locale(lang));
          expect(find.text(w.tourConnect), findsOneWidget);
          await at('03_lives_mine', () => s.mine = 'publicos-de', 900);
          expect(find.text(w.tourConnect), findsNothing);
          expect(find.byType(TextField).hitTestable(), findsNothing);
          expect(find.byIcon(Icons.chevron_right_rounded).hitTestable(),
              findsNothing);
          expect(s.bsp.slug, 'publicos-de');
          s.set(() => s.mine = null);
          await at('03_lives_busy', () => s.busy = true, 900);
          await at('03_lives_failed', () {
            s.busy = false;
            s.failed = true;
          }, 900);
          await at('04_connected', () {
            s.failed = false;
            s.step = TourStep.connected;
          }, 1800);
          await at('05_place_in', () => s.step = TourStep.place, 4200);
          await at('05_place_all', () {}, 9500);
          await at('06_messages', () => s.step = TourStep.messages, 4500);
          await at('07_run', () => s.step = TourStep.run, 4500);
          expect(find.text(w.tourJoinOne), findsOneWidget);
          await at('07_run_mine', () => s.before = s.subscribed = true, 600);
          expect(find.text(w.tourJoinOne), findsNothing);
          await at('08_mine', () {
            s.step = TourStep.subscribe;
            s.subscribed = true;
          }, 5200);
          expect(
              find.descendant(
                  of: find.byType(SspInside),
                  matching: find.byIcon(placeIcons.last)),
              findsOneWidget);
          expect(find.byType(TextField).hitTestable(), findsNothing);
          s.set(() => s.before = s.subscribed = false);
          await at('08_subscribe', () => s.step = TourStep.subscribe, 1600);
          await at('08_subscribing', () => s.busy = true, 1800);
          await at('08_subscribed', () {
            s.busy = false;
            s.subscribed = true;
            if (!c) s.needs = '0.85 OX';
          }, 4200);
          if (!c) {
            await at('08_deposit', () => s.wallet = true, 1200);
            final l = await AppLocalizations.delegate.load(Locale(lang));
            await t.tap(find.text(l.tourDepositGo));
            expect(s.deposits, 1);
          }
          await at('09_profile', () => s.step = TourStep.profile, 3400);
          await at('10_around', () => s.step = TourStep.around, 2600);
          await at('11_honest', () => s.step = TourStep.honest, 5200);
          if (!c) {
            await at('12_domain', () => s.step = TourStep.domain, 1200);
          }
          s.set(() => s.step = TourStep.gift);
          await _run(t, 1200);
          expect(t.takeException(), isNull, reason: 'gift');
          await _shot(t, '${screen}_${lang}_${c ? 'c' : 'p'}_13_gift');
        });
      }
    }
  }

  // Large system letters may make a page scroll, but never overflow.
  for (final screen in ['se1', 'iphone']) {
    testWidgets('large letters and a long name: $screen', (t) async {
      final (size, safe) = _screens[screen]!;
      final s = await _open(t, 'es', size, safe,
          citizen: false, name: 'a name that is far too long', text: 1.5);
      for (final step in TourStep.values) {
        s.set(() {
          s.step = step;
          s.claim = true;
          s.subscribed = step.index > TourStep.subscribe.index;
        });
        await _run(t, 4000);
        expect(t.takeException(), isNull, reason: step.name);
        if (step == TourStep.registry) {
          for (final p in t.renderObjectList<RenderParagraph>(find.descendant(
              of: find.byType(RegistryBook),
              matching: find.byType(RichText)))) {
            if (p.overflow != TextOverflow.fade) continue;
            expect(p.textSize.height, lessThanOrEqualTo(p.size.height),
                reason: 'a line of the registry fades at its foot');
          }
        }
        await _shot(t, 'large_${screen}_${step.index}_${step.name}');
      }
    });
  }

  testWidgets('back: the arrow and a swipe, on every page', (t) async {
    final (size, safe) = _screens['iphone']!;
    final s = await _open(t, 'en', size, safe, citizen: true);
    // Android's own strip at the edges: a swipe from there is the system's.
    t.view.systemGestureInsets = const FakeViewPadding(left: 48, right: 48);
    for (final step in TourStep.values) {
      s.set(() {
        s.step = step;
        s.backs = 0;
      });
      await _run(t, 1500);
      await t.tap(find.byIcon(Icons.arrow_back_rounded).hitTestable());
      expect(s.backs, 1, reason: '${step.name}: the arrow');
      // On the BSP page the search field is at 640, and a field keeps its drags.
      final y = step == TourStep.lives ? 500.0 : 640.0;
      await t.dragFrom(Offset(120, y), const Offset(160, 0));
      expect(s.backs, 2, reason: '${step.name}: a swipe');
      await t.dragFrom(Offset(300, y), const Offset(-160, 0));
      await t.dragFrom(Offset(120, y), const Offset(40, 0));
      await t.dragFrom(Offset(5, y), const Offset(200, 0));
      expect(s.backs, 2, reason: '${step.name}: not a swipe back');
      await _run(t, 300);
    }
    // Rolling the line of BSPs is not going back.
    s.set(() {
      s.step = TourStep.lives;
      s.backs = 0;
    });
    await _run(t, 3000);
    await t.drag(find.byType(PageView), const Offset(150, 0));
    await _run(t, 600);
    expect(s.backs, 0);
  });

  for (final screen in ['se1', 'iphone']) {
    testWidgets('the whole tour backwards: $screen', (t) async {
      final (size, safe) = _screens[screen]!;
      final s = await _open(t, 'es', size, safe, citizen: true);
      s.set(() {
        s.mine = 'publicos-de';
        s.subscribed = true;
      });
      for (final step in TourStep.values.reversed) {
        s.set(() => s.step = step);
        await _run(t, 4500);
        expect(t.takeException(), isNull, reason: step.name);
        if (step != TourStep.gift && step != TourStep.rules) {
          expect(_fit(t).$1, lessThan(1), reason: '${step.name} scrolls');
        }
        await _shot(t, 'back_${screen}_${step.index}_${step.name}');
      }
    });
  }

  for (final screen in ['se1', 'iphone', 'desktop_full']) {
    for (final lang in ['en', 'es']) {
      testWidgets('the rules are read before they are accepted: $screen $lang',
          (t) async {
        final (size, safe) = _screens[screen]!;
        final s = await _open(t, lang, size, safe, citizen: false);
        final l = await AppLocalizations.delegate.load(Locale(lang));
        s.set(() => s.step = TourStep.subscribe);
        await _run(t, 1500);
        s.set(() => s.step = TourStep.rules);
        await _run(t, 1200);
        await t.tap(find.text(l.tourRulesLoading));
        expect(s.pressed, 0);
        s.set(
            () => s.rules = (rules: _rules, status: SspRulesStatus.published));
        await _run(t, 1200);
        expect(t.takeException(), isNull);
        await _shot(t, 'rules_${screen}_${lang}_1');
        await t.tap(find.text(l.tourRulesRead));
        expect(s.pressed, 0, reason: 'accepted without reading');
        await t.drag(
            find.byType(SingleChildScrollView), const Offset(0, -4000));
        await _run(t, 800);
        await _shot(t, 'rules_${screen}_${lang}_2');
        await t.tap(find.text(l.tourRulesJoin));
        expect(s.pressed, 1);
        s.set(() {
          s.read = false;
          s.rules = (rules: null, status: SspRulesStatus.unreachable);
        });
        await _run(t, 1200);
        expect(t.takeException(), isNull);
        await _shot(t, 'rules_${screen}_${lang}_3');
        await t.tap(find.text(l.operatorAgreementRetry));
        expect(s.retries, 1);
        await t.tap(find.text(l.tourRulesAnyway));
        expect(s.pressed, 2);
      });
    }
  }

  testWidgets('a friend is found while the keyboard is up', (t) async {
    final (size, safe) = _screens['small']!;
    final s = await _open(t, 'es', size, safe, citizen: true);
    s.set(() => s.step = TourStep.subscribe);
    await _run(t, 1500);
    final (_, before) = _fit(t);
    await t.showKeyboard(find.byType(TextField));
    t.view.viewInsets = const FakeViewPadding(bottom: 280 * 2);
    await t.enterText(find.byType(TextField), 'ada');
    await _run(t, 2200);
    expect(t.takeException(), isNull);
    expect(_fit(t).$2, before, reason: 'the page changed size');
    await _shot(t, 'keyboard_found');
    // The full one can't be picked; the other can.
    await t.ensureVisible(find.text('garagelab-2'));
    await _run(t, 300);
    await t.tap(find.text('garagelab'), warnIfMissed: false);
    expect(s.ssp.slug, isNot('garagelab'));
    await t.tap(find.text('garagelab-2'));
    t.view.viewInsets = FakeViewPadding.zero;
    await _run(t, 1500);
    expect(s.ssp.slug, 'garagelab-2');
    expect(t.takeException(), isNull);
    await _shot(t, 'keyboard_picked');
  });

  testWidgets('the button takes the press where it is drawn', (t) async {
    final (size, safe) = _screens['se1']!;
    final s = await _open(t, 'en', size, safe, citizen: true);
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    await t.tap(find.text(l.tourGo));
    expect(s.pressed, 1);
    // One of the examples, on a page that was shrunk to fit.
    s.set(() => s.step = TourStep.run);
    await _run(t, 4000);
    expect(_fit(t).$2, lessThan(1));
    await t.tap(find.text(l.tourWay2));
    await _run(t, 900);
    expect(find.text(l.tourWayText2.replaceAll('**', ''), findRichText: true),
        findsOneWidget);
  });
}
