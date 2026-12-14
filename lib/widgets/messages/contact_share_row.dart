import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/feeds/mention_suggestions.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The profile link a shared contact travels as. The chat draws it as the
/// contact card (LinkPreviewWidget) with "x shared a contact:" over it.
String contactShareLink(String address) =>
    'https://publicos.dev/publicosAddress/$address';

/// The Contact option of the attach row: a horizontal row of contact icons
/// with their names under them, filtered by what the compose field holds
/// (the field is the search while this row is open). Same candidates as a
/// mention: stored contacts by name or address prefix, plus the account the
/// chain says holds the exact typed name, first. With an empty search:
/// starred contacts, then the most recently opened, then the rest by name.
/// A tap picks; nothing here sends or saves.
class ContactShareRow extends StatefulWidget {
  const ContactShareRow({super.key, required this.query, required this.onPick});

  final String query;
  final ValueChanged<String> onPick;

  @override
  State<ContactShareRow> createState() => ContactShareRowState();
}

class ContactShareRowState extends State<ContactShareRow> {
  static const int _cap = 30;

  List<Contact> _contacts = const [];
  bool _loaded = false;
  late final MentionChainLookup _chain = MentionChainLookup(_changed);

  @override
  void initState() {
    super.initState();
    PublicOSContacts.getStoredContacts().then((all) {
      if (!mounted) return;
      setState(() {
        _contacts = _ordered(all);
        _loaded = true;
      });
    }).catchError((_) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    _chain.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  static List<Contact> _ordered(List<Contact> all) {
    final zero = '0x${'0' * 40}';
    final out = all.where((c) {
      if (c.isGroupChat == true || c.displayName.isEmpty) return false;
      final a = c.publicosAddress?.eip55With0x;
      return a != null && a.toLowerCase() != zero;
    }).toList();
    int rank(Contact c) => c.bookmarked == true ? 0 : 1;
    out.sort((a, b) {
      final r = rank(a) - rank(b);
      if (r != 0) return r;
      final ta = a.lastInteractedAt, tb = b.lastInteractedAt;
      if (ta != null || tb != null) {
        if (ta == null) return 1;
        if (tb == null) return -1;
        final t = tb.compareTo(ta);
        if (t != 0) return t;
      }
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return out;
  }

  List<MentionCandidate> get _candidates {
    final query = widget.query.trim();
    final q = query.toLowerCase();
    final found = <MentionCandidate>[];
    for (final c in _contacts) {
      final addr = c.publicosAddress!.eip55With0x;
      if (q.isNotEmpty &&
          !c.displayName.toLowerCase().contains(q) &&
          !addr.toLowerCase().startsWith(q)) {
        continue;
      }
      found.add(MentionCandidate(address: addr, display: c.displayName, contact: c));
    }
    final chainHit = _chain.resultFor(q.isEmpty ? null : query);
    return rankMentionCandidates(found, query, chainHit, cap: _cap);
  }

  /// The first row, for Enter in the field. False when the row is empty.
  bool pickFirst() {
    final list = _candidates;
    if (list.isEmpty) return false;
    widget.onPick(list.first.address);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final list = _candidates;
    if (list.isEmpty) {
      return SizedBox(
        height: 84,
        child: Center(
          child: Text(
            _loaded ? context.l10n.messageInputContactNoMatch : '',
            style: TextStyle(
              fontFamily: 'SpaceGrotesk',
              fontSize: 12,
              color: tokens.textDim,
            ),
          ),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (final c in list)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => widget.onPick(c.address),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlassContactIcon(
                        contact: c.contact,
                        address: c.contact == null ? c.address : null,
                        size: 46,
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 64,
                        child: Text(
                          c.display,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'SpaceGrotesk',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                            color: tokens.starkWhite,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
