import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/glass_context_menu.dart';
import 'package:publicos_desktop/widgets/growing_list.dart';
import 'package:publicos_desktop/widgets/messages/answer_row.dart';
import 'package:publicos_desktop/widgets/messages/group_form.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/widgets/pixel_rain_loading_label.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

// A chat as a tab of a profile: the section in the chat's settings, the ask in
// the chat, adding one by its link; and the door of a group its link opened.

// ---- who ---------------------------------------------------------------------------------------------

/// The profiles read since the app started.
@visibleForTesting
final Map<String, Contact> seenProfiles = {};
/// `<this account>/<org>`: whether it is a member.
@visibleForTesting
final Map<String, bool> orgsAnswered = {};

/// The profile as this device holds it, else as the chain says. Null when
/// neither answers.
Future<Contact?> profileContact(String account) async {
  final had = seenProfiles[account];
  if (had != null) return had;
  try {
    final c = await PublicOSContacts.getContact(EthereumAddress.fromHex(account)) ??
        await PublicOSContacts.resolveByIdentifier(account);
    if (c != null) seenProfiles[account] = c;
    return c;
  } catch (e) {
    debugPrint('[tabs] $account was not read: $e');
    return null;
  }
}

Contact _shown(String account) =>
    seenProfiles[account] ??
    Contact(displayName: shortAccount(account), publicosAddress: EthereumAddress.fromHex(account));

/// This account may say yes for [profile]: its own, or an org it is a member of.
Future<bool> mayAnswerFor(String profile) async {
  final me = PublicOSMessages.me;
  if (me == null) return false;
  if (profile == me) return true;
  final c = await profileContact(profile);
  if (c == null || !c.isOrgAccount) return false;
  final key = '$me/$profile';
  if (orgsAnswered[key] == true) return true;
  return orgsAnswered[key] = await PublicOSGovernance.isOrgMember(EthereumAddress.fromHex(profile), EthereumAddress.fromHex(me));
}

// ---- the steps ---------------------------------------------------------------------------------------

/// Asks for the tab's name before anything is sent, and stays until [send] is
/// done: it says that it is saving, or why it was not.
class _NameDialog extends StatefulWidget {
  final String title, body, action, name;
  final Future<void> Function(String name) send;
  const _NameDialog({required this.title, required this.body, required this.action, required this.name, required this.send});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.name)..addListener(() => setState(() {}));
  bool _busy = false;
  String? _wrong;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final l10n = context.l10n;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      await widget.send(_name.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('[tabs] the tab was not saved: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _wrong = localizedError(l10n, e, fallback: l10n.groupNotDone);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final ready = !_busy && _name.text.trim().isNotEmpty;
    final dialog = AlertDialog(
      constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
      backgroundColor: tokens.surfaceDeep,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.title,
        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.body, style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13, height: 1.4)),
            const SizedBox(height: 14),
            IgnorePointer(
              ignoring: _busy,
              child: Opacity(
                opacity: _busy ? 0.5 : 1,
                child: GroupNameField(controller: _name, tokens: tokens, hint: context.l10n.chatTabNameHint, maxLength: 40),
              ),
            ),
            _DialogNote(busy: _busy ? context.l10n.profilePageSavingToChain : null, wrong: _wrong),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.l10n.dlgCancel, style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim)),
        ),
        TextButton(
          onPressed: ready ? _send : null,
          child: Text(
            widget.action,
            style: TextStyle(
              fontFamily: 'SpaceGrotesk',
              color: ready ? tokens.starkWhite : tokens.textDim,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    return PopScope(canPop: !_busy, child: dialog);
  }
}

/// What a dialog here is doing, or what went wrong, under its field.
class _DialogNote extends StatelessWidget {
  final String? busy, wrong;
  const _DialogNote({this.busy, this.wrong});

  @override
  Widget build(BuildContext context) {
    final busy = this.busy, wrong = this.wrong;
    return GrowIn(
      child: busy == null && wrong == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: busy != null
                  ? Align(alignment: Alignment.centerLeft, child: PixelRainLoadingLabel(label: busy))
                  : Text(wrong!,
                      style: TextStyle(
                          fontFamily: 'SpaceGrotesk', color: GlassTokens.of(context).fallbackAccent, fontSize: 13, height: 1.4)),
            ),
    );
  }
}

/// Asks for the tab's name on [who], saying what will happen, and does [send]
/// with it. True = done.
Future<bool> _askToAdd(BuildContext context, Contact who, String name, Future<void> Function(String name) send) async {
  final l10n = context.l10n, org = who.isOrgAccount;
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _NameDialog(
          title: l10n.chatTabAddTitle(who.displayName),
          body: org ? l10n.chatTabAddOrgBody(who.displayName) : l10n.chatTabAddBody,
          action: org ? l10n.chatTabStartVote : l10n.chatTabAdd,
          name: name,
          send: send,
        ),
      ) ==
      true;
}

@visibleForTesting
Future<void> Function(String name)? sendsTabRecord;

/// Puts the chat on [who]'s profile: the record, or the org's vote. Throws
/// when it was not done.
Future<void> _sendRecord(Contact who, String chat, String owner, String nonce, {required String name, required bool room}) async {
  if (sendsTabRecord != null) return sendsTabRecord!(name);
  final profile = who.publicosAddress!.eip55With0x.toLowerCase();
  final done = await PublicOSChatTabs.add(profile, chat, owner, nonce, name: name, room: room, isOrg: who.isOrgAccount);
  if (!done) throw StateError('the record was not written: ${PublicOS.lastError}');
  await readProfileAgain(who);
}

Future<void> _removeRecord(Contact who, String chat) async {
  final done = await PublicOSChatTabs.remove(who.publicosAddress!.eip55With0x.toLowerCase(), chat, isOrg: who.isOrgAccount);
  if (!done) throw StateError('the record was not removed: ${PublicOS.lastError}');
  await readProfileAgain(who);
}

/// The profile's records changed: the stored copy is read again. What was
/// written stands also when this fails (null).
Future<Contact?> readProfileAgain(Contact who) async {
  try {
    final fresh = await PublicOSContacts.fetchContact(who.publicosAddress!, requireRecords: true);
    await PublicOSContacts.saveContact(fresh);
    seenProfiles[who.publicosAddress!.eip55With0x.toLowerCase()] = fresh;
    return fresh;
  } catch (e) {
    debugPrint('[tabs] the profile was not read again: $e');
    return null;
  }
}

/// Whether [who]'s profile still holds a record of a chat that no longer names
/// it, and what can be done: removed at once on the own profile, by a vote
/// that is asked first in an org.
Future<void> _cleanUp(BuildContext context, GroupView chat, Contact who, void Function(String) say) async {
  final l10n = context.l10n;
  final profile = who.publicosAddress!.eip55With0x.toLowerCase();
  final s = await PublicOSChatTabs.status(chat.id, chat.owner, null, profile, isOrg: who.isOrgAccount);
  if (s.state == ChatTabState.unknown) return say(l10n.chatTabUnknown);
  if (s.state != ChatTabState.leftover) return;
  if (!await mayAnswerFor(profile)) return say(l10n.chatTabRecordStays(who.displayName));
  if (who.isOrgAccount) {
    if (!context.mounted) return;
    if (!await _confirmVote(context, who)) return;
  }
  await _removeRecord(who, chat.id);
  if (who.isOrgAccount) say(l10n.manageProfileTabsSheetVoteStarted);
}

Future<bool> _confirmVote(BuildContext context, Contact who) async {
  final l10n = context.l10n, tokens = GlassTokens.of(context);
  Widget words(String s, Color c) => Text(s, style: TextStyle(fontFamily: 'SpaceGrotesk', color: c, fontSize: 14));
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
          backgroundColor: tokens.surfaceDeep,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            l10n.chatTabRemoveVoteTitle,
            style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          content: Row(
            children: [
              GlassContactIcon(contact: who, size: 28),
              const SizedBox(width: 10),
              Expanded(child: words(who.displayName, tokens.starkWhite)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(l10n.chatTabNotNow, style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim)),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(
                l10n.chatTabStartVote,
                style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ) ==
      true;
}

String _nameOf(BuildContext context, GroupView chat) {
  final name = chat.look['name'];
  if (name is String && name.trim().isNotEmpty) return name.trim();
  return PublicOSRooms.isRoom(chat.id) ? context.l10n.roomUnnamed : context.l10n.groupUnnamed;
}

/// The host picked [who]: names it in the chat's settings. Their own profile
/// gets its record too; on any other, an org of theirs included, the record is
/// a step of its own ("Start vote" in the section). True = done.
Future<bool> pickChatTab(BuildContext context, GroupView chat, Contact who) async {
  final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
  void say(String s) => messenger.showSnackBar(SnackBar(content: Text(s)));
  final profile = who.publicosAddress!.eip55With0x.toLowerCase(), was = chat.tab?.profile;
  seenProfiles[profile] = who;
  try {
    if (profile == PublicOSMessages.me) {
      if (!await _askToAdd(context, who, _nameOf(context, chat), (name) async {
        final n = await PublicOSChatTabs.name(chat, profile);
        await _sendRecord(who, chat.id, chat.owner, n.nonce, name: name, room: PublicOSRooms.isRoom(chat.id));
      })) {
        return false;
      }
    } else if (!await confirmGroupStep(
        context, l10n.chatTabAddTitle(who.displayName), l10n.chatTabOtherBody(who.displayName), l10n.chatTabAdd,
        danger: false)) {
      return false;
    } else {
      await PublicOSChatTabs.name(chat, profile);
    }
    if (was != null && was != profile && context.mounted) {
      final old = await profileContact(was);
      if (old != null && context.mounted) await _cleanUp(context, chat, old, say);
    }
    return true;
  } catch (e) {
    debugPrint('[tabs] the chat was not put on a profile: $e');
    say(localizedError(l10n, e, fallback: l10n.groupNotDone));
    return false;
  }
}

// ---- in the chat's settings --------------------------------------------------------------------------

/// "Tab for": the profile the chat is on, or was asked to be, and how that
/// stands. Its host picks, changes and removes it; whoever can say yes for the
/// profile can do it here too.
class ChatTabSection extends StatefulWidget {
  final GroupView chat;

  /// Opens the page to pick a profile.
  final VoidCallback onPick;
  final ValueChanged<Contact> onOpen;
  const ChatTabSection({super.key, required this.chat, required this.onPick, required this.onOpen});

  @override
  State<ChatTabSection> createState() => _ChatTabSectionState();
}

class _ChatTabSectionState extends State<ChatTabSection> {
  ChatTabStatus? _status;
  bool _mayAnswer = false, _busy = false;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ChatTabSection old) {
    super.didUpdateWidget(old);
    if (old.chat.tab != widget.chat.tab) _load();
  }

  Future<void> _load() async {
    final turn = ++_turn, chat = widget.chat, n = chat.tab;
    if (n == null) return setState(() => _status = null);
    final who = await profileContact(n.profile);
    final may = await mayAnswerFor(n.profile);
    final s = who == null
        ? ChatTabStatus(n.profile, ChatTabState.unknown)
        : await PublicOSChatTabs.status(chat.id, chat.owner, n, n.profile, isOrg: who.isOrgAccount);
    // what opening the chat from Messages goes by
    unawaited(PublicOSChatTabs.profileOf(chat, fresh: true));
    if (!mounted || turn != _turn) return;
    setState(() {
      _status = s;
      _mayAnswer = may;
    });
  }

  Future<void> _run(Future<void> Function(void Function(String) say) what) async {
    if (_busy) return;
    final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
    void say(String s) => messenger.showSnackBar(SnackBar(content: Text(s)));
    setState(() => _busy = true);
    try {
      await what(say);
    } catch (e) {
      debugPrint('[tabs] not done: $e');
      say(localizedError(l10n, e, fallback: l10n.groupNotDone));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Future<void> _remove() => _run((say) async {
        final l10n = context.l10n, chat = widget.chat, profile = chat.tab!.profile;
        final who = await profileContact(profile) ?? _shown(profile);
        if (!mounted) return;
        if (!await confirmGroupStep(
            context, l10n.chatTabRemoveTitle(who.displayName), l10n.chatTabRemoveBody, l10n.manageProfileTabsSheetActionRemove)) {
          return;
        }
        await PublicOSChatTabs.unname(chat.id);
        if (mounted) await _cleanUp(context, chat, who, say);
      });

  Future<void> _add() => _run((say) async {
        final l10n = context.l10n, chat = widget.chat, n = chat.tab!, who = _shown(n.profile);
        if (!await _askToAdd(context, who, _nameOf(context, chat),
            (name) => _sendRecord(who, chat.id, chat.owner, n.nonce, name: name, room: PublicOSRooms.isRoom(chat.id)))) {
          return;
        }
        if (who.isOrgAccount) say(l10n.manageProfileTabsSheetVoteStarted);
      });

  String _line(String name) {
    final l10n = context.l10n;
    return switch (_status?.state) {
      null => l10n.chatTabChecking,
      ChatTabState.shown => l10n.chatTabShown,
      ChatTabState.leaving => l10n.chatTabLeaving,
      ChatTabState.coming => l10n.chatTabComing,
      ChatTabState.oldRemoval => l10n.chatTabOldRemoval,
      ChatTabState.unknown => l10n.chatTabUnknown,
      _ => l10n.chatTabWaiting(name),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n, tokens = GlassTokens.of(context);
    final chat = widget.chat, n = chat.tab;
    final host = chat.isIn && chat.owner == PublicOSMessages.me;
    if (n == null && !host) return const SizedBox.shrink();
    final who = n == null ? null : _shown(n.profile);
    final answers = _mayAnswer && _status?.state == ChatTabState.waiting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupSectionHeader(label: l10n.chatTabFor.toUpperCase()),
        if (who == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Material(
              color: tokens.glassFill,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onPick,
                child: SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(Icons.add_rounded, size: 20, color: tokens.starkWhite),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.chatTabAddAs,
                          style: TextStyle(
                              fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          InkWell(
            onTap: () => widget.onOpen(who),
            child: Padding(
              padding: const EdgeInsets.only(left: 20, right: 8),
              child: SizedBox(
                height: 60,
                child: Row(
                  children: [
                    GlassContactIcon(contact: who, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            who.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _line(who.displayName),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (answers) ...[
                      const SizedBox(width: 8),
                      AnswerButton(label: who.isOrgAccount ? l10n.chatTabStartVote : l10n.chatTabAdd, onTap: _busy ? null : _add),
                    ],
                    SizedBox(
                      width: 40,
                      child: !host
                          ? null
                          : GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapUp: _busy
                                  ? null
                                  : (d) => GlassContextMenu.show(
                                        context,
                                        position: d.globalPosition,
                                        frosted: true,
                                        items: [
                                          GlassContextMenuItem(
                                            iconBuilder: (size, color) => Icon(Icons.swap_horiz_rounded, size: size, color: color),
                                            label: l10n.chatTabChange,
                                            onTap: widget.onPick,
                                          ),
                                          GlassContextMenuItem(
                                            iconBuilder: (size, color) =>
                                                Icon(Icons.delete_outline_rounded, size: size, color: color),
                                            label: l10n.manageProfileTabsSheetActionRemove,
                                            destructive: true,
                                            onTap: _remove,
                                          ),
                                        ],
                                      ),
                              child: SizedBox(
                                height: 60,
                                child: Icon(Icons.more_vert_rounded, size: 20, color: tokens.textDim),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The page to pick a profile: the own one, the orgs of this account, and
/// anyone else by a search.
class ChatTabPicker extends StatefulWidget {
  final Future<void> Function(Contact who) onPicked;
  const ChatTabPicker({super.key, required this.onPicked});

  @override
  State<ChatTabPicker> createState() => _ChatTabPickerState();
}

class _ChatTabPickerState extends State<ChatTabPicker> {
  final TextEditingController _search = TextEditingController();
  List<Contact> _mine = const [], _found = const [];
  String _query = '';
  bool _searching = false, _busy = false;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearch);
    _loadMine();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String? _of(Contact c) => c.isGroupChat == true ? null : c.publicosAddress?.eip55With0x.toLowerCase();

  Future<void> _loadMine() async {
    final me = PublicOSMessages.me;
    if (me == null) return;
    final own = await profileContact(me) ?? _shown(me);
    if (mounted) setState(() => _mine = [own]);
    final orgs = await PublicOSGovernance.getOrgsForAccount(EthereumAddress.fromHex(me));
    final read = await Future.wait(orgs.map((o) => profileContact(o.eip55With0x.toLowerCase())));
    if (mounted) setState(() => _mine = [own, ...read.whereType<Contact>()]);
  }

  Future<void> _onSearch() async {
    final query = _search.text.trim();
    if (query == _query) return;
    final turn = ++_turn;
    setState(() {
      _query = query;
      _found = const [];
      _searching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    final found = <String, Contact>{};
    try {
      for (final c in await PublicOSContacts.searchContactsByName(query)) {
        final a = _of(c);
        if (a != null) found.putIfAbsent(a, () => c);
      }
      if (!mounted || turn != _turn) return;
      setState(() => _found = [...found.values]);
      final exact = await PublicOSContacts.resolveByIdentifier(query);
      final a = exact == null ? null : _of(exact);
      if (a != null) found.putIfAbsent(a, () => exact!);
    } catch (_) {
      // what was found so far is shown
    }
    if (!mounted || turn != _turn) return;
    setState(() {
      _found = [...found.values];
      _searching = false;
    });
  }

  Future<void> _pick(Contact c) async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onPicked(c);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context), l10n = context.l10n;
    final byId = {for (final c in _query.isEmpty ? _mine : _found) _of(c)!: c};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: GroupNameField(controller: _search, tokens: tokens, hint: l10n.chatTabSearchHint),
        ),
        SizedBox(
          height: 2,
          child: _searching || _busy
              ? LinearProgressIndicator(color: tokens.starkWhite, backgroundColor: Colors.transparent)
              : null,
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: byId.isEmpty && _query.isNotEmpty && !_searching
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(l10n.chatTabNobody, style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13)),
                    )
                  : GrowingList(
                      ids: [...byId.keys],
                      animate: _query.isEmpty,
                      rowHeight: 60,
                      maxHeight: box.maxHeight,
                      row: (context, id) {
                        final c = byId[id] ?? _shown(id);
                        return InkWell(
                          onTap: _busy ? null : () => _pick(c),
                          child: SizedBox(
                            height: 60,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: Row(
                                children: [
                                  GlassContactIcon(contact: c, size: 40),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      c.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontFamily: 'SpaceGrotesk',
                                          color: tokens.starkWhite,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  if (id == PublicOSMessages.me)
                                    Text(l10n.chatTabYou,
                                        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 12)),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---- in the chat -------------------------------------------------------------------------------------

/// The ask, over the messages, for whoever can say yes for the profile the
/// chat names: yes puts the record there, no is not asked again. Its host is
/// not asked, they picked the profile: the chat's settings have the button.
class ChatTabAsk extends StatefulWidget {
  final GroupView chat;
  const ChatTabAsk({super.key, required this.chat});

  @override
  State<ChatTabAsk> createState() => _ChatTabAskState();
}

class _ChatTabAskState extends State<ChatTabAsk> {
  Contact? _who; // null = nothing to ask
  bool _busy = false;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ChatTabAsk old) {
    super.didUpdateWidget(old);
    if (old.chat.tab != widget.chat.tab) _load();
  }

  Future<void> _load() async {
    final turn = ++_turn, chat = widget.chat, n = chat.tab;
    Contact? who;
    try {
      // the kept answer first: most of the time there is nothing to ask the chain
      if (n != null &&
          chat.owner != PublicOSMessages.me &&
          !await PublicOSChatTabs.isDenied(n.profile, chat.id) &&
          await PublicOSChatTabs.profileOf(chat) == null &&
          await mayAnswerFor(n.profile)) {
        final c = await profileContact(n.profile);
        final s = c == null
            ? null
            : await PublicOSChatTabs.status(chat.id, chat.owner, n, n.profile, isOrg: c.isOrgAccount);
        if (s?.state == ChatTabState.waiting) who = c;
        if (s?.state == ChatTabState.shown) await PublicOSChatTabs.profileOf(chat, fresh: true);
      }
    } catch (e) {
      debugPrint('[tabs] nothing is asked: $e');
    }
    if (mounted && turn == _turn) setState(() => _who = who);
  }

  Future<void> _answer({required bool yes}) async {
    final who = _who, chat = widget.chat, n = chat.tab;
    if (who == null || n == null || _busy) return;
    final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (yes) {
        if (!await _askToAdd(context, who, _nameOf(context, chat),
            (name) => _sendRecord(who, chat.id, chat.owner, n.nonce, name: name, room: PublicOSRooms.isRoom(chat.id)))) {
          return;
        }
        await PublicOSChatTabs.profileOf(chat, fresh: true);
        messenger.showSnackBar(SnackBar(content: Text(who.isOrgAccount ? l10n.manageProfileTabsSheetVoteStarted : l10n.chatTabShown)));
      } else {
        await PublicOSChatTabs.deny(n.profile, chat.id);
      }
      if (mounted) setState(() => _who = null);
    } catch (e) {
      debugPrint('[tabs] the answer was not saved: $e');
      messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupNotDone))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final who = _who, l10n = context.l10n;
    return GrowIn(
      child: who == null
          ? null
          : AskStrip(
              contact: who,
              line: who.isOrgAccount ? l10n.chatTabAskOrg(who.displayName) : l10n.chatTabAskMine,
              answers: [
                AnswerButton(label: l10n.chatTabDeny, quiet: true, onTap: _busy ? null : () => _answer(yes: false)),
                AnswerButton(
                  label: who.isOrgAccount ? l10n.chatTabStartVote : l10n.publicContactsAccept,
                  onTap: _busy ? null : () => _answer(yes: true),
                ),
              ],
            ),
    );
  }
}

// ---- in Manage tabs ----------------------------------------------------------------------------------

/// Adds a chat to [who]'s profile by its link: asks for the link, checks whom
/// the chat names, and sends the record with its number. True = sent.
Future<bool> addChatTabByLink(BuildContext context, Contact who) async {
  final found = await showDialog<({ChatLink link, String nonce, String name})>(context: context, builder: (_) => _LinkDialog(who: who));
  if (found == null || !context.mounted) return false;
  final link = found.link;
  return _askToAdd(context, who, found.name,
      (name) => _sendRecord(who, link.chat, link.owner, found.nonce, name: name, room: link.room));
}

/// The link, until it is one of a chat that names [who].

class _LinkDialog extends StatefulWidget {
  final Contact who;
  const _LinkDialog({required this.who});

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  final TextEditingController _link = TextEditingController();
  String? _wrong;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _link.addListener(() => setState(() => _wrong = null));
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final l10n = context.l10n, who = widget.who, link = ChatLink.find(_link.text);
    if (link == null) return setState(() => _wrong = l10n.chatTabLinkBad);
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      final n = await PublicOSChatTabs.naming(link.chat, link.owner, room: link.room);
      if (!mounted) return;
      if (n?.profile != who.publicosAddress!.eip55With0x.toLowerCase()) {
        return setState(() => _wrong = l10n.chatTabLinkNotNamed(who.displayName));
      }
      var name = ''; // only a proposal: without it the person writes one
      try {
        final look = link.room
            ? (await PublicOSRooms.look(RoomAddress(link.chat, link.owner))).room.lookMap['name']
            : (await PublicOSGroups.get(link.chat))?.look['name'];
        if (look is String) name = look.trim();
      } catch (e) {
        debugPrint('[tabs] the name of the chat could not be read: $e');
      }
      if (mounted) Navigator.of(context).pop((link: link, nonce: n!.nonce, name: name));
    } catch (e) {
      debugPrint('[tabs] not added by link: $e');
      if (mounted) setState(() => _wrong = localizedError(l10n, e, fallback: l10n.groupNotDone));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context), l10n = context.l10n;
    final ready = !_busy && _link.text.trim().isNotEmpty;
    return AlertDialog(
      constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
      backgroundColor: tokens.surfaceDeep,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        l10n.chatTabByLink,
        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GroupNameField(controller: _link, tokens: tokens, hint: l10n.chatTabLinkHint, maxLength: 400),
            _DialogNote(busy: _busy ? l10n.chatTabChecking : null, wrong: _wrong),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dlgCancel, style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim)),
        ),
        TextButton(
          onPressed: ready ? _next : null,
          child: Text(
            l10n.createGroupPageNextButton,
            style: TextStyle(
                fontFamily: 'SpaceGrotesk', color: ready ? tokens.starkWhite : tokens.textDim, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

// ---- a group's link ----------------------------------------------------------------------------------

/// The links opened since the app started, by the chat's id: a group this
/// account is not in is known only by its link.
final Map<String, ChatLink> openedChatLinks = {};

Future<void> copyChatLink(BuildContext context, ChatLink link) async {
  final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(ClipboardData(text: link.url));
  messenger.showSnackBar(SnackBar(content: Text(l10n.roomLinkCopied)));
}

/// Where the message box would be, in a group its link opened and this account
/// is not in: who hosts it, its few words, and "Request access" when it takes
/// requests.
class GroupDoor extends StatefulWidget {
  final ChatLink link;
  const GroupDoor({super.key, required this.link});

  @override
  State<GroupDoor> createState() => _GroupDoorState();
}

class _GroupDoorState extends State<GroupDoor> {
  GroupPage? _page;
  String? _refused; // the server's word, or empty when it was not reached
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    unawaited(profileContact(widget.link.owner).then((_) {
      if (mounted) setState(() {});
    }));
    GroupPage? page;
    String? code;
    try {
      page = await PublicOSGroups.look(widget.link.chat, widget.link.owner);
    } on MessagesRefused catch (e) {
      code = e.code;
    } catch (e) {
      debugPrint('[groups] the page of ${widget.link.chat} could not be read: $e');
      code = '';
    }
    if (!mounted) return;
    setState(() {
      _page = page;
      _refused = code;
    });
  }

  Future<void> _ask() async {
    final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await PublicOSGroups.askToJoin(widget.link.chat, widget.link.owner);
      messenger.showSnackBar(SnackBar(content: Text(l10n.groupDoorAsked)));
    } catch (e) {
      debugPrint('[groups] the request was not sent: $e');
      messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupNotDone))));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n, tokens = GlassTokens.of(context);
    final owner = _shown(widget.link.owner), page = _page;
    // why there is no way in
    final why = switch (_refused) {
      null => page == null || page.asks ? null : l10n.groupDoorPrivate,
      'NOT_ALLOWED' => l10n.groupDoorPrivate,
      'GROUP_CLOSED' || 'NO_GROUP' => l10n.groupDoorGone,
      _ => l10n.groupDoorNotReached,
    };
    final about = page?.about.trim() ?? '';
    final dim = TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13, height: 1.4);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(l10n.groupHost, style: dim),
              const SizedBox(width: 6),
              GlassContactIcon(contact: owner, size: 20),
              const SizedBox(width: 6),
              Expanded(child: Text(owner.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: dim)),
            ],
          ),
          GrowIn(
            child: about.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(about,
                        maxLines: 6, overflow: TextOverflow.ellipsis, style: dim.copyWith(color: tokens.starkWhite, fontSize: 14)),
                  ),
          ),
          const SizedBox(height: 8),
          if (page == null && why == null)
            Text(l10n.chatTabChecking, style: dim)
          else if (why != null)
            Text(why, style: dim)
          else
            Align(
              alignment: Alignment.centerRight,
              child: AnswerButton(label: l10n.groupDoorRequest, onTap: _busy ? null : _ask),
            ),
        ],
      ),
    );
  }
}
