import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/widgets/current_background.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/registry_book.dart';
import 'package:publicos_desktop/widgets/onboarding/ssp_inside.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// Your content, and the camera pulls back twice: your space, the SSP it is in
/// (the tiles of [SspInside], in the same places), and all the SSPs, which look
/// each other up in the registry and then talk.
/// Subscribing is the way back in. White here; it turns green when it is yours.
class PlaceScene extends StatefulWidget {
  final bool citizen;
  const PlaceScene({super.key, required this.citizen});

  /// Where its picture was last seen on the page.
  static double? top;

  /// The network it ends with; yours is the first. Messages goes on from here.
  static const block = Size(138, 44);
  static const blocks = [
    Offset(94, 158),
    Offset(0, 84),
    Offset(188, 84),
    Offset(0, 232),
    Offset(188, 232),
  ];
  static const roads = [
    (0, 1),
    (2, 0),
    (0, 3),
    (4, 0),
    (1, 2),
    (3, 4),
    (1, 3),
    (4, 2)
  ];
  static final faces = [
    [TourFace.you, for (final i in stay) SspInside.neighbours('k1')[i]],
    ['k21', 'k41', 'k11', 'k31'],
    ['k16', 'k26', 'k6', 'k36'],
    ['k31', 'k6', 'k36', 'k11'],
    ['k11', 'k21', 'k26', 'k41'],
  ];

  /// The neighbours still seen once your SSP is a block.
  static const stay = [0, 4, 8];

  /// The block of the friend you write to, 'k16'.
  static const friendAt = 2;
  @override
  State<PlaceScene> createState() => _PlaceSceneState();
}

class _PlaceSceneState extends State<PlaceScene> with TickerProviderStateMixin {
  static const _seconds = 12.4;
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_seconds * 1000).round()),
  )..forward();
  late final _talk = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 10500))
    ..repeat();

  final _seen = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PlaceScene.top = topOf(_seen, context);
    });
  }

  static const _stage = Size(326, 280);

  /// Where the inside of the SSP sits in its card.
  static const _in = Offset(16, 46);
  static const _near = Rect.fromLTWH(0, 14, 326, 252);
  static const _block = PlaceScene.block, _blocks = PlaceScene.blocks;
  static final _faces = PlaceScene.faces;

  @override
  void dispose() {
    _c.dispose();
    _talk.dispose();
    super.dispose();
  }

  double _t(double from, double to, [Curve c = Curves.easeInOutCubic]) =>
      c.transform(((_c.value * _seconds - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final w = context.l10n;
    Widget line(String s, double from) => Opacity(
          opacity: _t(from, from + .6),
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SizedBox(width: double.infinity, child: TourBody(s)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            child: SizedBox.fromSize(
              key: _seen,
              size: _stage,
              child: AnimatedBuilder(
                animation: Listenable.merge([_c, _talk]),
                builder: (_, __) => _picture(GlassTokens.of(context), w),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Every line has its room from the start; each comes with its picture.
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Column(
              children: [
                line(w.tourPlace, 0),
                line(w.tourPlaceSsp, 4.3),
                line(widget.citizen ? w.tourPlaceCitizen : w.tourPlacePrivate,
                    5.4),
                line(w.tourPlaceTalk, 9.4),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _picture(GlassTokens t, AppLocalizations w) {
    final back = _t(4, 5.3), fold = _t(6.9, 8);
    // First pull back: everything keeps its place around your space.
    const yours0 = SspInside.yours;
    final yours = Rect.lerp(_near, yours0.shift(_in), back)!;
    final zoom = yours.width / yours0.width;
    Rect far(Rect inside) => Rect.fromCenter(
          center: yours.center + (inside.center - yours0.center) * zoom,
          width: inside.width * zoom,
          height: inside.height * zoom,
        );
    // Second: the whole card folds into its block.
    final card = Rect.lerp(Offset.zero & _stage, _blocks[0] & _block, fold)!;
    final sx = card.width / _stage.width, sy = card.height / _stage.height;
    Rect folded(Rect r) => Rect.fromLTWH(card.left + r.left * sx,
        card.top + r.top * sy, r.width * sx, r.height * sy);
    final inside = 1 - _t(6.9, 7.45, Curves.easeOut);
    final frame = fold > 0 ? card : far((-_in) & _stage);

    // The four who stay to be seen in the block: you and three neighbours.
    const stay = PlaceScene.stay;
    Offset seat(int i) => _blocks[0] + Offset(52 + i * 23, 22);
    Widget face(String art, Rect from, int i, double v) => _at(
          Rect.lerp(folded(from),
              Rect.fromCenter(center: seat(i), width: 20, height: 20), fold)!,
          Opacity(opacity: v, child: _pfp(art)),
        );

    final arts = SspInside.neighbours('k1');
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Each one looks the others up in the registry first.
        if (_t(9.2, 9.8) > 0) ...[
          Positioned.fill(
            child: CustomPaint(
              painter: _Lookups(_c.value * _seconds - 9.9, t.connectedAccent, [
                for (var i = 0; i < _blocks.length; i++) _blockAt(i).center,
              ]),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: -12 - 30 * (1 - _t(9.2, 9.9, Curves.easeOutCubic)),
            height: 64,
            child: Opacity(
              opacity: _t(9.2, 9.8),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // The logo's own margin would push it off the centre.
                  Positioned(
                      left: -6, right: 6, top: 0, height: 41, child: _name(t)),
                  Positioned(
                      left: 0,
                      right: 0,
                      top: 44,
                      height: 20,
                      child: _registry(t)),
                ],
              ),
            ),
          ),
        ],
        if (fold > .5)
          Positioned.fill(
            child: CustomPaint(
              painter: _Roads(_t(11, 12), _talk.value, [
                for (var i = 0; i < _blocks.length; i++) _blockAt(i).center,
              ]),
            ),
          ),
        // The SSP itself.
        if (back > 0)
          _at(
            frame,
            Opacity(
              opacity: back,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF15151A),
                  borderRadius:
                      BorderRadius.circular(lerpDouble(22, 14, fold)!),
                  border: Border.all(
                    width: 1.5,
                    color: Colors.white
                        .withValues(alpha: lerpDouble(.16, .6, fold)!),
                  ),
                ),
              ),
            ),
          ),
        if (back > 0) ...[
          _at(
            Rect.lerp(
              folded(far(const Rect.fromLTWH(0, -31, 20, 20))),
              Rect.fromLTWH(_blocks[0].dx + 12, _blocks[0].dy + 12, 20, 20),
              fold,
            )!,
            Opacity(
              opacity: back,
              child: FittedBox(
                  child: Icon(Icons.dns_rounded, color: t.starkWhite)),
            ),
          ),
          _at(
            folded(far(const Rect.fromLTWH(28, -32, 120, 22))),
            Opacity(
              opacity: back * inside,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                child: Text(
                  'SSP',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: t.starkWhite),
                ),
              ),
            ),
          ),
          if (inside > 0)
            for (final (i, r) in SspInside.settled.indexed)
              _at(
                folded(far(r)),
                Opacity(
                  opacity: _t(4.2 + i * .05, 4.9 + i * .05) * inside,
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox(
                      width: r.width,
                      height: r.height,
                      child: SspTile(
                          art: stay.contains(i) ? null : arts[i % arts.length],
                          seed: i),
                    ),
                  ),
                ),
              ),
          for (final (n, i) in stay.indexed)
            () {
              final r = SspInside.settled[i], s = r.height * .48;
              // Where the picture sits in its tile.
              final pic = Rect.fromLTWH(
                  r.center.dx - s / 2, r.top + r.height * .16, s, s);
              return face(arts[i % arts.length], far(pic), n + 1,
                  _t(4.2 + i * .05, 4.9 + i * .05));
            }(),
        ],
        // Your space, with what lives in it.
        if (inside > 0) _yourSpace(t, w, folded(yours), back, inside),
        face(
          TourFace.you,
          Rect.lerp(
            const Rect.fromLTWH(14, 28, 26, 26),
            Rect.fromLTWH(
                _in.dx + yours0.left + 13, _in.dy + yours0.top + 11, 24, 24),
            back,
          )!,
          0,
          _t(0, .5),
        ),
        // The others, and the lines between them all.
        for (var i = 1; i < _blocks.length; i++)
          _at(
            _blockAt(i),
            Opacity(
              opacity: _t(7.7 + i * .16, 8.3 + i * .16),
              child: SspBlock(faces: _faces[i]),
            ),
          ),
      ],
    );
  }

  /// The registry of the second page, lying down and still being written.
  Widget _registry(GlassTokens t) {
    const step = 31.0, n = 5;
    final beat = _talk.value * 7, first = beat.floor();
    final slide =
        Curves.easeInOutCubic.transform(((beat - first) / .35).clamp(0.0, 1.0));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var k = 0; k <= n; k++)
          () {
            final kind = (first + k) % 7, x = 91 + (k - slide) * step;
            // Comes out of nothing on the right, goes out on the left.
            final v = k == 0 ? 1 - slide : (k == n ? slide : 1.0);
            return Positioned(
              left: x,
              top: 0,
              child: Opacity(
                opacity: v,
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: CurrentBackground.anyColor(
                            math.Random(kind * 7 + 2)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        RegistryBook.icons[kind],
                        size: 13,
                        color: const Color(0xFF101014),
                      ),
                    ),
                    if (k < n)
                      Opacity(
                        opacity: k == n - 1 ? slide : 1,
                        child: Container(
                          width: step - 20,
                          height: 2,
                          color: t.connectedAccent.withValues(alpha: .7),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }(),
      ],
    );
  }

  /// The logo and the name, as on the first page.
  Widget _name(GlassTokens t) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const PhigitalLoadingWidget(
              size: 14, pulse: true, showShadows: false),
          Text(
            'PublicOS',
            style: TextStyle(
              fontSize: 16,
              height: 1.2,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              color: t.starkWhite,
            ),
          ),
        ],
      );

  /// They come in from further out, as the camera pulls back.
  Rect _blockAt(int i) {
    if (i == 0) return _blocks[0] & _block;
    final v = _t(7.5 + i * .16, 8.6 + i * .16, Curves.easeOutCubic);
    final mid = (_blocks[0] & _block).center, to = (_blocks[i] & _block).center;
    return Rect.fromCenter(
      center: mid + (to - mid) * (1.7 - .7 * v),
      width: _block.width,
      height: _block.height,
    );
  }

  Widget _at(Rect r, Widget child) =>
      Positioned.fromRect(rect: r, child: child);

  Widget _pfp(String art) => LayoutBuilder(
      builder: (_, b) => TourFace(art, size: b.biggest.shortestSide));

  Widget _yourSpace(
      GlassTokens t, AppLocalizations w, Rect r, double back, double inside) {
    final big = Size.lerp(_near.size, SspInside.yours.size, back)!;
    final cell = (big.width - 28) / 3;
    return _at(
      r,
      Opacity(
        opacity: inside,
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: big,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(
                    const Color(0xCC121217), const Color(0xFF24242B), back),
                borderRadius: BorderRadius.circular(lerpDouble(22, 16, back)!),
                border: Border.all(
                  width: 1.5,
                  color: Colors.white
                      .withValues(alpha: lerpDouble(.16, .6, back)!),
                ),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: lerpDouble(49, 45, back),
                    top: lerpDouble(17, 13, back),
                    right: 10,
                    child: Text(
                      TourSelf.of(context).name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: lerpDouble(15, 14, back),
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: t.starkWhite,
                      ),
                    ),
                  ),
                  for (var i = 0; i < 6; i++) _shelf(t, w, i, cell, back),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What you post flies in and finds its shelf.
  Widget _shelf(
      GlassTokens t, AppLocalizations w, int i, double cell, double back) {
    final v = _t(.4 + i * .35, 1.35 + i * .35, Curves.easeOutCubic);
    final a = i * 1.05 + .5, d = (1 - v) * 190, s = lerpDouble(54, 43, back)!;
    final from = Offset(14 + cell * (i % 3 + .5) - s / 2, 58 + (i ~/ 3) * 94.0);
    final to = Offset(13 + (i % 3) * 56.0, 46 + (i ~/ 3) * 54.0);
    final at =
        Offset.lerp(from, to, back)! + Offset(math.cos(a) * d, math.sin(a) * d);
    return Positioned(
      left: at.dx - 30,
      top: at.dy,
      width: s + 60,
      child: Transform.rotate(
        angle: (1 - v) * (i.isOdd ? 1.6 : -1.6),
        child: Opacity(
          opacity: (v * 1.6).clamp(0.0, 1.0),
          child: Column(
            children: [
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  color: placeColors[i],
                  borderRadius: BorderRadius.circular(s * .4),
                ),
                child: Icon(placeIcons[i],
                    size: s * .47, color: const Color(0xFF101014)),
              ),
              if (back < .4) ...[
                const SizedBox(height: 7),
                Opacity(
                  opacity: 1 - back * 2.5,
                  child: Text(
                    tourThings(w)[i],
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.starkWhite,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// An SSP seen from far: its server and the faces of who lives in it.
class SspBlock extends StatelessWidget {
  final List<String> faces;

  /// The seat of someone who stepped out.
  final int? out;
  final bool mine;
  final Color? border;
  const SspBlock(
      {super.key,
      required this.faces,
      this.out,
      this.mine = false,
      this.border});

  static final empty = Container(
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Colors.white.withValues(alpha: .25)),
    ),
  );
  static Rect seat(int i) => Rect.fromLTWH(42.0 + i * 23, 12, 20, 20);

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: const Color(0xFF15151A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            width: 1.5,
            color: border ?? Colors.white.withValues(alpha: mine ? .6 : .2),
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 10.5,
              top: 10.5,
              child: Icon(Icons.dns_rounded,
                  size: 20, color: mine ? Colors.white : Colors.white70),
            ),
            for (final (i, f) in faces.indexed)
              Positioned(
                left: seat(i).left - 1.5,
                top: seat(i).top - 1.5,
                child: i == out ? empty : TourFace(f, size: 20),
              ),
          ],
        ),
      );
}

/// From the registry to every SSP: the line drops, a light comes back with the
/// answer, and the line steps back once they talk.
class _Lookups extends CustomPainter {
  final double at;
  final Color accent;
  final List<Offset> to;
  _Lookups(this.at, this.accent, this.to);
  @override
  void paint(Canvas c, Size s) {
    if (at <= 0) return;
    final from = Offset(s.width / 2, 56),
        rest = 1 - .75 * ((at - 1.3) / .8).clamp(0.0, 1.0);
    for (final (i, p) in to.indexed) {
      final v = Curves.easeOut.transform(((at - i * .06) / .5).clamp(0.0, 1.0));
      c.drawLine(
        from,
        Offset.lerp(from, p, v)!,
        Paint()
          ..strokeWidth = 1.5
          ..color = accent.withValues(alpha: .7 * rest),
      );
      final u = (at - .45 - i * .06) / .6;
      if (u <= 0 || u >= 1) continue;
      final d = Offset.lerp(from, p, Curves.easeInOut.transform(u))!;
      c.drawCircle(d, 6, Paint()..color = accent.withValues(alpha: .3));
      c.drawCircle(d, 3.2, Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(_Lookups o) => true;
}

/// The lines between the SSPs, and what they send each other.
class _Roads extends CustomPainter {
  final double v, talk;
  final List<Offset> at;
  _Roads(this.v, this.talk, this.at);
  @override
  void paint(Canvas c, Size s) {
    if (v == 0) return;
    for (final (i, (a, b)) in PlaceScene.roads.indexed) {
      final p = at[a], q = at[b];
      c.drawLine(
        p,
        Offset.lerp(p, q, v)!,
        Paint()
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: .28),
      );
      if (v < 1) continue;
      for (var k = 0; k < 2; k++) {
        final u = (talk * 4 + i * .29 + k * .5) % 1, back = (i + k).isOdd;
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.lerp(
                  back ? q : p, back ? p : q, Curves.easeInOut.transform(u))!,
              width: 9,
              height: 9,
            ),
            const Radius.circular(3.5),
          ),
          Paint()..color = placeColors[(i + k * 3) % 6],
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Roads o) => true;
}
