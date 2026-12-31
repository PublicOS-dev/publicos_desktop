import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/nft_image.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_core/publicos_core.dart';

const kPad = 32.0;

/// `**bold**` spans, as in the app's tour.
class TourBody extends StatelessWidget {
  final String text;
  final double size;
  final TextAlign align;
  const TourBody(this.text,
      {super.key, this.size = 15, this.align = TextAlign.start});

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final parts = text.split('**');
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(
              text: parts[i],
              style: i.isOdd
                  ? TextStyle(fontWeight: FontWeight.w700, color: t.starkWhite)
                  : null,
            ),
        ],
      ),
      textAlign: align,
      style: TextStyle(
          fontSize: size,
          height: 1.55,
          color: t.starkWhite.withValues(alpha: .74)),
    );
  }
}

/// Who is taking the tour: the one the scenes call "you".
class TourSelf extends InheritedWidget {
  final String name;
  final Contact? contact;

  /// Their starter kit's picture, while the account has none of its own.
  final String? kitPicture;

  const TourSelf({
    super.key,
    required this.name,
    this.contact,
    this.kitPicture,
    required super.child,
  });

  static TourSelf of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<TourSelf>()!;

  @override
  bool updateShouldNotify(TourSelf old) =>
      old.name != name ||
      old.contact != contact ||
      old.kitPicture != kitPicture;
}

/// A person's picture: [you], or one of the made-up neighbours.
class TourFace extends StatelessWidget {
  static const you = 'you';
  final String art;
  final double size;
  const TourFace(this.art, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    if (art == you) {
      final self = TourSelf.of(context), kit = self.kitPicture;
      if (kit == null) {
        return GlassContactIcon(
            contact: self.contact, size: size, decodeSize: 128);
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * .4),
        child: SizedBox.square(
            dimension: size, child: NftImage(url: kit, renderSize: 128)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .4),
      child: TourArt(art, width: size, height: size),
    );
  }
}

class TourArt extends StatelessWidget {
  final String name;
  final double? width, height;
  const TourArt(this.name, {super.key, this.width, this.height});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: height,
        child: SvgPicture.asset('assets/onboarding/art/$name.svg',
            fit: BoxFit.cover, excludeFromSemantics: true),
      );
}

/// A frosted card, so words stay readable over the moving background.
class TourGlass extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? edge;
  const TourGlass(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(14),
      this.edge});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            padding: padding,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: edge ?? Colors.white.withValues(alpha: .08)),
            ),
            child: child,
          ),
        ),
      );
}

class HostRow extends StatelessWidget {
  final String title, sub;
  final Widget face;
  final Widget? trailing;
  const HostRow({
    super.key,
    required this.title,
    required this.sub,
    required this.face,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return Row(
      children: [
        face,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: t.starkWhite),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: t.textDim),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
      ],
    );
  }
}

class GlassRow extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  const GlassRow(
      {super.key, required this.icon, required this.title, required this.sub});

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return TourGlass(
      child: Row(
        children: [
          Icon(icon, size: 20, color: t.connectedAccent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: t.starkWhite),
                ),
                const SizedBox(height: 2),
                Text(sub,
                    style: TextStyle(
                        fontSize: 13, height: 1.35, color: t.textDim)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Grows in when it arrives, so nothing around it jumps.
class TourGrow extends StatelessWidget {
  final bool show;
  final Widget child;
  final int ms;
  const TourGrow(
      {super.key, required this.show, required this.child, this.ms = 600});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: show ? 1 : 0),
        duration: Duration(milliseconds: ms),
        curve: Curves.easeInOutCubic,
        builder: (_, v, c) => v == 0
            ? const SizedBox(width: double.infinity)
            : ClipRect(
                clipper: _TallOnly(),
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: v,
                  child: Opacity(opacity: v, child: c),
                ),
              ),
        child: child,
      );
}

class _TallOnly extends CustomClipper<Rect> {
  @override
  Rect getClip(Size s) => Rect.fromLTRB(-60, 0, s.width + 60, s.height);
  @override
  bool shouldReclip(_) => false;
}

/// How far down its page a picture sits, so the next page can begin in the same place.
double topOf(GlobalKey picture, BuildContext scene) =>
    (picture.currentContext!.findRenderObject()! as RenderBox)
        .localToGlobal(Offset.zero, ancestor: scene.findRenderObject())
        .dy;

/// What a server answers to someone who wants in.
enum TourDoor { open, full, invite }

/// A BSP or an SSP, as the tour shows it.
class TourHost {
  final String slug, by, region;

  /// Where its rules are read. SSPs only.
  final String apiUrl;
  final Contact? owner;
  final String? ownerAddress;
  final TourDoor door;

  /// Past the point where the network starts to pay it: from there on, a
  /// private account is served only while it has a balance.
  final bool charges;

  const TourHost(
    this.slug, {
    this.by = '',
    this.region = '',
    this.apiUrl = '',
    this.owner,
    this.ownerAddress,
    this.door = TourDoor.open,
    this.charges = false,
  });

  Widget face({double size = 44}) =>
      GlassContactIcon(contact: owner, address: ownerAddress, size: size);

  /// "Run by ada · Germany", or as much of it as is known.
  String line(AppLocalizations l) => [
        if (by.isNotEmpty) '${l.tourRunBy} $by',
        if (region.isNotEmpty) regionName(l, region),
      ].join(' · ');
}

/// The countries our providers are in today; any other shows its code.
String regionName(AppLocalizations l, String code) => switch (code) {
      'US' => l.tourRegionUs,
      'DE' => l.tourRegionDe,
      'MX' => l.tourRegionMx,
      _ => code,
    };

List<String> tourEntries(AppLocalizations l) => [
      l.tourEntry1,
      l.tourEntry2,
      l.tourEntry3,
      l.tourEntry4,
      l.tourEntry5,
      l.tourEntry6,
      l.tourEntry7,
    ];
List<String> tourThings(AppLocalizations l) => [
      l.tourThing1,
      l.tourThing2,
      l.tourThing3,
      l.tourThing4,
      l.tourThing5,
      l.tourThing6,
    ];
List<String> tourWays(AppLocalizations l) =>
    [l.tourWay1, l.tourWay2, l.tourWay3];
List<String> tourWayTexts(AppLocalizations l) =>
    [l.tourWayText1, l.tourWayText2, l.tourWayText3];

/// Sent while something on the page is being typed or read: the page keeps its
/// size, and scrolls if it has to.
class TourHold extends Notification {
  final bool on;
  const TourHold(this.on);
}

/// Draws a page as large as it fits in [height], down to [floor]. Past that it
/// is taller than the screen, and whoever holds it scrolls.
class TourFit extends SingleChildRenderObjectWidget {
  final double height, floor;
  final bool hold;
  const TourFit({
    super.key,
    required this.height,
    this.floor = .74,
    this.hold = false,
    required super.child,
  });

  @override
  RenderTourFit createRenderObject(BuildContext context) =>
      RenderTourFit(height, floor, hold);

  @override
  void updateRenderObject(BuildContext context, RenderTourFit renderObject) =>
      renderObject
        ..height = height
        ..floor = floor
        ..hold = hold;
}

class RenderTourFit extends RenderProxyBox {
  RenderTourFit(this._height, this._floor, this._hold);
  double _height, _floor;
  bool _hold;
  double _k = 1;

  /// How much smaller than life the page is.
  double get scale => _k;

  set height(double v) {
    if (v == _height) return;
    _height = v;
    markNeedsLayout();
  }

  set floor(double v) {
    if (v == _floor) return;
    _floor = v;
    markNeedsLayout();
  }

  set hold(bool v) {
    if (v == _hold) return;
    _hold = v;
    markNeedsLayout();
  }

  Matrix4 get _m => Matrix4.diagonal3Values(_k, _k, 1);

  @override
  void performLayout() {
    final c = child!, w = constraints.maxWidth;
    if (!_hold) {
      c.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
      _k = (_height / c.size.height).clamp(_floor, 1.0);
    }
    void lay() => c.layout(
          BoxConstraints(
              minWidth: w / _k, maxWidth: w / _k, minHeight: _height / _k),
          parentUsesSize: true,
        );
    lay();
    // Pictures as wide as the page grow back as it shrinks.
    for (var i = 0;
        i < 12 && !_hold && _k > _floor && c.size.height * _k > _height + .5;
        i++) {
      _k = (_height / c.size.height).clamp(_floor, 1.0);
      lay();
    }
    size = Size(w, c.size.height * _k);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.multiply(_m);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _m,
        position: position,
        hitTest: (r, p) => child!.hitTest(r, position: p),
      );

  @override
  void paint(PaintingContext context, Offset offset) {
    layer = context.pushTransform(needsCompositing, offset, _m, super.paint,
        oldLayer: layer as TransformLayer?);
  }
}
