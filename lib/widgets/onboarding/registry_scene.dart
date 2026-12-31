import 'dart:math' as math;

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/widgets/current_background.dart';
import 'package:publicos_desktop/widgets/onboarding/friend_search.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/registry_book.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// PublicOS, and the line of BSPs that hangs from it. One scene, four moments:
/// 0 what it is · 1 the registry and who keeps it · 2 pick one · 3 connected.
class RegistryScene extends StatefulWidget {
  final int moment;
  final bool busy;

  /// The one in the middle of the line changed.
  final ValueChanged<TourHost> onAt;
  final List<TourHost> hosts;

  /// The one we stop at when it is time to pick.
  final String? ours;

  /// The one they are already subscribed to, when it serves them. Then there is
  /// nothing to pick: no arrows and no search.
  final String? mine;
  final TourFind find;
  const RegistryScene({
    super.key,
    required this.moment,
    required this.hosts,
    required this.onAt,
    required this.find,
    this.ours,
    this.mine,
    this.busy = false,
  });

  @override
  State<RegistryScene> createState() => _RegistrySceneState();
}

class _RegistrySceneState extends State<RegistryScene>
    with SingleTickerProviderStateMixin {
  // Five on screen, never more.
  late final _roll = PageController(viewportFraction: 1 / 5);
  // One beat: a BSP sends, the light reaches the registry, the next beat writes it.
  late final _pulse = AnimationController(vsync: this)
    ..addListener(_beat)
    ..repeat(period: _period);
  Duration get _period =>
      Duration(milliseconds: widget.moment == 3 ? 2200 : 1500);
  final _r = math.Random();
  double _was = 0;
  int _from = 0, _written = 0;
  late final _book = [for (var i = 0; i < 4; i++) _entry()];

  Entry _entry([int? kind]) => Entry(
        _written,
        kind ?? (_written * 3) % 7,
        CurrentBackground.anyColor(math.Random(_written++ * 7 + 2)),
      );

  void _beat() {
    final v = _pulse.value, turned = v < _was;
    _was = v;
    if (!turned || widget.moment == 0) return;
    setState(() {
      _book.add(_entry());
      if (_book.length > 8) _book.removeAt(0);
      // The next one to send, among the five on screen.
      final mid = _page.round(),
          lo = math.max(0, mid - 2),
          hi = math.min(_hosts.length - 1, mid + 2);
      _from = lo + _r.nextInt(hi - lo + 1);
    });
  }

  int _at = 0;

  /// A friend's BSP found by search joins the end of the line if it was not on it.
  TourHost? _friend;
  List<TourHost> get _hosts => [...widget.hosts, if (_friend != null) _friend!];

  void _find(TourHost h) {
    if (!_hosts.any((o) => o.slug == h.slug)) setState(() => _friend = h);
    final i = _hosts.indexWhere((o) => o.slug == h.slug);
    // The line has to be longer before it can roll there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _roll.animateToPage(
        i,
        duration: Duration(milliseconds: 500 + 120 * (i - _at).abs()),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  int get _ours => math.max(
      0, _hosts.indexWhere((h) => h.slug == (widget.mine ?? widget.ours)));
  bool get _pick => widget.moment == 2 && widget.mine == null;

  @override
  void initState() {
    super.initState();
    if (widget.moment > 0) _show();
  }

  @override
  void didUpdateWidget(RegistryScene old) {
    super.didUpdateWidget(old);
    if (widget.moment != old.moment) {
      _pulse
        ..value = _was = 0
        ..repeat(period: _period);
      // Connecting is written too.
      if (widget.moment == 3) _book.add(_entry(-1));
    }
    final came = widget.moment != old.moment &&
            (widget.moment == 1 || widget.moment == 2) ||
        widget.moment == 2 && widget.mine != null && widget.mine != old.mine;
    // The same line with more known about it (who runs each) stays put.
    final other = !listEquals(
      [for (final h in widget.hosts) h.slug],
      [for (final h in old.hosts) h.slug],
    );
    if (other) _friend = null;
    if (came || (other && widget.moment > 0)) _show();
  }

  /// The line rolls by: first to its middle, then to the one we picked.
  Future<void> _show() async {
    await Future.delayed(const Duration(milliseconds: 750));
    if (!mounted || !_roll.hasClients) return;
    final to = widget.moment == 1 ? _hosts.length ~/ 2 : _ours;
    _roll.animateToPage(
      to,
      duration: Duration(milliseconds: 700 + 160 * (to - _at).abs()),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _roll.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _to(int i) => _roll.animateToPage(
        i.clamp(0, _hosts.length - 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    final m = widget.moment, linked = m == 3;
    final host = _hosts[_at.clamp(0, _hosts.length - 1)];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // The word is centred, not the lockup: the logo hangs off its left.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PhigitalLoadingWidget(
                  size: 28, pulse: true, showShadows: false),
              // From the second page on, the word is the registry itself.
              TweenAnimationBuilder(
                tween: Tween(end: m == 0 ? 0.0 : 1.0),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeInOutCubic,
                builder: (_, k, __) => TweenAnimationBuilder(
                  tween: Tween(end: const [42.0, 144.0, 66.0, 92.0][m]),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeInOutCubic,
                  builder: (_, h, __) => SizedBox(
                    width: 172 + 12 * k,
                    height: h,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (k < .5)
                          Opacity(
                            opacity: 1 - 2 * k,
                            child: Text(
                              'PublicOS',
                              // Its box has one width.
                              textScaler: TextScaler.noScaling,
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 4,
                                color: t.starkWhite,
                              ),
                            ),
                          ),
                        if (k > .5)
                          Positioned.fill(
                            child: Opacity(
                              opacity: 2 * k - 1,
                              child: RegistryBook(entries: _book, beat: _pulse),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 28 * 2.9 - 4),
            ],
          ),
        ),
        TourGrow(
          show: m > 0,
          ms: 900,
          child: Column(
            children: [
              _Wire(
                height: 30,
                pulse: _pulse,
                live: linked,
                from: linked ? .66 : .8,
                span: linked ? .33 : .2,
                on: true,
              ),
              SizedBox(
                height: 84,
                child: IgnorePointer(ignoring: !_pick, child: _line(t, m)),
              ),
              TourGrow(
                show: m > 1,
                child: Column(
                  children: [
                    _Wire(height: 22, pulse: _pulse, live: linked, from: .5),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: kPad),
                      child: TourGlass(
                        edge: linked
                            ? t.connectedAccent.withValues(alpha: .5)
                            : null,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: HostRow(
                            key: ValueKey(host.slug),
                            title: host.slug,
                            sub: host.line(w),
                            face: host.face(),
                            trailing: linked || host.slug == widget.mine
                                ? Icon(Icons.check_circle_rounded,
                                    color: t.connectedAccent)
                                : (host.door == TourDoor.open
                                    ? null
                                    : DoorTag(host.door)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TourGrow(
                show: linked,
                child: Column(
                  children: [
                    _Wire(height: 40, pulse: _pulse, live: linked, from: 0),
                    const TourFace(TourFace.you, size: 56),
                    const SizedBox(height: 6),
                    Text(
                      w.tourYou,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: t.starkWhite,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        AnimatedSize(
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            layoutBuilder: (now, old) => Stack(
              alignment: Alignment.topCenter,
              children: [
                for (final o in old)
                  Positioned(left: 0, right: 0, top: 0, child: o),
                if (now != null) now,
              ],
            ),
            child: Padding(
              key: ValueKey((m, m == 2 && widget.mine != null)),
              padding: const EdgeInsets.symmetric(horizontal: kPad),
              child: SizedBox(
                width: double.infinity,
                child: TourBody([
                  w.tourWhat,
                  w.tourRegistry,
                  widget.mine == null ? w.tourLives : w.tourLivesMine,
                  w.tourConnected
                ][m]),
              ),
            ),
          ),
        ),
        TourGrow(
          show: _pick && !widget.busy,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kPad, 26, kPad, 0),
            child: FriendSearch(bsp: true, find: widget.find, onPick: _find),
          ),
        ),
      ],
    );
  }

  Widget _line(GlassTokens t, int m) {
    final n = _hosts.length, linked = m == 3;
    Widget arrow(bool left) {
      final on = _pick && (left ? _at > 0 : _at < n - 1);
      return Align(
        alignment: left ? Alignment.centerLeft : Alignment.centerRight,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 250),
          opacity: on ? 1 : 0,
          child: IgnorePointer(
            ignoring: !on,
            child: IconButton(
              onPressed: () => _to(_at + (left ? -1 : 1)),
              icon: Icon(
                left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                size: 30,
                color: t.starkWhite,
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        // The line starts at the first and ends at the last.
        AnimatedBuilder(
          animation: Listenable.merge([_roll, _pulse]),
          builder: (_, __) => AnimatedOpacity(
            opacity: linked ? .25 : 1,
            duration: const Duration(milliseconds: 500),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _side),
              child: CustomPaint(
                  size: Size.infinite, painter: _LinePainter(_page, n)),
            ),
          ),
        ),
        // The way down through the one picked, which stays lit.
        Align(
          alignment: Alignment.topCenter,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            width: 2,
            height: m == 1 ? 42 : 84,
            color: linked
                ? t.connectedAccent.withValues(alpha: .7)
                : Colors.white.withValues(alpha: .35),
          ),
        ),
        if (!linked)
          Positioned.fill(
            left: _side,
            right: _side,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (_, __) => CustomPaint(
                painter: _Sent(_from - _page, (_pulse.value - .25) / .55,
                    t.connectedAccent),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _side),
          child: ScrollConfiguration(
            // A mouse can drag it too.
            behavior: const _Drag(),
            child: PageView.builder(
              controller: _roll,
              itemCount: n,
              onPageChanged: (i) {
                setState(() => _at = i);
                widget.onAt(_hosts[i]);
              },
              itemBuilder: (_, i) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _to(i),
                child: AnimatedBuilder(
                  animation: _roll,
                  builder: (_, __) {
                    final near = (1 - (_page - i).abs()).clamp(0.0, 1.0);
                    return AnimatedOpacity(
                      duration: const Duration(milliseconds: 500),
                      opacity: linked && i != _at ? .25 : 1,
                      child: Center(
                        child: OverflowBox(
                          maxWidth: 84,
                          maxHeight: 84,
                          // Until it is time to pick, they are all the same.
                          child: TweenAnimationBuilder(
                            tween: Tween(end: m == 1 ? 0.0 : 1.0),
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeInOutCubic,
                            builder: (_, k, __) => _Diamond(
                              near: near * k,
                              base: 34 - 8 * k,
                              lit: linked && i == _at,
                              sends: !linked && i == _from ? _pulse : null,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        arrow(true),
        arrow(false),
      ],
    );
  }

  double get _page => _roll.hasClients && _roll.position.haveDimensions
      ? _roll.page ?? 0
      : _at.toDouble();
}

/// Room for the arrows at each end of the line.
const _side = 34.0;

class _Drag extends MaterialScrollBehavior {
  const _Drag();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
  @override
  Widget buildScrollbar(_, Widget child, __) => child;
}

class _Diamond extends StatelessWidget {
  final double near, base;
  final bool lit;

  /// Set on the one that is sending: it glows as the light leaves.
  final Animation<double>? sends;
  const _Diamond(
      {required this.near, required this.base, required this.lit, this.sends});

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), s = base + 18 * near;
    return Stack(
      alignment: Alignment.center,
      children: [
        Transform.rotate(
          angle: math.pi / 4,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: s,
            height: s,
            decoration: BoxDecoration(
              color: Color.lerp(const Color(0xFF1C1C22), t.starkWhite, near),
              borderRadius: BorderRadius.circular(s * .26),
              border: Border.all(
                width: 1.5,
                color: lit
                    ? t.connectedAccent
                    : Colors.white.withValues(alpha: .3 * (1 - near)),
              ),
              boxShadow: [
                BoxShadow(
                  color: (lit ? t.connectedAccent : Colors.white).withValues(
                    alpha: lit ? .45 : .18 * near,
                  ),
                  blurRadius: lit ? 26 : 18,
                ),
              ],
            ),
          ),
        ),
        if (sends case final beat?)
          AnimatedBuilder(
            animation: beat,
            builder: (_, __) => Transform.rotate(
              angle: math.pi / 4,
              child: Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(s * .26),
                  border: Border.all(
                    width: 1.5,
                    color: t.connectedAccent.withValues(
                      alpha:
                          math.sin((beat.value / .6).clamp(0.0, 1.0) * math.pi),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Icon(
          Icons.dns_rounded,
          size: base * .5 + 8 * near,
          color: Color.lerp(t.textDim, t.background, near),
        ),
      ],
    );
  }
}

/// What a BSP sends: along the line to the middle, then up.
class _Sent extends CustomPainter {
  final double from, at;
  final Color accent;
  _Sent(this.from, this.at, this.accent);
  @override
  void paint(Canvas c, Size s) {
    if (at <= 0 || at >= 1) return;
    final mid = s.center(Offset.zero), side = from * s.width / 5;
    final gone = Curves.easeIn.transform(at) * (side.abs() + mid.dy);
    final p = gone < side.abs()
        ? mid + Offset(side - side.sign * gone, 0)
        : mid - Offset(0, gone - side.abs());
    c.drawCircle(p, 6, Paint()..color = accent.withValues(alpha: .3));
    c.drawCircle(p, 3.2, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_Sent o) => true;
}

class _LinePainter extends CustomPainter {
  final double page;
  final int n;
  _LinePainter(this.page, this.n);
  @override
  void paint(Canvas c, Size s) {
    final step = s.width / 5, mid = s.width / 2, y = s.height / 2;
    c.drawLine(
      Offset(math.max(0, mid - page * step), y),
      Offset(math.min(s.width, mid + (n - 1 - page) * step), y),
      Paint()
        ..color = Colors.white.withValues(alpha: .35)
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.page != page || o.n != n;
}

/// A piece of the line down from PublicOS. Live, a light climbs it.
class _Wire extends StatelessWidget {
  final double height, from, span;
  final Animation<double> pulse;
  final bool live, on;
  const _Wire({
    required this.height,
    required this.pulse,
    required this.live,
    required this.from,
    this.span = .33,
    this.on = false,
  });

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return SizedBox(
      width: 14,
      height: height,
      child: AnimatedBuilder(
        animation: pulse,
        builder: (_, __) => CustomPaint(
          painter: _WirePainter(
            live || on ? (pulse.value - from) / span : -1,
            live,
            t.connectedAccent,
          ),
        ),
      ),
    );
  }
}

class _WirePainter extends CustomPainter {
  final double at;
  final bool live;
  final Color accent;
  _WirePainter(this.at, this.live, this.accent);
  @override
  void paint(Canvas c, Size s) {
    final x = s.width / 2;
    c.drawLine(
      Offset(x, 0),
      Offset(x, s.height),
      Paint()
        ..color = live
            ? accent.withValues(alpha: .7)
            : Colors.white.withValues(alpha: .35)
        ..strokeWidth = 2,
    );
    if (at < 0 || at > 1) return;
    final p = Offset(x, s.height * (1 - at));
    c.drawCircle(p, 6, Paint()..color = accent.withValues(alpha: .3));
    c.drawCircle(p, 3.2, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_WirePainter o) => o.at != at || o.live != live;
}
