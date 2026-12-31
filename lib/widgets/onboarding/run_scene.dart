import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/onboarding/messages_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/place_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/ssp_inside.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

const _mid = Offset(160, 134), _box = Size(320, 268);

double _part(double v, double from, double to) =>
    Curves.easeOutCubic.transform(((v - from) / (to - from)).clamp(0.0, 1.0));

/// Full control is running the server. Three ways to do it, one after another:
/// for your work, for rent, for your people, round and round until a name is tapped.
/// It begins where Messages ended: your SSP comes forward, and your friend is the
/// first collaborator.
class RunScene extends StatefulWidget {
  final bool citizen;

  /// They already have an SSP, so there is none to join next.
  final bool subscribed;
  const RunScene({super.key, required this.citizen, this.subscribed = false});
  @override
  State<RunScene> createState() => _RunSceneState();
}

class _RunSceneState extends State<RunScene> with TickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 4200))
    ..addStatusListener(_ended);
  late final _in = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2000));
  final _seen = GlobalKey();

  /// The picture of Messages, measured from this one.
  Offset _before = const Offset(-3, -58);

  /// Your friend came along with you, so the first round begins with one.
  bool _first = true;

  @override
  void initState() {
    super.initState();
    _in.forward().whenComplete(() {
      if (!mounted) return;
      setState(() {});
      _c.forward();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final was = MessagesScene.top;
      if (!mounted || was == null) return;
      setState(() => _before = Offset(-3, was - topOf(_seen, context)));
    });
  }

  Timer? _rest;
  bool _round = true;
  int _at = 0;

  void _ended(AnimationStatus s) {
    if (s != AnimationStatus.completed || !_round) return;
    _rest =
        Timer(const Duration(milliseconds: 2800), () => _show((_at + 1) % 3));
  }

  void _show(int i) {
    _in.value = 1;
    setState(() {
      _at = i;
      _first = false;
    });
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _rest?.cancel();
    _in.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    Widget late(Widget child) => FadeTransition(
          opacity:
              CurvedAnimation(parent: _in, curve: const Interval(.65, .95)),
          child: child,
        );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        late(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPad),
            child: SizedBox(
              width: double.infinity,
              child: TourBody(
                  widget.citizen ? w.tourControl : w.tourControlPrivate),
            ),
          ),
        ),
        const SizedBox(height: 14),
        AnimatedBuilder(
          animation: Listenable.merge([_c, _in]),
          builder: (_, __) => SizedBox.fromSize(
            key: _seen,
            size: _box,
            child: _in.value < 1
                ? _forward(t, w)
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    child: KeyedSubtree(
                      key: ValueKey(_at),
                      child: switch (_at) {
                        0 => _work(t, w),
                        1 => _rent(t, w),
                        _ => _people(t, w),
                      },
                    ),
                  ),
          ),
        ),
        late(
          Column(
            children: [
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: kPad),
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: _name(t, tourWays(w)[i], i)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // All three are laid out, so the page never changes height.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: kPad),
                child: Stack(
                  children: [
                    for (var i = 0; i < 3; i++)
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 350),
                        opacity: i == _at ? 1 : 0,
                        child: ExcludeSemantics(
                          excluding: i != _at,
                          child: SizedBox(
                              width: double.infinity,
                              child: TourBody(tourWayTexts(w)[i])),
                        ),
                      ),
                  ],
                ),
              ),
              if (!widget.subscribed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(kPad, 12, kPad, 0),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      w.tourJoinOne,
                      style: TextStyle(
                          fontSize: 14, height: 1.4, color: t.textDim),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _name(GlassTokens t, String label, int i) {
    final on = i == _at;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _round = false;
        _rest?.cancel();
        _show(i);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? t.starkWhite : const Color(0xCC121217),
          borderRadius: BorderRadius.circular(12),
          border:
              Border.all(color: Colors.white.withValues(alpha: on ? 0 : .16)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: on ? const Color(0xFF101014) : t.starkWhite,
          ),
        ),
      ),
    );
  }

  /// Out of the picture of Messages: your SSP grows into the server in the middle
  /// and your friend goes round to the first place.
  Widget _forward(GlassTokens t, AppLocalizations w) {
    double at(double a, double b) => Curves.easeInOutCubic
        .transform(((_in.value * 2 - a) / (b - a)).clamp(0.0, 1.0));
    final gone = 1 - at(.55, .95), d = at(.75, 1.6);
    final was = MessagesScene.mine.shift(_before),
        theirs = MessagesScene.theirs.shift(_before);
    final me = MessagesScene.me.shift(_before),
        friend = MessagesScene.friend.shift(_before);
    final box = Rect.lerp(
        was, Rect.fromCenter(center: _mid, width: 72, height: 72), d)!;
    final icon = Rect.lerp(
      Rect.fromLTWH(was.left + 12, was.top + 12, 20, 20),
      Rect.fromCenter(center: _mid, width: 32, height: 32),
      d,
    )!;
    Widget face(String art, Rect from, Offset to, double size) =>
        Positioned.fromRect(
          rect: Rect.lerp(
              from, Rect.fromCenter(center: to, width: size, height: size), d)!,
          child: LayoutBuilder(
              builder: (_, b) => TourFace(art, size: b.biggest.shortestSide)),
        );
    final faces = PlaceScene.faces[0];
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (gone > 0) ...[
          Positioned.fill(
            child: CustomPaint(
              painter: _Roads([
                (was.center, theirs.center),
                (Offset(me.center.dx, was.bottom), me.topCenter),
                (Offset(friend.center.dx, theirs.bottom), friend.topCenter),
              ], .28 * gone),
            ),
          ),
          Positioned.fromRect(
            rect: theirs,
            child: Opacity(
              opacity: gone,
              child: SspBlock(
                  faces: PlaceScene.faces[PlaceScene.friendAt], out: 0),
            ),
          ),
        ],
        Positioned.fromRect(
          rect: box,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(const Color(0xFF15151A), t.starkWhite, d),
              borderRadius: BorderRadius.circular(lerpDouble(14, 72 * .4, d)!),
              border: Border.all(
                  width: 1.5,
                  color: Colors.white.withValues(alpha: .6 + .4 * d)),
            ),
          ),
        ),
        if (gone > 0)
          for (var i = 0; i < faces.length; i++)
            Positioned.fromRect(
              rect: SspBlock.seat(i).shift(box.topLeft),
              child: Opacity(
                opacity: gone,
                child: i == 0 ? SspBlock.empty : TourFace(faces[i], size: 20),
              ),
            ),
        Positioned.fromRect(
          rect: icon,
          child: FittedBox(
            child: Icon(
              Icons.dns_rounded,
              color: Color.lerp(t.starkWhite, const Color(0xFF101014), d),
            ),
          ),
        ),
        face(TourFace.you, me, _mid + const Offset(30, 26), 32),
        face('k16', friend, _ring(0, 96, 1), 44),
      ],
    );
  }

  /// The server in the middle, with whoever runs it on its corner.
  List<Widget> _server(GlassTokens t, double on) => [
        Positioned(
          left: _mid.dx - 36,
          top: _mid.dy - 36,
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: Color.lerp(t.starkWhite, t.connectedAccent, on),
              borderRadius: BorderRadius.circular(72 * .4),
              boxShadow: [
                BoxShadow(
                    color: t.connectedAccent.withValues(alpha: .5 * on),
                    blurRadius: 34),
              ],
            ),
            child: const Icon(Icons.dns_rounded,
                size: 32, color: Color(0xFF101014)),
          ),
        ),
        Positioned(
            left: _mid.dx + 14,
            top: _mid.dy + 10,
            child: const TourFace(TourFace.you, size: 32)),
      ];

  Widget _person(String art, Offset p, double size, double v) => Positioned(
        left: p.dx - size / 2,
        top: p.dy - size / 2,
        child: Opacity(
          opacity: v,
          child: TourFace(art, size: size),
        ),
      );

  Widget _status(GlassTokens t, String s, double on) => Positioned(
        left: 0,
        right: 0,
        bottom: -4,
        child: Text(
          s,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color.lerp(t.textDim, t.connectedAccent, on),
          ),
        ),
      );

  static Offset _ring(double turn, double d, double v) {
    final a = -math.pi / 2 + turn * 2 * math.pi, r = d + (1 - v) * 60;
    return _mid + Offset(math.cos(a) * r * 1.15, math.sin(a) * r);
  }

  /// Your collaborators, and what you make, with its price on. Then it pays.
  Widget _work(GlassTokens t, AppLocalizations w) {
    const art = ['k16', 'k36', 'k11'], made = [3, 4, 5];
    final came = [
      for (var i = 0; i < 3; i++) _part(_c.value, .03 + i * .07, .16 + i * .07)
    ];
    final v = [_first ? 1.0 : came[0], ...came.skip(1)];
    final at = [for (var i = 0; i < 3; i++) _ring(i / 3, 96, v[i])];
    final here = [
      for (var i = 0; i < 3; i++) _part(_c.value, .24 + i * .08, .38 + i * .08)
    ];
    final things = [
      for (var i = 0; i < 3; i++) _ring((i + .5) / 3, 88, here[i])
    ];
    final on = _part(_c.value, .62, .74);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
            child:
                CustomPaint(painter: _Lines(at, came, on, t.connectedAccent))),
        Positioned.fill(
          child: CustomPaint(
            painter: _Lines(
              things,
              here,
              on,
              t.connectedAccent,
              coins: on > .5 ? _c.value * 5 : -1,
              faint: true,
            ),
          ),
        ),
        for (var i = 0; i < 3; i++) _person(art[i], at[i], 44, v[i]),
        for (var i = 0; i < 3; i++)
          Positioned(
            left: things[i].dx - 20,
            top: things[i].dy - 20,
            child: Opacity(
              opacity: here[i],
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: placeColors[made[i]],
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(placeIcons[made[i]],
                        size: 20, color: const Color(0xFF101014)),
                  ),
                  Positioned(
                    right: -7,
                    top: -7,
                    child: Transform.scale(
                      scale: _part(_c.value, .48 + i * .05, .56 + i * .05),
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: t.starkWhite,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.sell_rounded,
                            size: 12, color: Color(0xFF101014)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ..._server(t, on),
        Positioned.fill(
          child: Opacity(
            opacity: on,
            child: Stack(
                clipBehavior: Clip.none,
                children: [_status(t, w.tourYourPrice, on)]),
          ),
        ),
      ],
    );
  }

  /// They arrive one by one; the fifth one turns it on.
  Widget _people(GlassTokens t, AppLocalizations w) {
    const art = ['k16', 'k6', 'k11', 'k21', 'k36'];
    final v = [
      for (var i = 0; i < 5; i++) _part(_c.value, .08 + i * .14, .22 + i * .14)
    ];
    final on = _part(_c.value, .82, .95), here = v.where((x) => x > .95).length;
    final at = [for (var i = 0; i < 5; i++) _ring(i / 5, 96, v[i])];
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
            child: CustomPaint(painter: _Lines(at, v, on, t.connectedAccent))),
        for (var i = 0; i < 5; i++) _person(art[i], at[i], 44, v[i]),
        ..._server(t, on),
        _status(t, on > .5 ? w.tourPaid : w.tourSubs(here), on),
      ],
    );
  }

  /// The door is open: people keep coming, and what they pay runs to the server.
  Widget _rent(GlassTokens t, AppLocalizations w) {
    const art = ['k16', 'k6', 'k11', 'k21', 'k36', 'k26', 'k31'], n = 16;
    final v = [
      for (var i = 0; i < n; i++)
        _part(_c.value, .02 + i * .045, .16 + i * .045)
    ];
    final on = _part(_c.value, .3, .45);
    final at = [
      for (var i = 0; i < n; i++)
        i < 6 ? _ring(i / 6, 70, v[i]) : _ring((i - 6 + .5) / 10, 112, v[i]),
    ];
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _Lines(at, v, on, t.connectedAccent,
                coins: _c.value * 3.2, faint: true),
          ),
        ),
        for (var i = 0; i < n; i++)
          _person(art[i % art.length], at[i], i < 6 ? 30 : 26, v[i]),
        ..._server(t, on),
        _status(t, w.tourPaid, on),
      ],
    );
  }
}

class _Lines extends CustomPainter {
  final List<Offset> at;
  final List<double> v;
  final double on, coins;
  final Color accent;
  final bool faint;
  _Lines(this.at, this.v, this.on, this.accent,
      {this.coins = -1, this.faint = false});

  @override
  void paint(Canvas c, Size s) {
    final line = Color.lerp(Colors.white.withValues(alpha: .4), accent, on)!;
    for (var i = 0; i < at.length; i++) {
      c.drawLine(
        _mid,
        at[i],
        Paint()
          ..strokeWidth = faint ? 1.2 : 2
          ..color = line.withValues(alpha: (faint ? .28 : .6) * v[i]),
      );
      if (coins < 0 || v[i] < .98) continue;
      final k = (coins + i * .37) % 1;
      c.drawCircle(
        Offset.lerp(at[i], _mid, k)!,
        2.6,
        Paint()..color = accent.withValues(alpha: math.sin(k * math.pi)),
      );
    }
  }

  @override
  bool shouldRepaint(_Lines o) => true;
}

class _Roads extends CustomPainter {
  final List<(Offset, Offset)> roads;
  final double alpha;
  _Roads(this.roads, this.alpha);
  @override
  void paint(Canvas c, Size s) {
    for (final (a, b) in roads) {
      c.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_Roads o) => true;
}
