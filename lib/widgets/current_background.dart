import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// "Current": water running left to right. Every planet leans towards the stream,
/// which sways a little; the pointer pulls, swirls and drags the ones near it.
/// Motion counted in frames of 1/60 s, with
/// the pointer at half its force.
class CurrentBackground extends StatefulWidget {
  /// 1 is the full show; lower dims the middle, where the words are.
  final double energy;

  /// What sits on top. It goes in here so the pointer is felt through it.
  final Widget child;

  const CurrentBackground({super.key, this.energy = 1, required this.child});

  static const ground = Color(0xFF08080C);

  /// How strong everything on it is drawn: it stays behind the words.
  static const strength = .5;

  /// A random hue that never comes out darker or louder than its neighbour.
  static Color anyColor(math.Random r) => _oklch(.70 + r.nextDouble() * .10,
      .11 + r.nextDouble() * .05, r.nextDouble() * 360);

  @override
  State<CurrentBackground> createState() => _CurrentBackgroundState();
}

Color _oklch(double L, double c, double hue) {
  final h = hue * math.pi / 180, a = c * math.cos(h), b = c * math.sin(h);
  double cube(double v) => v * v * v;
  final l = cube(L + .3963377774 * a + .2158037573 * b),
      m = cube(L - .1055613458 * a - .0638541728 * b),
      s = cube(L - .0894841775 * a - 1.291485548 * b);
  double g(double v) => (v <= .0031308
              ? 12.92 * v
              : 1.055 * math.pow(math.max(v, 0), 1 / 2.4) - .055)
          .clamp(
        0.0,
        1.0,
      );
  return Color.from(
    alpha: 1,
    red: g(4.0767416621 * l - 3.3077115913 * m + .2309699292 * s),
    green: g(-1.2684380046 * l + 2.6097574011 * m - .3413193965 * s),
    blue: g(-.0041960863 * l - .7034186147 * m + 1.707614701 * s),
  );
}

double _smooth(double t) {
  t = t.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

class _Moon {
  final double d, a, w, s;
  final Color c;
  _Moon(this.d, this.a, this.w, this.s, this.c);
}

const _tail = 29;

class CurrentPlanet {
  double x, y, px, py, vx, vy;
  final double s, tilt, rot, phase;
  final Color c;

  /// How near it is: its planet, moons and tail are all drawn at this strength.
  final double near;

  /// Its share of the stream's speed, and of the pointer's pull.
  final double pace;
  final moons = <_Moon>[];
  final tx = Float32List(_tail), ty = Float32List(_tail);
  int n = 0;

  /// How many points were dropped, so a dash keeps its place.
  int gone = 0;

  /// 0 unseen, 1 fully there. [to] is where it is reborn once it has faded.
  double life = 1;
  Offset? to;
  CurrentPlanet(this.x, this.y, this.vx, this.vy, this.s, this.tilt, this.rot,
      this.phase, this.c, this.near, this.pace)
      : px = x,
        py = y;

  double get r => s / 2;

  /// How far up or down it is moving over, and how much of that is done, 0 to 1.
  double over = 0, turn = 1;

  /// Placed anew, with its tail already behind it.
  void settle() {
    for (var k = 0; k < _tail; k++) {
      final back = (_tail - 1 - k) * CurrentField.every;
      tx[k] = x - vx * back;
      ty[k] = y - vy * back;
    }
    n = _tail;
  }
}

class CurrentField {
  static const m = 120.0, frame = 1 / 60, every = 5;
  static const _force = .5, _mass = 680.0, _radius = 115.0;
  final double w, h, bw, bh;
  final planets = <CurrentPlanet>[];
  double handOn = 0, t = 0, acc = 0, _nextTurn = 0;
  bool handHere = false;
  Offset handAt = Offset.zero, handV = Offset.zero;
  int tick = 0;

  static const _cell = 75.0;
  late final int _cols = (bw / _cell).round(), _rows = (bh / _cell).round();
  late final _count = Int32List(_cols * _rows),
      _near = Int32List(_cols * _rows);
  final math.Random _r;

  /// Small ones are far, so faint and slow, and now and then one moves over.
  /// With one speed for all [_refill] sorts them into lanes in minutes.
  CurrentField(this.w, this.h, math.Random r)
      : bw = w + 2 * m,
        bh = h + 2 * m,
        _r = r {
    final n = ((w * h / 4250).clamp(92, 480) * bw * bh / (w * h))
        .round()
        .clamp(60, 700);
    for (var i = 0; i < n; i++) {
      // One depth decides it all: far is small, faint and slow.
      final z = math.pow(r.nextDouble(), 1.8).toDouble(), s = 3.5 + z * 14;
      final near = .28 + .72 * math.pow(z, .7), pace = .4 + .9 * z;
      final speed = (.65 + (10 - s / 2) * .08 + r.nextDouble() * .45) * pace;
      final angle = -.22 + (r.nextDouble() - .5) * .25;
      final o = CurrentPlanet(
        r.nextDouble() * bw - m,
        r.nextDouble() * bh - m,
        math.cos(angle) * speed,
        math.sin(angle) * speed,
        s,
        .45 + r.nextDouble() * .5,
        r.nextDouble() * 2 * math.pi,
        r.nextDouble() * 2 * math.pi,
        CurrentBackground.anyColor(r),
        near,
        pace,
      );
      if (s > 6) {
        var d = s * .78 + 4;
        for (var k = r.nextDouble() < .45 ? 2 : 1; k > 0; k--) {
          o.moons.add(
            _Moon(
              d,
              r.nextDouble() * 2 * math.pi,
              (.5 + r.nextDouble() * .7) * (r.nextBool() ? 1 : -1),
              math.max(2.4, s * (.24 + r.nextDouble() * .14)),
              CurrentBackground.anyColor(r),
            ),
          );
          d += 4 + s * .32;
        }
      }
      planets.add(o);
    }
    // The near ones pass in front.
    planets.sort((a, b) => a.near.compareTo(b.near));
    // Tails are already there when it opens.
    for (var i = 0; i < 160; i++) {
      step();
    }
  }

  int _cellOf(double x, double y) =>
      ((y + m) / bh * _rows).floor().clamp(0, _rows - 1) * _cols +
      ((x + m) / bw * _cols).floor().clamp(0, _cols - 1);

  /// The pointer gathers planets and leaves gaps behind, so the emptiest
  /// place gets one from the fullest: it fades there and is reborn here.
  void _refill() {
    _count.fillRange(0, _count.length, 0);
    for (final n in planets) {
      _count[_cellOf(n.to?.dx ?? n.x, n.to?.dy ?? n.y)]++;
    }
    var low = 0, high = 0;
    final from = _r.nextInt(_count.length);
    for (var j = 0; j < _count.length; j++) {
      final c = (from + j) % _count.length, cx = c % _cols, cy = c ~/ _cols;
      var sum = _count[c];
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          sum += _count[(cy + dy) % _rows * _cols + (cx + dx) % _cols];
        }
      }
      _near[c] = sum;
      if (j == 0 || sum < _near[low]) low = c;
      if (j == 0 || sum > _near[high]) high = c;
    }
    final mean = planets.length / _count.length * 10;
    if (_near[low] > mean * .55 || _near[high] < mean * 1.2) return;
    CurrentPlanet? pick;
    var seen = 0;
    for (final n in planets) {
      if (n.to != null ||
          n.life < 1 ||
          n.turn < 1 ||
          _cellOf(n.x, n.y) != high) {
        continue;
      }
      if (_r.nextInt(++seen) == 0) pick = n;
    }
    pick?.to = Offset(
      (low % _cols + _r.nextDouble()) * bw / _cols - m,
      (low ~/ _cols + _r.nextDouble()) * bh / _rows - m,
    );
  }

  static const _turnTime = 3.5;

  /// One that is well inside moves over, up or down.
  void _moveOver() {
    if (t < _nextTurn) return;
    _nextTurn = t + 1.5 + _r.nextDouble() * 2.5;
    CurrentPlanet? pick;
    var seen = 0;
    for (final n in planets) {
      if (n.to != null || n.life < 1 || n.turn < 1) continue;
      if (n.x < 0 || n.x > w * .8 || n.y < 0 || n.y > h) continue;
      if (_r.nextInt(++seen) == 0) pick = n;
    }
    if (pick == null) return;
    final far = (110 + _r.nextDouble() * 60) * pick.pace;
    final up = pick.y > h - far || (pick.y > far && _r.nextBool());
    pick
      ..over = up ? -far : far
      ..turn = 0;
  }

  double _flowX(CurrentPlanet n) => (.72 + n.r * .025) * n.pace;
  double _flowY(CurrentPlanet n) =>
      math.sin(n.y * .0045 + t * .72 + n.phase) * .24 * n.pace - .08 * n.pace;

  void step() {
    t += frame;
    final keep = ++tick % every == 0;
    if (keep) _refill();
    _moveOver();
    handV *= .85;
    handOn += ((handHere ? 1 : 0) - handOn) * .08;
    final hand = _force * handOn;
    for (final n in planets) {
      n.px = n.x;
      n.py = n.y;
      final to = n.to;
      if (to == null) {
        n.life = math.min(1, n.life + frame / 1.2);
      } else if ((n.life -= frame / .7) <= 0) {
        n
          ..life = 0
          ..to = null
          ..x = to.dx
          ..y = to.dy
          ..px = to.dx
          ..py = to.dy;
        n
          ..vx = _flowX(n)
          ..vy = _flowY(n)
          ..settle();
      }

      var ax = (_flowX(n) - n.vx) * .014, ay = (_flowY(n) - n.vy) * .014;
      if (n.turn < 1) {
        n.turn += frame / _turnTime;
        final u = math.min(1.0, n.turn);
        ay += n.over * 6 * u * (1 - u) * frame / _turnTime * .014;
      }
      final f = hand * n.pace;
      if (f > .005) {
        final dx = handAt.dx - n.x, dy = handAt.dy - n.y;
        final sq = dx * dx + dy * dy + 280, d = math.sqrt(sq);
        if (d < _radius) {
          final near = 1 - d / _radius, nx = dx / d, ny = dy / d;
          final pull = f * _mass / sq * near * (.35 + 6 / (n.r + 3)),
              swirl = pull * .45;
          // Right under the finger they are held off a little.
          final push = d < 22 ? f * (22 - d) * .028 : 0.0;
          ax += nx * (pull - push) - ny * swirl + handV.dx * near * .032 * f;
          ay += ny * (pull - push) + nx * swirl + handV.dy * near * .032 * f;
        }
      }
      n.vx += ax;
      n.vy += ay;
      final speed = math.sqrt(n.vx * n.vx + n.vy * n.vy);
      if (speed > 4.4) {
        n.vx *= 4.4 / speed;
        n.vy *= 4.4 / speed;
      }
      n.x += n.vx;
      n.y += n.vy;

      if (keep) {
        if (n.n == _tail) {
          n.tx.setRange(0, _tail - 1, n.tx, 1);
          n.ty.setRange(0, _tail - 1, n.ty, 1);
          n.n--;
          n.gone++;
        }
        n.tx[n.n] = n.x;
        n.ty[n.n] = n.y;
        n.n++;
      }
      // It leaves once the end of its tail is out too.
      final ox = n.n > 0 ? n.tx[0] : n.x, oy = n.n > 0 ? n.ty[0] : n.y;
      final x = n.x > w + m && ox > w
          ? -m * .6
          : n.x < -m && ox < 0
              ? w + m * .6
              : n.x;
      final y = n.y > h + m && oy > h
          ? -m * .6
          : n.y < -m && oy < 0
              ? h + m * .6
              : n.y;
      if (x != n.x || y != n.y) {
        n.x = n.px = x;
        n.y = n.py = y;
        n.settle();
      }
    }
  }
}

class _CurrentBackgroundState extends State<CurrentBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick)..start();
  final _tick = ValueNotifier(0);
  CurrentField? _f;
  Duration _last = Duration.zero;
  late double _energy = widget.energy;
  double _still = 0;
  bool _down = false;

  void _onTick(Duration now) {
    final f = _f;
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .1);
    _last = now;
    if (f == null) return;
    // A mouse left lying still lets go too; a finger held down does not.
    if (f.handHere && !_down && (_still += dt) > 4) f.handHere = false;
    _energy += (widget.energy - _energy) * (1 - math.exp(-dt * 2.5));
    f.acc += dt;
    while (f.acc >= CurrentField.frame) {
      f.step();
      f.acc -= CurrentField.frame;
    }
    _tick.value++;
  }

  @override
  void initState() {
    super.initState();
    _ticker;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  void _hand(Offset? p, {bool down = false}) {
    _down = down;
    _still = 0;
    final f = _f;
    if (f == null) return;
    if (p != null) {
      f.handV = f.handHere ? p - f.handAt : Offset.zero;
      f.handAt = p;
    }
    f.handHere = p != null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final f = _f;
        // The keyboard makes the box shorter: keep the same field then.
        if (f == null || f.w != box.maxWidth || f.h < box.maxHeight) {
          _f = CurrentField(box.maxWidth, box.maxHeight, math.Random());
        }
        return MouseRegion(
          opaque: false,
          onExit: (_) => _hand(null),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) => _hand(e.localPosition, down: true),
            onPointerMove: (e) => _hand(e.localPosition, down: true),
            onPointerHover: (e) => _hand(e.localPosition),
            onPointerUp: (e) => _hand(null),
            onPointerCancel: (e) => _hand(null),
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                      painter: _CurrentPainter(_f!, () => _energy, _tick)),
                ),
                widget.child,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CurrentPainter extends CustomPainter {
  final CurrentField f;
  final double Function() energy;
  _CurrentPainter(this.f, this.energy, Listenable tick) : super(repaint: tick);

  static final _pos = Float32List(65532 * 2);
  static final _col = Int32List(65532);
  static final _idx = Uint16List(65532 * 5);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
        Offset.zero & size, Paint()..color = CurrentBackground.ground);
    final e = energy();
    // Quieter behind the words.
    double quiet(double y) {
      final k = _smooth(((y - f.h * .47).abs() / (f.h * .5) - .5) / .5);
      final low = ui.lerpDouble(.10, .38, e)!, high = ui.lerpDouble(.55, 1, e)!;
      return low + (high - low) * k;
    }

    final a = f.acc / CurrentField.frame;
    var v = 0, i = 0;
    void put(double x, double y, int c) {
      _pos[v * 2] = x;
      _pos[v * 2 + 1] = y;
      _col[v++] = c;
    }

    // One mesh holds about 540 tails; a big window has more than that.
    void flush() {
      if (i == 0) return;
      final mesh = ui.Vertices.raw(
        VertexMode.triangles,
        Float32List.sublistView(_pos, 0, v * 2),
        colors: Int32List.sublistView(_col, 0, v),
        indices: Uint16List.sublistView(_idx, 0, i),
      );
      canvas.drawVertices(mesh, BlendMode.dst, Paint());
      mesh.dispose();
      v = i = 0;
    }

    final seen = <(CurrentPlanet, double, double, double, double)>[];
    for (final n in f.planets) {
      final x = n.px + (n.x - n.px) * a, y = n.py + (n.y - n.py) * a;
      final ox = n.n > 0 ? n.tx[0] : x, oy = n.n > 0 ? n.ty[0] : y;
      if (math.max(x, ox) < -40 ||
          math.min(x, ox) > f.w + 40 ||
          math.max(y, oy) < -40 ||
          math.min(y, oy) > f.h + 40) {
        continue;
      }
      final q = quiet(y) * n.near * CurrentBackground.strength,
          life = _smooth(n.life);
      seen.add((n, x, y, q, life));
      final len = n.n;
      if (len < 3) continue;
      if (v + (len + 1) * 4 > 65000) flush();
      final rgb = n.c.toARGB32() & 0xFFFFFF;
      // Dashes that stay where they were drawn, fading towards the end.
      for (var k = 0; k <= len; k++) {
        final pa = math.max(0, k - 1),
            pe = math.min(len - 1, k + 1),
            last = k == len;
        final cx = last ? x : n.tx[k], cy = last ? y : n.ty[k], u = k / len;
        final ex = (k < len - 1 ? n.tx[pe] : x) - n.tx[pa],
            ey = (k < len - 1 ? n.ty[pe] : y) - n.ty[pa];
        final l = math.max(.001, math.sqrt(ex * ex + ey * ey));
        final nx = -ey / l, ny = ex / l, h = .25 + n.s * .025, o = h + .9;
        final c =
            ((u * .95 * q * life * 255).round().clamp(0, 255) << 24) | rgb;
        put(cx + nx * o, cy + ny * o, rgb);
        put(cx + nx * h, cy + ny * h, c);
        put(cx - nx * h, cy - ny * h, c);
        put(cx - nx * o, cy - ny * o, rgb);
        if (last) continue;
        if ((n.gone + k) % 4 > 1) continue;
        for (var b = v - 4; b < v - 1; b++) {
          _idx[i++] = b;
          _idx[i++] = b + 1;
          _idx[i++] = b + 4;
          _idx[i++] = b + 1;
          _idx[i++] = b + 5;
          _idx[i++] = b + 4;
        }
      }
    }
    flush();

    final p = Paint();
    // A planet is the logo's rounded square, never a circle.
    // Dimmed by its colour, not by transparency: its own tail must not show through.
    void square(
        double x, double y, double s, Color c, double lit, double life) {
      p.color = Color.lerp(
        CurrentBackground.ground,
        c,
        lit.clamp(0.0, 1.0),
      )!
          .withValues(alpha: life);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: s, height: s),
          Radius.circular(s * .43),
        ),
        p,
      );
    }

    for (final (n, x, y, q, life) in seen) {
      final cs = math.cos(n.rot), sn = math.sin(n.rot);
      void moons(bool front) {
        for (final m in n.moons) {
          final an = m.a + m.w * f.t;
          if ((math.sin(an) > 0) != front) continue;
          final u = math.cos(an) * m.d, w = math.sin(an) * m.d * n.tilt;
          square(
            x + u * cs - w * sn - (n.vx * 1.2).clamp(-5, 5),
            y + u * sn + w * cs - (n.vy * 1.2).clamp(-5, 5),
            m.s,
            m.c,
            .95 * q,
            life,
          );
        }
      }

      moons(false);
      square(x, y, n.s, n.c, .95 * q, life);
      moons(true);
    }
  }

  @override
  bool shouldRepaint(_CurrentPainter old) => old.f != f;
}
