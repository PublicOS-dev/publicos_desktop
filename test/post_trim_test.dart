import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/feeds/post_card.dart';
import 'package:publicos_desktop/widgets/feeds/post_trim.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_core/publicos_core.dart';

void main() {
  ({String summary, String body, bool trimmed}) cut(String body,
          {String summary = '', int? max = 40}) =>
      trimPostText(summary: summary, body: body, maxChars: max);

  test('never set is the default, 0 is off, a length is kept', () {
    expect(postTrimFrom(null), 440);
    expect(postTrimFrom('0'), 0);
    expect(postTrimFrom('250'), 250);
    expect(postTrimFrom('junk'), 440);
  });

  test('a post that fits, or a trim that is off, stays whole', () {
    expect(cut('x' * 40), (summary: '', body: 'x' * 40, trimmed: false));
    expect(cut('x' * 900, max: 0).trimmed, isFalse);
    expect(cut('x' * 900, max: null).trimmed, isFalse);
  });

  test('cuts between words, over summary and body together', () {
    final a = cut('one two three four five six seven eight nine ten');
    expect(a.body, 'one two three four five six seven eight…');
    expect(a.trimmed, isTrue);
    final b = cut('body words that go on', summary: 's' * 30);
    expect(b.summary, 's' * 30);
    expect(b.body, 'body words…');
    final c = cut('body', summary: 's' * 60);
    expect((c.body, c.trimmed), ('', true));
    // The summary used the whole budget: the body is left out, and it says so.
    final d = cut('body', summary: 's' * 40);
    expect((d.summary, d.body, d.trimmed), ('s' * 40, '', true));
  });

  test('never half a web address, a mention or an emoji', () {
    expect(cut('read this https://publicos.dev/library/posting').body,
        'read this…');
    expect(cut('hello friend @[0x${'a' * 40}] bye').body, 'hello friend…');
    expect(cut('${'x' * 39}\u{1F44B}${'x' * 9}').body, '${'x' * 39}…');
    // One address longer than the budget: whole, never an empty card.
    final url = 'https://publicos.dev/${'a' * 60}';
    expect(cut(url), (summary: '', body: url, trimmed: false));
  });

  for (final (lang, words) in [
    ('en', 'Tap to read more'),
    ('es', 'Toca para leer más'),
  ]) {
    for (final layout in PostLayoutMode.values) {
      testWidgets('the bold line, $lang ${layout.name}', (t) async {
        t.view.physicalSize = const Size(400, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final dir = Platform.environment['TRIM_SHOTS'];
        if (dir != null) {
          await t.runAsync(() async {
            final f = await File('C:/Windows/Fonts/segoeui.ttf').readAsBytes();
            final b = await File('C:/Windows/Fonts/segoeuib.ttf').readAsBytes();
            await (FontLoader('Shot')
                  ..addFont(Future.value(f.buffer.asByteData()))
                  ..addFont(Future.value(b.buffer.asByteData())))
                .load();
          });
        }
        final theme = dir == null
            ? buildDarkTheme()
            : buildDarkTheme().copyWith(
                textTheme:
                    buildDarkTheme().textTheme.apply(fontFamily: 'Shot'));
        Post post(String id, String body) => Post(
              uid: id,
              title: 'Title $id',
              contentText: body,
              createdAt: DateTime(2026, 12, 29),
            );
        final long = 'A long post keeps going with more words. ' * 20;
        final shot = GlobalKey();
        Widget card(Post p, {int? max = kPostTrimMaxChars, bool open = true}) =>
            PostCard(
              post: p,
              theme: theme,
              layoutMode: layout,
              bodyMaxChars: max,
              interactive: open,
            );
        Future<void> show(List<Widget> cards) async {
          await t.pumpWidget(RepaintBoundary(
            key: shot,
            child: MaterialApp(
              locale: Locale(lang),
              theme: theme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SingleChildScrollView(child: Column(children: cards)),
              ),
            ),
          ));
          await t.pump(const Duration(milliseconds: 400));
        }

        await show([card(post('long', long)), card(post('short', 'Fits.'))]);
        expect(find.text(words), findsOneWidget);
        expect(t.widget<Text>(find.text(words)).style!.fontWeight,
            FontWeight.bold);
        if (dir != null) {
          await t.runAsync(() async {
            final o = shot.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
            final d = await (await o.toImage(pixelRatio: 1.5))
                .toByteData(format: ui.ImageByteFormat.png);
            await File('$dir/publicos_desktop_${lang}_${layout.name}.png')
                .writeAsBytes(d!.buffer.asUint8List());
          });
        }

        // Off, and the opened post: whole, no line.
        await show([card(post('long', long), max: 0)]);
        expect(find.text(words), findsNothing);
        await show([card(post('long', long), max: null, open: false)]);
        expect(find.text(words), findsNothing);
      });
    }
  }
}
