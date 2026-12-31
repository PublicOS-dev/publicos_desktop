import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// Whether a server takes you: open, full, or by invitation.
class DoorTag extends StatelessWidget {
  final TourDoor door;
  const DoorTag(this.door, {super.key});
  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), open = door == TourDoor.open;
    final c = open ? t.connectedAccent : t.starkWhite;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        switch (door) {
          TourDoor.open => context.l10n.tourDoorOpen,
          TourDoor.full => context.l10n.tourDoorFull,
          TourDoor.invite => context.l10n.tourDoorInvite,
        },
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
      ),
    );
  }
}

/// Whoever answers to a name, and the servers they run.
class TourFound {
  final String who;
  final Contact? contact;
  final String? address;
  final List<TourHost> hosts;
  const TourFound(this.who, {this.contact, this.address, required this.hosts});
}

/// Asks the chain for an exact name: an account's, or a server's own.
typedef TourFind = Future<TourFound?> Function(String name, bool bsp);

/// Look for a friend, then pick one of the servers they run.
class FriendSearch extends StatefulWidget {
  final bool bsp;
  final TourFind find;
  final ValueChanged<TourHost> onPick;
  const FriendSearch(
      {super.key, required this.bsp, required this.find, required this.onPick});
  @override
  State<FriendSearch> createState() => _FriendSearchState();
}

class _FriendSearchState extends State<FriendSearch> {
  final _name = TextEditingController(), _answer = GlobalKey();
  Timer? _wait;
  bool _answered = false;
  TourFound? _found;

  @override
  void dispose() {
    _wait?.cancel();
    _name.dispose();
    super.dispose();
  }

  String get _q => _name.text.trim();

  /// The chain is asked once the typing stops.
  void _typed(String _) {
    _wait?.cancel();
    TourHold(_q.isNotEmpty).dispatch(context);
    setState(() => _answered = false);
    if (_q.length < 2) return;
    _wait = Timer(const Duration(milliseconds: 700), () => _ask(_q));
  }

  Future<void> _ask(String q) async {
    final found = await widget.find(q, widget.bsp).catchError((_) => null);
    // An answer to what is no longer written is not an answer.
    if (!mounted || q != _q) return;
    setState(() {
      _answered = true;
      _found = found;
    });
    _wait = Timer(const Duration(milliseconds: 300), () {
      final c = _answer.currentContext;
      if (c == null || !c.mounted) return;
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  void _pick(TourHost h) {
    FocusScope.of(context).unfocus();
    _name.clear();
    const TourHold(false).dispatch(context);
    setState(() => _answered = false);
    widget.onPick(h);
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TourBody(widget.bsp ? w.tourOrFriendBsp : w.tourOrFriendSsp),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          onChanged: _typed,
          autocorrect: false,
          cursorColor: t.starkWhite,
          style: TextStyle(fontSize: 16, color: t.starkWhite),
          decoration: InputDecoration(
            hintText: w.tourFriendHint,
            hintStyle: TextStyle(color: t.textDim),
            prefixIcon: Icon(Icons.search_rounded, color: t.textDim),
            filled: true,
            fillColor: const Color(0xCC121217),
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        TourGrow(
          show: _q.length >= 2,
          ms: 260,
          child: Padding(
            key: _answer,
            padding: const EdgeInsets.only(top: 10),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              alignment: Alignment.topCenter,
              child: _result(t, w),
            ),
          ),
        ),
      ],
    );
  }

  Widget _say(GlassTokens t, String s) => SizedBox(
        width: double.infinity,
        child: Text(s,
            style: TextStyle(fontSize: 14, height: 1.4, color: t.textDim)),
      );

  Widget _result(GlassTokens t, AppLocalizations w) {
    if (!_answered) return _say(t, w.tourLooking);
    final f = _found;
    if (f == null) return _say(t, w.tourNobody);
    final theirs = f.hosts;
    return TourGlass(
      child: Column(
        children: [
          Row(
            children: [
              GlassContactIcon(
                  contact: f.contact, address: f.address, size: 36),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  theirs.isNotEmpty
                      ? f.who
                      : (widget.bsp
                          ? w.tourRunsNoBsp(f.who)
                          : w.tourRunsNoSsp(f.who)),
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: t.starkWhite,
                  ),
                ),
              ),
            ],
          ),
          for (final h in theirs) ...[
            const SizedBox(height: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: h.door == TourDoor.open ? () => _pick(h) : null,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white
                      .withValues(alpha: h.door == TourDoor.open ? .09 : .03),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Opacity(
                        opacity: h.door == TourDoor.open ? 1 : .5,
                        child: Row(
                          children: [
                            Icon(Icons.dns_rounded,
                                size: 19, color: t.starkWhite),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    h.slug,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: t.starkWhite,
                                    ),
                                  ),
                                  Text(
                                    regionName(w, h.region),
                                    style: TextStyle(
                                        fontSize: 13, color: t.textDim),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    DoorTag(h.door),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
