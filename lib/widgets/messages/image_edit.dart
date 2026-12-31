import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:publicos_desktop/utils/image_utils.dart';

/// What the user did to a staged picture before sending it. Nothing here
/// touches the picture: the marks are kept beside the original, so an edited
/// picture can be opened again and every mark still moves or goes away.
///
/// All positions are pixels of the picture as [decodeForEdit] gives it,
/// before any turn. The same decode is used on screen and for the sent file,
/// so what is seen is what is sent.
class ImageEdit {
  /// Quarter turns clockwise, 0 to 3.
  final int turns;

  /// The part that is kept. Null = all of it.
  final Rect? crop;
  final List<ImageStroke> strokes;
  final List<ImageTextBox> texts;

  const ImageEdit({
    this.turns = 0,
    this.crop,
    this.strokes = const [],
    this.texts = const [],
  });

  bool get isEmpty =>
      turns == 0 && crop == null && strokes.isEmpty && texts.isEmpty;

  ImageEdit withTurns(int t) =>
      ImageEdit(turns: t % 4, crop: crop, strokes: strokes, texts: texts);
  ImageEdit withCrop(Rect? c) =>
      ImageEdit(turns: turns, crop: c, strokes: strokes, texts: texts);
  ImageEdit withStroke(ImageStroke s) => ImageEdit(
      turns: turns, crop: crop, strokes: [...strokes, s], texts: texts);
  ImageEdit withTexts(List<ImageTextBox> t) =>
      ImageEdit(turns: turns, crop: crop, strokes: strokes, texts: t);
  ImageEdit withText(int i, ImageTextBox t) =>
      withTexts([...texts]..[i] = t);
}

class ImageStroke {
  final List<Offset> points;
  final Color color;
  final double width;
  const ImageStroke(this.points, this.color, this.width);

  void paint(Canvas canvas) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (points.length == 1) {
      canvas.drawCircle(points.first, width / 2, Paint()..color = color);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final mid = (points[i] + points[i + 1]) / 2;
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
  }
}

class ImageTextBox {
  static const double fontSize = 28;
  static const double maxWidth = 280;
  static const EdgeInsets padding =
      EdgeInsets.symmetric(horizontal: 10, vertical: 6);

  final String text;
  final Offset center;

  /// Picture pixels per unit of [fontSize].
  final double scale;

  /// Radians, in the picture before any turn.
  final double angle;
  final Color color;

  /// On a plate of [color], with the letters in black or white.
  final bool plate;

  const ImageTextBox({
    required this.text,
    required this.center,
    required this.scale,
    this.angle = 0,
    required this.color,
    this.plate = false,
  });

  ImageTextBox copyWith({
    String? text,
    Offset? center,
    double? scale,
    double? angle,
    Color? color,
    bool? plate,
  }) =>
      ImageTextBox(
        text: text ?? this.text,
        center: center ?? this.center,
        scale: scale ?? this.scale,
        angle: angle ?? this.angle,
        color: color ?? this.color,
        plate: plate ?? this.plate,
      );

  static TextStyle styleFor(Color color, bool plate) => TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontSize: fontSize,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: !plate
            ? color
            // The styling guide's rule for letters on a colour someone picked.
            : color.computeLuminance() < 0.179
                ? const Color(0xFFFFFFFF)
                : const Color(0xFF000000),
        shadows: plate
            ? null
            : const [Shadow(color: Color(0x99000000), blurRadius: 4)],
      );

  TextPainter _layout() => TextPainter(
        text: TextSpan(text: text, style: styleFor(color, plate)),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);

  /// The box around the letters, before [scale].
  Size get size {
    final p = _layout();
    final s = padding.inflateSize(p.size);
    p.dispose();
    return s;
  }

  /// A corner of the box in the picture; [corner] is (-1,-1) for the top left,
  /// (1,1) for the bottom right.
  Offset cornerAt(Offset corner) {
    final s = size;
    return center +
        rotateOffset(
            Offset(corner.dx * s.width / 2, corner.dy * s.height / 2) * scale,
            angle);
  }

  bool contains(Offset p, {double slack = 0}) {
    final s = size;
    final d = rotateOffset(p - center, -angle);
    return d.dx.abs() <= s.width / 2 * scale + slack &&
        d.dy.abs() <= s.height / 2 * scale + slack;
  }

  void paint(Canvas canvas) {
    final p = _layout();
    final box = padding.inflateSize(p.size);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.scale(scale);
    if (plate) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset.zero, width: box.width, height: box.height),
            const Radius.circular(8)),
        Paint()..color = color,
      );
    }
    p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
    canvas.restore();
    p.dispose();
  }
}

Offset rotateOffset(Offset o, double a) {
  final c = math.cos(a), s = math.sin(a);
  return Offset(o.dx * c - o.dy * s, o.dx * s + o.dy * c);
}

/// Where the picture lies in a box: [visible] of it, turned, as large as fits,
/// in the middle.
class ImageEditView {
  final Rect visible;
  final int turns;
  final Size box;

  /// How much closer than the fit the user looks, and how far they moved it.
  final double zoom;
  final Offset pan;

  /// Screen pixels per picture pixel: when it just fits, and now.
  late final double fit;
  late final double scale;

  ImageEditView({
    required this.visible,
    required this.turns,
    required this.box,
    this.zoom = 1,
    this.pan = Offset.zero,
  }) {
    final w = turns.isOdd ? visible.height : visible.width;
    final h = turns.isOdd ? visible.width : visible.height;
    fit = math.min(box.width / w, box.height / h);
    scale = fit * zoom;
  }

  Offset get _middle => box.center(Offset.zero) + pan;

  double get _angle => turns * math.pi / 2;

  Offset toScreen(Offset p) =>
      _middle + rotateOffset(p - visible.center, _angle) * scale;
  Offset toImage(Offset p) =>
      visible.center +
      rotateOffset((p - _middle) / scale, -_angle);
  Rect rectToScreen(Rect r) =>
      Rect.fromPoints(toScreen(r.topLeft), toScreen(r.bottomRight));
  Rect rectToImage(Rect r) =>
      Rect.fromPoints(toImage(r.topLeft), toImage(r.bottomRight));

  void apply(Canvas canvas) {
    final c = _middle;
    canvas.translate(c.dx, c.dy);
    canvas.scale(scale);
    canvas.rotate(_angle);
    canvas.translate(-visible.center.dx, -visible.center.dy);
  }
}

/// The picture with its marks, in [view]. Used by the editor and for the file.
void paintImageEdit(
    Canvas canvas, ui.Image image, ImageEdit edit, ImageEditView view) {
  canvas.save();
  canvas.clipRect(view.rectToScreen(view.visible));
  view.apply(canvas);
  canvas.drawImage(
      image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
  for (final s in edit.strokes) {
    s.paint(canvas);
  }
  for (final t in edit.texts) {
    t.paint(canvas);
  }
  canvas.restore();
}

/// Longest side of an edited picture. Phone photos (4032) pass whole; past
/// this a phone's graphics chip may refuse the picture.
const int kMaxEditSide = 4096;

/// The picture's pixels, or null when it can't be edited: it moves (GIF,
/// animated WebP: an edit would leave one frame) or this device can't read it.
Future<ui.Image?> decodeForEdit(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final long = math.max(w, h);
        if (long <= kMaxEditSide) return const ui.TargetImageSize();
        return w >= h
            ? const ui.TargetImageSize(width: kMaxEditSide)
            : const ui.TargetImageSize(height: kMaxEditSide);
      },
    );
    try {
      if (codec.frameCount > 1) return null;
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}

/// The file to send: [original] with [edit] drawn into it. Null when the
/// picture can't be read.
Future<CompressedImage?> renderImageEdit(
    Uint8List original, String mimeType, ImageEdit edit) async {
  final image = await decodeForEdit(original);
  if (image == null) return null;
  final full = Rect.fromLTWH(
      0, 0, image.width.toDouble(), image.height.toDouble());
  final visible = edit.crop ?? full;
  final w = math.max(1, visible.width.round());
  final h = math.max(1, visible.height.round());
  final out = edit.turns.isOdd ? (h, w) : (w, h);
  final recorder = ui.PictureRecorder();
  paintImageEdit(
    Canvas(recorder),
    image,
    edit,
    ImageEditView(
        visible: visible,
        turns: edit.turns,
        box: Size(out.$1.toDouble(), out.$2.toDouble())),
  );
  final picture = recorder.endRecording();
  ui.Image? result;
  try {
    result = await picture.toImage(out.$1, out.$2);
    return await ImageUtils.encodeEdited(result,
        lossless: mimeType != 'image/jpeg' && mimeType != 'image/heic');
  } finally {
    result?.dispose();
    picture.dispose();
    image.dispose();
  }
}
