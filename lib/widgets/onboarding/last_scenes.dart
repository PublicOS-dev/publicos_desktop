import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/ssp_inside.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

double _part(double v, double from, double to) =>
    Curves.easeOutCubic.transform(((v - from) / (to - from)).clamp(0.0, 1.0));

/// Where to look things up and who to ask: the Manual, the Library, Support.
class AroundScene extends StatefulWidget {
  const AroundScene({super.key});
  @override
  State<AroundScene> createState() => _AroundSceneState();
}

class _AroundSceneState extends State<AroundScene>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1900))
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    final rows = [
      ('manual', w.tourManual, w.tourManualSub),
      ('library', w.tourLibrary, w.tourLibrarySub),
      ('support', w.tourSupport, w.tourSupportSub),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // The logo and the name, as on the first page.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PhigitalLoadingWidget(
                    size: 28, pulse: true, showShadows: false),
                Text(
                  'PublicOS',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: t.starkWhite,
                  ),
                ),
                const SizedBox(width: 28),
              ],
            ),
          ),
          const SizedBox(height: 30),
          SizedBox(width: double.infinity, child: TourBody(w.tourAround)),
          for (final (i, (art, title, sub)) in rows.indexed)
            AnimatedBuilder(
              animation: _c,
              builder: (_, child) {
                final v = _part(_c.value, .2 + i * .2, .5 + i * .2);
                return Opacity(
                  opacity: v,
                  child: Transform.translate(
                      offset: Offset(0, 24 * (1 - v)), child: child),
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(top: 26),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.asset('assets/onboarding/$art.png',
                          width: 64, height: 64),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: t.starkWhite,
                            ),
                          ),
                          const SizedBox(height: 3),
                          TourBody(sub, size: 14),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The honest one, and the last: it is new, it is built by its people, and there
/// is a place left for whoever is reading.
class HonestScene extends StatefulWidget {
  final bool citizen;
  const HonestScene({super.key, required this.citizen});
  @override
  State<HonestScene> createState() => _HonestSceneState();
}

class _HonestSceneState extends State<HonestScene>
    with TickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 4200))
    ..forward();
  late final _glow = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    _glow.dispose();
    super.dispose();
  }

  static const _people = ['k16', 'k6', 'k26', 'k11', 'k21', 'k36'];

  /// Heights of the columns, and the one block still missing.
  static const _tall = [2, 3, 3, 2, 3, 2], _free = (3, 2);
  static const _s = 32.0, _gap = 6.0;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    final short = MediaQuery.sizeOf(context).height < 620;
    final rows = [
      (
        Icons.how_to_vote_rounded,
        w.tourPolitics,
        widget.citizen ? w.tourPoliticsSub : w.tourPoliticsPrivate
      ),
      (Icons.code_rounded, w.tourTech, w.tourTechSub),
      (Icons.auto_awesome_rounded, w.tourMake, w.tourMakeSub),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: (3 * (_s + _gap) + 44) * (short ? .55 : 1),
            child: FittedBox(
              child: SizedBox(
                width: 6 * _s + 5 * _gap,
                height: 3 * (_s + _gap) + 44,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_c, _glow]),
                  builder: (_, __) => _built(t),
                ),
              ),
            ),
          ),
          SizedBox(height: short ? 12 : 22),
          SizedBox(width: double.infinity, child: TourBody(w.tourHonest)),
          for (final (icon, title, sub) in rows)
            Padding(
              padding: EdgeInsets.only(top: short ? 14 : 20),
              child: Row(
                children: [
                  Icon(icon, size: 24, color: t.connectedAccent),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: t.starkWhite,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sub,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.35,
                            color: t.starkWhite.withValues(alpha: .74),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Everyone brings blocks; one place is left, above the one that is you.
  Widget _built(GlassTokens t) {
    const floor = 3 * (_s + _gap);
    double x(int c) => c * (_s + _gap);
    final blocks = <(int, int)>[
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 6; c++)
          if (r < _tall[c]) (c, r),
    ];
    final left = _part(_c.value, .8, .92);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (i, (c, r)) in blocks.indexed)
          () {
            final v = _part(_c.value, .12 + i * .04, .26 + i * .04);
            // It leaves the hands of whoever stands under it.
            final up = floor - (r + 1) * (_s + _gap) + _gap;
            return Positioned(
              left: x(c),
              top: up + (floor + 8 - up) * (1 - v),
              child: Opacity(
                opacity: v,
                child: Transform.scale(
                  scale: .5 + .5 * v,
                  child: Container(
                    width: _s,
                    height: _s,
                    decoration: BoxDecoration(
                      color: placeColors[(c * 5 + r * 2) % 6],
                      borderRadius: BorderRadius.circular(_s * .3),
                    ),
                  ),
                ),
              ),
            );
          }(),
        Positioned(
          left: x(_free.$1),
          top: _gap,
          child: Opacity(
            opacity: left * (.55 + .45 * _glow.value),
            child: Container(
              width: _s,
              height: _s,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_s * .3),
                border: Border.all(width: 2, color: t.starkWhite),
              ),
              child: Icon(Icons.add_rounded, size: 18, color: t.starkWhite),
            ),
          ),
        ),
        for (var c = 0; c < 6; c++)
          () {
            final v = _part(_c.value, c * .025, .12 + c * .025);
            return Positioned(
              left: x(c),
              top: floor + 10 + 14 * (1 - v),
              child: Opacity(
                opacity: v * (c == _free.$1 ? 1 : math.max(.55, 1 - left)),
                child: TourFace(c == _free.$1 ? TourFace.you : _people[c],
                    size: _s),
              ),
            );
          }(),
      ],
    );
  }
}
