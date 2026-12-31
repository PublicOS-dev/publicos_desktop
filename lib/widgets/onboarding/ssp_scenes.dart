import 'package:flutter/material.dart';
import 'package:publicos_desktop/widgets/contact_banner.dart';
import 'package:publicos_desktop/widgets/nft_image.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/onboarding/friend_search.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pages.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/ssp_inside.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

double _part(double v, double from, double to) =>
    Curves.easeOutCubic.transform(((v - from) / (to - from)).clamp(0.0, 1.0));

/// The one we picked for you, or the one your friend runs.
class SubscribeScene extends StatelessWidget {
  final bool citizen;
  final TourHost host;
  final bool done;

  /// It already was theirs when they got here.
  final bool before;

  /// What a private account pays, once known.
  final String? price;

  /// Signed up, but it works only once OX is deposited: what a month costs.
  final String? needs;

  /// Pays it from their wallet, when there is something in it.
  final VoidCallback? onDeposit;
  final TourFind find;
  final bool busy;
  final ValueChanged<TourHost> onPick;
  const SubscribeScene({
    super.key,
    required this.citizen,
    required this.host,
    required this.done,
    required this.busy,
    required this.onPick,
    required this.find,
    this.before = false,
    this.price,
    this.needs,
    this.onDeposit,
  });
  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    final open = !busy && !done;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSwitcher(
            layoutBuilder: (now, old) => Stack(
                alignment: Alignment.centerLeft,
                children: [...old, if (now != null) now]),
            duration: const Duration(milliseconds: 300),
            child: Text(
              done
                  ? (before ? w.tourSubToYours : w.tourSubscribed)
                  : w.tourSubTo,
              key: ValueKey(done),
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: t.starkWhite),
            ),
          ),
          const SizedBox(height: 14),
          TourGlass(
            padding: const EdgeInsets.all(16),
            edge: done ? t.connectedAccent.withValues(alpha: .6) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: HostRow(
                    key: ValueKey(host.slug),
                    title: host.slug,
                    sub: host.line(w),
                    face: host.face(),
                    trailing: done
                        ? Icon(Icons.check_circle_rounded,
                            color: t.connectedAccent)
                        : null,
                  ),
                ),
                TourGrow(
                  show: open,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Container(
                            height: 1,
                            color: Colors.white.withValues(alpha: .1)),
                      ),
                      if (citizen || price != null)
                        Text(
                          citizen
                              ? w.tourCitizenCost
                              : w.tourPrivateCost(price!),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.starkWhite,
                          ),
                        ),
                    ],
                  ),
                ),
                // Once you subscribe, it opens.
                TourGrow(
                  show: !open,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: SspInside(owner: host, done: done),
                    ),
                  ),
                ),
              ],
            ),
          ),
          TourGrow(
            show: done,
            child: Padding(
              padding: const EdgeInsets.only(top: 24),
              child: SizedBox(
                  width: double.infinity,
                  child: TourBody(needs == null
                      ? (before ? w.tourSettledMine : w.tourSettled)
                      : (onDeposit == null
                          ? w.tourNeedsOx(needs!)
                          : w.tourDeposit(needs!)))),
            ),
          ),
          TourGrow(
            show: done && needs != null && onDeposit != null,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: SizedBox(
                width: double.infinity,
                child: TourButton(
                  label: w.tourDepositGo,
                  solid: true,
                  onTap: onDeposit,
                ),
              ),
            ),
          ),
          TourGrow(
            show: open,
            child: Padding(
              padding: const EdgeInsets.only(top: 34),
              child: FriendSearch(bsp: false, find: find, onPick: onPick),
            ),
          ),
        ],
      ),
    );
  }
}

/// The profile fills itself: banner, picture, name, cards.
class ProfileScene extends StatefulWidget {
  /// Null for an account that already had a profile: we show that one.
  final Map<int, String>? kit;
  const ProfileScene({super.key, required this.kit});
  @override
  State<ProfileScene> createState() => _ProfileSceneState();
}

class _ProfileSceneState extends State<ProfileScene>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600))
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static const _bare = ColoredBox(color: Color(0xFF24242B));

  Widget _piece(int i) {
    final url = widget.kit?[i];
    return url == null ? _bare : NftImage(url: url, fallback: _bare);
  }

  Widget _banner(BuildContext context) => widget.kit == null
      ? ContactBanner(contact: TourSelf.of(context).contact, fallback: _bare)
      : _piece(1);

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    Widget come(double from, Widget child, {Offset by = const Offset(0, 26)}) {
      final v = _part(_c.value, from, from + .28);
      return Opacity(
        opacity: v,
        child: Transform.translate(offset: by * (1 - v), child: child),
      );
    }

    Widget card(int piece, double wd, double h) => ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(width: wd, height: h, child: _piece(piece)),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Container(
              constraints: const BoxConstraints(maxWidth: 326),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF121217),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: .14)),
              ),
              child: LayoutBuilder(
                builder: (_, box) {
                  // One tall card beside a wide one and two squares, on a 4 by 3 grid.
                  const gap = 8.0;
                  final cell = (box.maxWidth - 28 - 3 * gap) / 4;
                  return Column(
                    children: [
                      SizedBox(
                        height: 132,
                        child: Stack(
                          children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 0,
                              height: 100,
                              child: come(0, _banner(context),
                                  by: const Offset(0, -30)),
                            ),
                            Positioned(
                              left: 14,
                              top: 64,
                              child: come(
                                .16,
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF121217),
                                    borderRadius: BorderRadius.circular(28),
                                  ),
                                  child: const TourFace(TourFace.you, size: 62),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 94,
                              right: 14,
                              top: 105,
                              child: come(
                                .26,
                                Text(
                                  TourSelf.of(context).name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 20,
                                    height: 1.2,
                                    fontWeight: FontWeight.w800,
                                    color: t.starkWhite,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.kit == null)
                        const SizedBox(height: 18)
                      else
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                          child: Column(
                            children: [
                              come(
                                  .4,
                                  card(2, box.maxWidth - 28,
                                      (box.maxWidth - 28) / 4)),
                              const SizedBox(height: gap),
                              Row(
                                children: [
                                  come(.52,
                                      card(4, cell * 2 + gap, cell * 2 + gap)),
                                  const SizedBox(width: gap),
                                  come(.62,
                                      card(4, cell * 2 + gap, cell * 2 + gap)),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
              width: double.infinity,
              child: TourBody(
                  widget.kit == null ? w.tourOwnProfile : w.tourProfile)),
        ],
      ),
    );
  }
}
