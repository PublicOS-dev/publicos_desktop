import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:publicos_desktop/widgets/natural_ratio_media.dart';
import 'package:publicos_desktop/widgets/tappable_image.dart';

/// A picture in a bubble, once decoded, is in the first frame at its own size,
/// and the same picture in a new object does not take it away.
void main() {
  testWidgets('a decoded picture never leaves the screen', (t) async {
    late Uint8List png;
    await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 3000, 4000), Paint()..color = Colors.teal);
      final i = await r.endRecording().toImage(3000, 4000);
      png = (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      (await TilePicture.decode(png))!.dispose();
    });
    expect(TilePicture.shapeOf(png)!.ratio, closeTo(0.75, 0.001));

    Widget tile(Uint8List bytes) => MaterialApp(
          theme: ThemeData.dark(),
          home: Align(child: NaturalRatioMedia(imageBytes: bytes, heroTag: 'x', width: 300, maxHeight: 300)),
        );
    void drawn() {
      final raw = t.widget<RawImage>(find.byType(RawImage));
      expect(raw.image, isNotNull);
      expect(raw.image!.height, 1440); // no larger than a tile shows
      expect(t.getSize(find.byType(RawImage)), const Size(225, 300));
    }

    await t.pumpWidget(tile(png));
    drawn();
    // the image cache is full of others, and the list is loaded again
    PaintingBinding.instance.imageCache.clear();
    await t.pumpWidget(tile(Uint8List.fromList(png)));
    drawn();
    await t.pump(const Duration(milliseconds: 16));
    drawn();
  });
}
