import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// Centered, muted line for something that happened in a group (who joined,
/// what changed), drawn in the chat in place of a bubble: no reactions, no
/// long-press, no seen mark. Each person in it is `[mini-icon] name`, and
/// opens their account.
class GroupEventLine extends StatefulWidget {
  final GroupNotice event;

  /// An account's cached [Contact]; null = its short address, with no icon.
  final Contact? Function(String account) contactLookup;

  const GroupEventLine({super.key, required this.event, required this.contactLookup});

  @override
  State<GroupEventLine> createState() => _GroupEventLineState();
}

class _GroupEventLineState extends State<GroupEventLine> {
  /// One per tappable name; rebuilt with the spans, disposed with the line.
  final _nameTaps = <TapGestureRecognizer>[];

  /// Where a person goes in the translated line.
  static final _person = RegExp('\u0002([^\u0003]*)\u0003');

  void _clearNameTaps() {
    for (final r in _nameTaps) {
      r.dispose();
    }
    _nameTaps.clear();
  }

  @override
  void dispose() {
    _clearNameTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearNameTaps();
    final line = groupNoticeLine(context.l10n, widget.event, (a) => '\u0002$a\u0003');
    final spans = <InlineSpan>[];
    line.splitMapJoin(_person, onMatch: (m) {
      spans.addAll(_personSpans(m[1]!));
      return '';
    }, onNonMatch: (t) {
      if (t.isNotEmpty) spans.add(TextSpan(text: t));
      return '';
    });
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 16),
      child: Text.rich(
        TextSpan(children: spans),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.6),
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }

  List<InlineSpan> _personSpans(String account) {
    final contact = widget.contactLookup(account);
    final name = contact?.displayName ?? '';
    // The name opens the same account as its mini-icon; same text, same style.
    final open = GlassContactIcon.profileTap(context, contact: contact, address: account);
    TapGestureRecognizer? tap;
    if (open != null) {
      tap = TapGestureRecognizer()..onTap = open;
      _nameTaps.add(tap);
    }
    return [
      if (contact != null)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: GlassContactIcon(opensProfile: true, contact: contact, size: 16),
          ),
        ),
      TextSpan(
        text: name.isNotEmpty ? name : shortAccount(account),
        style: const TextStyle(fontWeight: FontWeight.w600),
        recognizer: tap,
      ),
    ];
  }
}
