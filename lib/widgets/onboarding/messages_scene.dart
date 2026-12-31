import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/place_scene.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// Messages, from where [PlaceScene] ended: two of the SSPs stay, yours and your
/// friend's, and the two of you step out and write. What you write closes into a
/// lock before it leaves, and opens only on the other side.
class MessagesScene extends StatefulWidget {
  const MessagesScene({super.key});

  /// Where its picture was last seen on the page.
  static double? top;

  /// Where it ends, for the page that goes on from here.
  static const mine = Rect.fromLTWH(0, 20, 138, 44),
      theirs = Rect.fromLTWH(188, 20, 138, 44);
  static const me = Rect.fromLTWH(0, 104, 44, 44),
      friend = Rect.fromLTWH(282, 104, 44, 44);
  @override
  State<MessagesScene> createState() => _MessagesSceneState();
}

class _MessagesSceneState extends State<MessagesScene>
    with TickerProviderStateMixin {
  static const _seconds = 2.6, _half = 6.0;
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_seconds * 1000).round()),
  );

  /// You write, then your friend does.
  late final _chat = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_half * 2000).round()),
  );

  static const _stage = Size(326, 170);

  final _seen = GlobalKey();

  /// This picture sits a little lower on the page than the one before.
  Offset _before = const Offset(0, -12);
  static const _mine = MessagesScene.mine, _theirs = MessagesScene.theirs;
  static const _me = MessagesScene.me, _friend = MessagesScene.friend;
  static const _y = 42.0, _gap = 84.0;

  /// From you to your friend: your server, theirs, a stop at each.
  static final _way = TweenSequence<Offset>([
    _leg(const Offset(22, _gap), const Offset(22, _y), 45),
    _leg(const Offset(22, _y), const Offset(22, _y), 20),
    _leg(const Offset(22, _y), const Offset(208.5, _y), 75),
    _leg(const Offset(208.5, _y), const Offset(208.5, _y), 20),
    _leg(const Offset(208.5, _y), const Offset(304, _y), 40),
    _leg(const Offset(304, _y), const Offset(304, _gap), 30),
  ]);
  static TweenSequenceItem<Offset> _leg(Offset a, Offset b, double weight) =>
      TweenSequenceItem(
        tween:
            Tween(begin: a, end: b).chain(CurveTween(curve: Curves.easeInOut)),
        weight: weight,
      );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(_chat.repeat);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final top = MessagesScene.top = topOf(_seen, context),
          was = PlaceScene.top;
      if (was != null) setState(() => _before = Offset(0, was - top));
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _chat.dispose();
    super.dispose();
  }

  double _t(double from, double to, [Curve c = Curves.easeInOutCubic]) =>
      _span(_c.value * _seconds, from, to, c);

  static double _span(double at, double from, double to,
          [Curve c = Curves.easeInOutCubic]) =>
      c.transform(((at - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final w = context.l10n;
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
                animation: Listenable.merge([_c, _chat]),
                builder: (context, _) =>
                    _picture(context, GlassTokens.of(context), w),
              ),
            ),
          ),
          const SizedBox(height: 26),
          // The network it begins with reaches down here: the words wait for it to go.
          FadeTransition(
            opacity:
                CurvedAnimation(parent: _c, curve: const Interval(.45, .75)),
            child: Column(
              children: [
                SizedBox(width: double.infinity, child: TourBody(w.tourRoad)),
                const SizedBox(height: 20),
                GlassRow(
                    icon: Icons.lock_rounded,
                    title: w.tourLockTitle,
                    sub: w.tourLockSub),
                const SizedBox(height: 10),
                GlassRow(
                    icon: Icons.smartphone_rounded,
                    title: w.tourDeviceTitle,
                    sub: w.tourDeviceSub),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _picture(BuildContext context, GlassTokens t, AppLocalizations w) {
    final gone = 1 - _t(.6, 1.2),
        move = _t(.8, 1.7),
        out = _t(1.5, 2.3),
        named = _t(2, 2.5);
    Rect start(int i) => (PlaceScene.blocks[i] + _before) & PlaceScene.block;
    final mine = Rect.lerp(start(0), _mine, move)!;
    final theirs = Rect.lerp(start(PlaceScene.friendAt), _theirs, move)!;
    final all = [
      for (var i = 0; i < PlaceScene.blocks.length; i++)
        i == 0 ? mine : (i == PlaceScene.friendAt ? theirs : start(i)),
    ];

    // The chat: who writes, and how far along it is.
    final at = _chat.value * _half * 2, reply = at >= _half, u = at % _half;
    final shut = _span(u, 1.5, 2) - _span(u, 4.3, 4.8),
        q = _span(u, 2, 4.3, Curves.linear);
    final here = _way.transform(reply ? 1 - q : q);
    final live = _chat.isAnimating;
    Color? lit(Rect block) =>
        live && shut > .5 && block.contains(here) ? t.connectedAccent : null;

    Widget label(String s, double top, {required bool right}) => Positioned(
          left: right ? null : 0,
          right: right ? 0 : null,
          top: top,
          child: Opacity(
            opacity: named,
            child: Text(s,
                style: TextStyle(fontSize: 13, height: 1.2, color: t.textDim)),
          ),
        );
    Widget person(String art, Rect block, int seat, Rect to) =>
        Positioned.fromRect(
          rect: Rect.lerp(SspBlock.seat(seat).shift(block.topLeft), to, out)!,
          child: LayoutBuilder(
              builder: (_, b) => TourFace(art, size: b.biggest.shortestSide)),
        );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
              painter: _Lines(gone, named, [for (final r in all) r.center])),
        ),
        if (gone > 0)
          for (var i = 1; i < all.length; i++)
            if (i != PlaceScene.friendAt)
              Positioned.fromRect(
                rect: all[i],
                child: Opacity(
                  opacity: gone,
                  child: SspBlock(faces: PlaceScene.faces[i]),
                ),
              ),
        Positioned.fromRect(
          rect: theirs,
          child: SspBlock(
            faces: PlaceScene.faces[PlaceScene.friendAt],
            out: 0,
            border: lit(_theirs),
          ),
        ),
        Positioned.fromRect(
          rect: mine,
          child: SspBlock(
              faces: PlaceScene.faces[0],
              out: 0,
              mine: true,
              border: lit(_mine)),
        ),
        person(TourFace.you, mine, 0, _me),
        person('k16', theirs, 0, _friend),
        label(w.tourYourServer, 0, right: false),
        label(w.tourTheirServer, 0, right: true),
        label(w.tourYou, 152, right: false),
        label(w.tourFriend, 152, right: true),
        if (live)
          _message(context, t, reply ? w.tourReply : w.tourHey, u, shut, here,
              reply),
      ],
    );
  }

  /// The words by whoever has them, or the lock on its way.
  Widget _message(
    BuildContext context,
    GlassTokens t,
    String text,
    double u,
    double shut,
    Offset here,
    bool reply,
  ) {
    final style = DefaultTextStyle.of(context).style.merge(
          TextStyle(
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: t.starkWhite),
        );
    final line = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final wide = line.width.ceilToDouble() + 30;
    line.dispose();
    // It opens on the other side.
    final right = reply != (u > 3);
    final open = Rect.fromLTWH(
        right ? _friend.left - 8 - wide : _me.right + 8, 107, wide, 38);
    final box = Rect.lerp(
        open, Rect.fromCenter(center: here, width: 28, height: 28), shut)!;
    return Positioned.fromRect(
      rect: box,
      child: Opacity(
        opacity: _span(u, 0, .35) * (1 - _span(u, 5.65, 6)),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Color.lerp(const Color(0xFF2A2A32), t.connectedAccent, shut),
            borderRadius: BorderRadius.circular(14 - 3 * shut),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (shut < .5)
                Opacity(
                  opacity: 1 - shut * 2,
                  child: OverflowBox(
                    maxWidth: double.infinity,
                    child: Text(text, softWrap: false, style: style),
                  ),
                ),
              if (shut > .5)
                Opacity(
                  opacity: shut * 2 - 1,
                  child: const Icon(Icons.lock_rounded,
                      size: 17, color: Color(0xFF101014)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The lines of the whole network as they go, and the one road that stays.
class _Lines extends CustomPainter {
  final double network, road;
  final List<Offset> at;
  _Lines(this.network, this.road, this.at);
  @override
  void paint(Canvas c, Size s) {
    Paint white(double a) => Paint()
      ..strokeWidth = 1.5
      ..color = Colors.white.withValues(alpha: a);
    for (final (a, b) in PlaceScene.roads) {
      final stays = a + b == PlaceScene.friendAt && a * b == 0;
      c.drawLine(at[a], at[b], white(.28 * (stays ? 1 : network)));
    }
    for (final x in const [22.0, 304.0]) {
      c.drawLine(Offset(x, 64), Offset(x, 64 + 40 * road), white(.28 * road));
    }
  }

  @override
  bool shouldRepaint(_Lines o) => true;
}
