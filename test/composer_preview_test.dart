import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/message_input.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/utils/image_utils.dart';
import 'package:publicos_desktop/utils/media_picker.dart';
import 'package:cross_file/cross_file.dart';

void main() {

  for (final (width, count, tile) in [
    (360.0, 2, 167.0),
    (360.0, 3, 332 / 3),
    (360.0, 6, 104.0),
    (900.0, 3, 240.0),
  ]) {
    testWidgets('$count pictures side by side on $width', (t) async {
      t.view.physicalSize = Size(width, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final pngs = <Uint8List>[];
      await t.runAsync(() async {
        for (var n = 0; n < count; n++) {
          final r = ui.PictureRecorder();
          final c = Canvas(r);
          c.drawRect(const Rect.fromLTWH(0, 0, 400, 300),
              Paint()..color = Colors.primaries[n * 3]);
          c.drawCircle(const Offset(200, 150), 80, Paint()..color = Colors.white);
          final i = await r.endRecording().toImage(400, 300);
          pngs.add((await i.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List());
        }
      });
      final key = GlobalKey<MessageInputState>();
      final shot = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: shot,
        child: MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
                alignment: Alignment.bottomCenter, child: MessageInput(key: key)),
          ),
        ),
      ));
      await t.pump();
      key.currentState!.stageGallery([
        for (final b in pngs)
          PickedMedia(
              file: XFile.fromData(b),
              bytes: b,
              filename: 'a.png',
              mimeType: 'image/png',
              isVideo: false),
      ]);
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)));
          await t.pump(const Duration(milliseconds: 200));
        }
      }

      await settle();
      final tiles = find.byWidgetPredicate((w) => w is Image && w.fit == BoxFit.cover);
      expect(t.getSize(tiles.first).width, closeTo(tile, 0.01));
      expect(t.getSize(tiles.first).height, 180);
      final dir = Platform.environment['EDITOR_SHOTS'];
      if (dir != null) {
        await t.runAsync(() async {
          final o = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final d = await (await o.toImage()).toByteData(format: ui.ImageByteFormat.png);
          await File('$dir/desktop_${count}_${width.toInt()}.png')
              .writeAsBytes(d!.buffer.asUint8List());
        });
      }

      // The second one is tapped, turned and put back in its place.
      await t.tap(tiles.at(1));
      await t.pump();
      await settle();
      expect(find.text('2 / $count'), findsOneWidget);
      await t.tap(find.text('Rotate'));
      await t.pump();
      await t.tap(find.byIcon(Icons.arrow_back));
      await t.pump();
      await settle();
      final shown = [
        for (final w in t.widgetList<Image>(tiles)) ((w.image as ResizeImage).imageProvider as MemoryImage).bytes,
      ];
      expect(shown[0], same(pngs[0]));
      expect(shown[1], isNot(same(pngs[1])));
    });
  }

  testWidgets('an edited photo is a JPEG of the same size and colour',
      (t) async {
    await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 320, 200),
          Paint()..color = const Color(0xFFFF0000));
      final out = await ImageUtils.encodeEdited(
          await r.endRecording().toImage(320, 200),
          lossless: false);
      expect(out.mimeType, 'image/jpeg');
      expect(out.bytes.sublist(0, 2), [0xFF, 0xD8]);
      final image = (await (await ui.instantiateImageCodec(out.bytes))
              .getNextFrame())
          .image;
      expect((image.width, image.height), (320, 200));
      final px = (await image.toByteData())!;
      expect(px.getUint8(0), greaterThan(240));
      expect(px.getUint8(1), lessThan(15));
      expect(px.getUint8(2), lessThan(15));
    });
  });
}
