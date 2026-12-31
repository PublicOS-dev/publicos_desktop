import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/messages/answer_row.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

/// The people and the group invitations this account ignored, or that came
/// while no one new could write: each can still get a yes.
Future<void> showIgnoredSheet(BuildContext context) => _show(context, const _IgnoredSheet());

/// The people this account accepted, with a switch each: may they invite it to
/// groups.
Future<void> showGroupInvitersSheet(BuildContext context) => _show(context, const _InvitersSheet());

Future<void> _show(BuildContext context, Widget sheet) => showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: DialogWidth.m,
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: sheet,
        ),
      ),
    );

/// Names and pictures of the accounts a sheet shows: what the device has, then
/// what the chain says.
mixin _Accounts<T extends StatefulWidget> on State<T> {
  final Map<String, Contact> _known = {};
  final Set<String> _asked = {};

  Contact contactOf(String account) {
    if (_asked.add(account)) unawaited(_read(account));
    return _known[account] ??
        Contact(displayName: shortAccount(account), publicosAddress: EthereumAddress.fromHex(account));
  }

  Future<void> _read(String account) async {
    try {
      final address = EthereumAddress.fromHex(account);
      final c = await PublicOSContacts.getContact(address) ?? await PublicOSContacts.resolveByIdentifier(account);
      if (c != null && mounted) setState(() => _known[account] = c);
    } catch (e) {
      debugPrint('[messages] $account was not read: $e');
    }
  }
}

// ---- Ignored ---------------------------------------------------------------------

class _IgnoredSheet extends StatefulWidget {
  const _IgnoredSheet();

  @override
  State<_IgnoredSheet> createState() => _IgnoredSheetState();
}

class _IgnoredSheetState extends State<_IgnoredSheet> with _Accounts {
  List<GroupInvitation> _invitations = const [];
  List<MessagesPerson> _people = const [];
  final Set<String> _busy = {}; // groups and accounts
  bool _loading = true, _paging = false, _all = false;
  String? _failed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await PublicOSMessages.denied();
      if (!mounted) return;
      setState(() {
        _invitations = d.invitations;
        _people = d.people;
        _all = d.people.isEmpty;
      });
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The next page of people, when the end of the list is on screen.
  Future<void> _more() async {
    if (_paging || _all || _people.isEmpty) return;
    _paging = true;
    try {
      final d = await PublicOSMessages.denied(last: _people.last);
      if (!mounted) return;
      setState(() {
        _all = d.people.isEmpty;
        _people = [..._people, ...d.people];
      });
    } catch (e) {
      debugPrint('[messages] more of the denied were not read: $e');
      _all = true;
    } finally {
      _paging = false;
    }
  }

  void _fail(Object e) {
    debugPrint('[messages] the denied: $e');
    if (!mounted) return;
    final l10n = context.l10n;
    setState(() => _failed = localizedError(l10n, e, fallback: l10n.groupAnswerFailed));
  }

  /// A yes, whose row then goes.
  Future<void> _yes(String id, Future<void> Function() what) async {
    if (!_busy.add(id)) return;
    setState(() => _failed = null);
    try {
      await what();
      if (!mounted) return;
      setState(() {
        _invitations = [for (final i in _invitations) if (i.group != id) i];
        _people = [for (final p in _people) if (p.account != id) p];
      });
    } catch (e) {
      _fail(e);
    } finally {
      _busy.remove(id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final now = DateTime.now().millisecondsSinceEpoch;
    return _Sheet(
      title: l10n.messagesIgnored,
      subtitle: l10n.messagesIgnoredSubtitle,
      loading: _loading,
      failed: _failed,
      empty: l10n.messagesIgnoredEmpty,
      count: _invitations.length + _people.length,
      row: (context, index) {
        if (index < _invitations.length) {
          final i = _invitations[index], lapsed = i.end <= now;
          return PersonRow(
            key: ValueKey('invitation-${i.group}-${i.by}'),
            contact: groupContact(i.group, i.look, unnamed: l10n.groupUnnamed),
            line: lapsed ? l10n.groupInviteLapsed : l10n.groupInviteFrom(contactOf(i.by).displayName),
            end: AnswerButton(
              label: lapsed ? l10n.groupInviteLapsedAsk : l10n.publicContactsAccept,
              onTap: _busy.contains(i.group)
                  ? null
                  : () => _yes(
                      i.group,
                      () => lapsed
                          ? PublicOSGroups.askToJoin(i.group, i.owner, lapsed: i)
                          : PublicOSGroups.acceptDenied(i)),
            ),
          );
        }
        final account = _people[index - _invitations.length].account;
        if (index == _invitations.length + _people.length - 1) unawaited(_more());
        return PersonRow(
          key: ValueKey('person-$account'),
          contact: contactOf(account),
          line: l10n.messagesIgnoredLine,
          end: AnswerButton(
            label: l10n.publicContactsAccept,
            onTap: _busy.contains(account) ? null : () => _yes(account, () => PublicOSMessages.acceptPerson(account)),
          ),
        );
      },
    );
  }
}

// ---- who may invite to groups -----------------------------------------------------

class _InvitersSheet extends StatefulWidget {
  const _InvitersSheet();

  @override
  State<_InvitersSheet> createState() => _InvitersSheetState();
}

class _InvitersSheetState extends State<_InvitersSheet> with _Accounts {
  List<String> _people = const [];
  final Map<String, bool> _changing = {}; // what was tapped, until the home has it
  bool _loading = true;
  String? _failed;

  @override
  void initState() {
    super.initState();
    PublicOSMessages.noGroupsFrom.addListener(_redraw);
    _load();
  }

  @override
  void dispose() {
    PublicOSMessages.noGroupsFrom.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final accepted = await PublicOSMessages.acceptedPeople();
      if (!mounted) return;
      final off = PublicOSMessages.noGroupsFrom.value;
      // those turned off come first
      _people = [...off, for (final p in accepted) if (!off.contains(p.account)) p.account];
    } catch (e) {
      debugPrint('[messages] the accepted people were not read: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _set(String account, bool may) async {
    if (_changing.isNotEmpty) return; // the list goes whole: one at a time
    setState(() {
      _failed = null;
      _changing[account] = may;
    });
    try {
      await PublicOSMessages.setMayInvite(account, may);
    } catch (e) {
      debugPrint('[messages] who may invite was not changed: $e');
      if (mounted) {
        final l10n = context.l10n;
        _failed = localizedError(l10n, e, fallback: l10n.groupAnswerFailed);
      }
    } finally {
      _changing.remove(account);
      _redraw();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n, tokens = GlassTokens.of(context);
    return _Sheet(
      title: l10n.messagesInviters,
      subtitle: l10n.messagesInvitersSubtitle,
      loading: _loading,
      failed: _failed,
      empty: l10n.messagesInvitersEmpty,
      count: _people.length,
      row: (context, index) {
        final account = _people[index];
        final may = _changing[account] ?? !PublicOSMessages.noGroupsFrom.value.contains(account);
        return PersonRow(
          key: ValueKey('inviter-$account'),
          contact: contactOf(account),
          line: may ? null : l10n.messagesInvitersOff,
          end: Switch.adaptive(
            value: may,
            onChanged: (v) => _set(account, v),
            activeColor: tokens.connectedAccent,
          ),
        );
      },
    );
  }
}

// ---- the parts --------------------------------------------------------------------

/// A person or a group with a button or a switch at the end. At large text the
/// button goes under the words, so the name keeps its space.
class PersonRow extends StatelessWidget {
  final Contact contact;
  final String? line;
  final Widget end;
  const PersonRow({super.key, required this.contact, required this.line, required this.end});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final under = end is AnswerButton && MediaQuery.textScalerOf(context).scale(12) > 14;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 68),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            GlassContactIcon(contact: contact, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: tokens.starkWhite,
                    ),
                  ),
                  if (line != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      line!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 12, height: 1.3),
                    ),
                  ],
                  if (under) ...[const SizedBox(height: 8), end],
                ],
              ),
            ),
            if (!under) ...[const SizedBox(width: 12), end],
          ],
        ),
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  final String title, subtitle, empty;
  final String? failed;
  final bool loading;
  final int count;
  final IndexedWidgetBuilder row;
  const _Sheet({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.failed,
    required this.loading,
    required this.count,
    required this.row,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    TextStyle words(Color color) => TextStyle(fontFamily: 'SpaceGrotesk', color: color, fontSize: 12, height: 1.3);
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceDeep,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.borderSubtle, width: 1),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'SpaceGrotesk',
                            color: tokens.starkWhite,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(subtitle, style: words(tokens.textDim)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: tokens.starkWhite),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            if (failed != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(failed!, style: words(tokens.softDanger)),
              ),
            Expanded(
              child: loading
                  ? Center(child: CircularProgressIndicator(color: tokens.starkWhite, strokeWidth: 2))
                  : count == 0 && failed == null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(empty, textAlign: TextAlign.center, style: words(tokens.textDim)),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: count,
                          itemBuilder: row,
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
