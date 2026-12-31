import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/current_background.dart';
import 'package:publicos_desktop/widgets/nft_image.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pages.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/pixel_confetti.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// The citizen kit, for a citizen who has not opened it: offered on every start
/// until they do, over the app. Answers once it is closed.
Future<void> offerGift(BuildContext context) async {
  final hex = PublicOS.myPublicosAddress;
  if (hex == null || hex.isEmpty) return;
  try {
    final me = EthereumAddress.fromHex(hex);
    final waiting = await Future(() async =>
            await PublicOSAccounts.isCitizen(me) &&
            await PublicOSCitizenKit.isKitMinted(me) == false)
        .timeout(const Duration(seconds: 8));
    if (!waiting || !context.mounted) return;
    await Navigator.of(context, rootNavigator: true)
        .push(PageRouteBuilder<void>(
      pageBuilder: (ctx, _, __) => Scaffold(
        backgroundColor: CurrentBackground.ground,
        body: CurrentBackground(
          energy: .35,
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: GiftScreen(onClose: () => Navigator.of(ctx).pop()),
              ),
            ),
          ),
        ),
      ),
      transitionsBuilder: (_, a, __, child) =>
          FadeTransition(opacity: a, child: child),
      transitionDuration: const Duration(milliseconds: 400),
    ));
  } catch (e) {
    Log.d('Gift', 'Not offered: $e');
  }
}

/// The citizen's gift: thirteen closed pieces that turn over once it is minted.
class GiftScreen extends StatefulWidget {
  final VoidCallback onClose;

  /// In the tour, the page before it.
  final VoidCallback? onBack;

  /// Opens it without minting, for the replay.
  final bool preview;
  const GiftScreen(
      {super.key, required this.onClose, this.onBack, this.preview = false});
  @override
  State<GiftScreen> createState() => _GiftScreenState();
}

class _GiftScreenState extends State<GiftScreen>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1700));
  bool _busy = false, _open = false, _failed = false;
  Map<int, String> _art = const {};
  late final Future<void> _painted = _paint();

  EthereumAddress? get _me {
    final hex = PublicOS.myPublicosAddress;
    return hex == null || hex.isEmpty ? null : EthereumAddress.fromHex(hex);
  }

  @override
  void initState() {
    super.initState();
    _painted;
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  /// The kit draws itself before it exists, so the reveal has nothing to wait for.
  Future<void> _paint() async {
    final me = _me;
    if (me == null) return;
    try {
      final art = await PublicOSCitizenKit.previewAllArt(me);
      if (mounted) setState(() => _art = art);
    } catch (e) {
      Log.e('Gift', 'Art did not load: $e');
    }
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    var ok = widget.preview;
    if (ok) {
      await Future.delayed(const Duration(milliseconds: 1300));
    } else {
      try {
        final me = _me!;
        if (await PublicOSCitizenKit.isKitMinted(me) != true) {
          await PublicOSCitizenKit.mintKit(me);
        }
        ok = await PublicOSCitizenKit.isKitMinted(me) == true;
      } catch (e) {
        Log.e('Gift', 'Mint failed: $e');
      }
    }
    if (ok) {
      await _painted.timeout(const Duration(seconds: 6), onTimeout: () {});
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _open = ok;
      _failed = !ok;
    });
    if (ok) _turn.forward();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                  widget.onBack == null ? kPad : 0, 12, 16, 8),
              child: Row(
                children: [
                  if (widget.onBack != null)
                    IconButton(
                      tooltip:
                          MaterialLocalizations.of(context).backButtonTooltip,
                      onPressed: widget.onBack,
                      icon: Icon(Icons.arrow_back_rounded, color: t.starkWhite),
                    ),
                  Expanded(
                    child: Text(
                      w.tourGiftTitle,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: t.starkWhite,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onClose,
                    icon: Icon(Icons.close_rounded, color: t.textDim),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: kPad),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          LayoutBuilder(
                            builder: (_, b) => _kit(math.min(
                                b.maxWidth, (box.maxHeight - 110) * .74)),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            child: TourBody(_open
                                ? w.tourGiftOpen
                                : (_failed
                                    ? w.tourGiftFailed
                                    : w.tourGiftClosed)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kPad),
              child: SizedBox(
                  width: double.infinity,
                  child: TourButton(
                    label: _open
                        ? w.tourDone
                        : (_busy ? w.tourOpening : w.tourOpen),
                    solid: true,
                    onTap: _open ? widget.onClose : (_busy ? null : _go),
                  )),
            ),
            const SizedBox(height: 32),
          ],
        ),
        if (_open)
          Positioned.fill(
            child: IgnorePointer(
              child: PixelConfetti(colors: kitColors(_art)),
            ),
          ),
      ],
    );
  }

  /// The thirteen pieces: banner, picture, wide, tall and nine cards.
  Widget _kit(double width) {
    const gap = 6.0;
    final c = (width - 3 * gap) / 4;
    double at(int n) => n * (c + gap);
    double span(int n) => n * c + (n - 1) * gap;
    final tiles = <(double, double, double, double)>[
      (0, 0, span(3), c), // banner
      (at(3), 0, c, c), // picture
      (0, at(1), span(4), c), // wide
      (at(3), at(2), c, span(3) + 0), // tall
      for (var i = 0; i < 9; i++) (at(i % 3), at(2 + i ~/ 3), c, c),
    ];
    return SizedBox(
      width: width,
      height: at(5) - gap,
      child: AnimatedBuilder(
        animation: _turn,
        builder: (_, __) => Stack(
          children: [
            for (final (i, r) in tiles.indexed)
              Positioned(
                left: r.$1,
                top: r.$2,
                width: r.$3,
                height: r.$4,
                child: Builder(
                  builder: (_) {
                    final v = Curves.easeInOutCubic.transform(
                      ((_turn.value - i * .045) / .4).clamp(0.0, 1.0),
                    );
                    final front = v > .5;
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, .0012)
                        ..rotateY((front ? v - 1 : v) * math.pi),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: front
                            ? SizedBox(
                                width: r.$3,
                                height: r.$4,
                                child: switch (_art[i]) {
                                  final url? => NftImage(url: url),
                                  null =>
                                    const ColoredBox(color: Color(0xFF24242B)),
                                },
                              )
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1C1C22),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: .14)),
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.redeem_rounded,
                                    size: 20,
                                    color: Colors.white.withValues(alpha: .35),
                                  ),
                                ),
                              ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The kit's own colours, read straight out of its SVGs.
///
/// **The burst is made of the gift.** Picking festive colours by hand would be
/// a second palette competing with the one the user was just given — and the
/// citizen kit draws from 2,048 of them, so any fixed choice clashes with most
/// of the collection. Reading the art means the confetti always matches the
/// exact kit on screen, with no coordination needed between the two.
///
/// Drops the extremes: the near-black ground and the near-white paper are the
/// two colours the tiles are *mostly* made of, so keeping them would give a
/// burst that reads as grey static against a dark page.
List<Color> kitColors(Map<int, String>? art) {
  if (art == null || art.isEmpty) return const [];
  final seen = <int>{};
  // A few tiles is plenty — one kit shares a palette across all of them, and
  // decoding thirteen SVGs to find the same six colours would be waste.
  for (final uri in art.values.take(4)) {
    final svg = _decodeDataSvg(uri);
    if (svg == null) continue;
    for (final m in RegExp(r'#([0-9a-fA-F]{6})').allMatches(svg)) {
      final rgb = int.tryParse(m.group(1)!, radix: 16);
      if (rgb == null) continue;
      final c = Color(0xFF000000 | rgb);
      final l = c.computeLuminance();
      if (l < 0.06 || l > 0.96) continue;
      seen.add(0xFF000000 | rgb);
      if (seen.length >= 6) break;
    }
    if (seen.length >= 6) break;
  }
  return seen.map(Color.new).toList();
}

/// Pull the SVG text out of a `data:image/svg+xml;base64,…` URI.
String? _decodeDataSvg(String uri) {
  try {
    final i = uri.indexOf(',');
    if (i < 0) return null;
    final payload = uri.substring(i + 1);
    if (!uri.substring(0, i).contains('base64')) return Uri.decodeFull(payload);
    return utf8.decode(base64.decode(payload));
  } catch (_) {
    return null;
  }
}
