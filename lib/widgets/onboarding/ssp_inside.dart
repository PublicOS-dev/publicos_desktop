import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/current_background.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';

/// What lives in a place, with the colour each one keeps on every screen.
const placeIcons = [
  Icons.campaign_rounded,
  Icons.forum_rounded,
  Icons.mail_rounded,
  Icons.photo_rounded,
  Icons.movie_rounded,
  Icons.folder_rounded,
];
final placeColors = [
  for (var i = 0; i < 6; i++)
    CurrentBackground.anyColor(math.Random(i * 7 + 2)),
];

/// The SSP from the inside: everyone who lives in it and one free spot. When
/// [done], you arrive, they make room, and your things pop in.
class SspInside extends StatefulWidget {
  /// Whoever runs it lives in it too.
  final TourHost owner;
  final bool done;
  const SspInside({super.key, required this.owner, required this.done});

  /// Once you are in: your space, and where everyone else has settled.
  static const yours = Rect.fromLTWH(56, 0, 182, 162);
  static final settled = [for (final (_, to) in _SspInsideState._others) to];

  /// Whoever runs it lives in it too.
  static List<String> neighbours(String owner) => [
        owner,
        ..._SspInsideState._arts.where((a) => a != owner),
      ];
  @override
  State<SspInside> createState() => _SspInsideState();
}

class _SspInsideState extends State<SspInside> with TickerProviderStateMixin {
  late final _open = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..forward();
  late final _wait = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  late final _room = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2900));

  static const size = Size(294, 218);
  static const _spot = Rect.fromLTWH(76, 76, 66, 66);

  /// Where the others are on a grid of 4 by 3, and where they move to.
  static final _others = [
    for (final (c, r, to) in const [
      (0, 0, Rect.fromLTWH(0, 0, 48, 48.5)),
      (1, 0, Rect.fromLTWH(0, 56.5, 48, 48.5)),
      (0, 1, Rect.fromLTWH(0, 113, 48, 48.5)),
      (0, 2, Rect.fromLTWH(0, 169.5, 48, 48.5)),
      (3, 0, Rect.fromLTWH(246, 0, 48, 48.5)),
      (2, 0, Rect.fromLTWH(246, 56.5, 48, 48.5)),
      (3, 1, Rect.fromLTWH(246, 113, 48, 48.5)),
      (3, 2, Rect.fromLTWH(246, 169.5, 48, 48.5)),
      (1, 2, Rect.fromLTWH(56, 169.5, 55.3, 48.5)),
      (2, 1, Rect.fromLTWH(119.3, 169.5, 55.3, 48.5)),
      (2, 2, Rect.fromLTWH(182.7, 169.5, 55.3, 48.5)),
    ])
      (Rect.fromLTWH(c * 76.0, r * 76.0, 66, 66), to),
  ];
  static const _arts = [
    'k1',
    'k6',
    'k11',
    'k16',
    'k21',
    'k26',
    'k31',
    'k36',
    'k41'
  ];

  @override
  void initState() {
    super.initState();
    // Already in when the page opened: you arrive once the others are there.
    if (widget.done) {
      _open.forward().whenComplete(() {
        if (!mounted) return;
        _wait.stop();
        _room.forward();
      });
    }
  }

  @override
  void didUpdateWidget(SspInside old) {
    super.didUpdateWidget(old);
    if (widget.done && !old.done) {
      _wait.stop();
      _room.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _open.dispose();
    _wait.dispose();
    _room.dispose();
    super.dispose();
  }

  static double _part(double v, double from, double to,
          [Curve c = Curves.easeOutCubic]) =>
      c.transform(((v - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final arts = SspInside.neighbours(_arts.first).skip(1).toList();
    return FittedBox(
      child: SizedBox.fromSize(
        size: size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_open, _wait, _room]),
          builder: (_, __) {
            final v = _room.value;
            final room = _part(v, .14, .42, Curves.easeInOutCubic);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (i, (from, to)) in _others.indexed)
                  _tile(
                    // Those nearest to you move first.
                    Rect.lerp(
                      from,
                      to,
                      _part(v, .12 + (i % 4) * .02, .40 + (i % 4) * .02,
                          Curves.easeInOutCubic),
                    )!,
                    i == 0 ? null : arts[(i - 1) % arts.length],
                    i,
                    _part(_open.value, .15 + i * .05, .45 + i * .05,
                        Curves.easeOutBack),
                  ),
                _you(t, Rect.lerp(_spot, SspInside.yours, room)!, v, room),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The first one is whoever runs it.
  Widget _tile(Rect r, String? art, int i, double v) => Positioned.fromRect(
        rect: r,
        child: Transform.scale(
          scale: v,
          child: SspTile(
              art: art,
              seed: i,
              face: art == null ? (s) => widget.owner.face(size: s) : null),
        ),
      );

  Widget _you(GlassTokens t, Rect r, double v, double room) {
    final come = _part(v, 0, .16), glow = widget.done ? 1.0 : _wait.value;
    // Waiting, a spot that breathes; then your picture, which ends as the header.
    final pic = Rect.lerp(
      Rect.fromCenter(
          center: Offset(r.width / 2, r.height / 2), width: 34, height: 34),
      const Rect.fromLTWH(13, 11, 24, 24),
      room,
    )!;
    return Positioned.fromRect(
      rect: r,
      child: Opacity(
        opacity: _part(_open.value, .6, 1),
        child: Container(
          decoration: BoxDecoration(
            color: t.connectedAccent.withValues(alpha: .05 + .05 * glow),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              width: 1.5,
              color: t.connectedAccent.withValues(alpha: .25 + .55 * glow),
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (come > 0)
                Positioned.fromRect(
                  rect: pic.shift(Offset(0, (1 - come) * 150)),
                  child: Opacity(
                    opacity: come,
                    child: TourFace(TourFace.you, size: pic.width),
                  ),
                ),
              Positioned(
                left: 45,
                top: 13,
                right: 8,
                child: Opacity(
                  opacity: _part(v, .38, .48),
                  child: Text(
                    TourSelf.of(context).name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: t.starkWhite,
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < 6; i++)
                if (v > .42 + i * .075)
                  Positioned(
                    left: 13 + (i % 3) * 56.0,
                    top: 46 + (i ~/ 3) * 54.0,
                    child: Transform.scale(
                      scale: _part(v, .42 + i * .075, .56 + i * .075,
                          Curves.easeOutBack),
                      child: Container(
                        width: 43,
                        height: 43,
                        decoration: BoxDecoration(
                          color: placeColors[i],
                          borderRadius: BorderRadius.circular(43 * .4),
                        ),
                        child: Icon(placeIcons[i],
                            size: 21, color: const Color(0xFF101014)),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One account's space seen from outside: who it is and a little of what they keep.
class SspTile extends StatelessWidget {
  /// Null leaves the room of the picture empty.
  final String? art;
  final int seed;

  /// A real person, in place of [art].
  final Widget Function(double size)? face;
  const SspTile({super.key, required this.art, required this.seed, this.face});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) {
          final h = box.maxHeight;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(h * .24),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (face != null)
                  face!(h * .48)
                else if (art == null)
                  SizedBox(height: h * .48)
                else
                  TourFace(art!, size: h * .48),
                SizedBox(height: h * .09),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var k = 0; k < 2 + seed % 3; k++)
                      Container(
                        width: h * .11,
                        height: h * .11,
                        margin: EdgeInsets.symmetric(horizontal: h * .025),
                        decoration: BoxDecoration(
                          color: placeColors[(seed * 2 + k) % 6]
                              .withValues(alpha: .75),
                          borderRadius: BorderRadius.circular(h * .04),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      );
}
