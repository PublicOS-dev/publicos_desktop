import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/screens/new_group_page.dart';
import 'package:publicos_desktop/widgets/messages/answer_row.dart';
import 'package:publicos_desktop/widgets/messages/chat_tabs.dart';
import 'package:publicos_desktop/widgets/messages/group_form.dart';
import 'package:publicos_desktop/utils/deep_links.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/widgets/messages/messages_chip_bar.dart';
import 'package:publicos_desktop/widgets/messages/sheets/messages_settings_sheet.dart';

import 'package:publicos_desktop/widgets/conversation_row.dart';
import 'package:publicos_desktop/widgets/glass_context_menu.dart';
import 'package:publicos_desktop/router_helpers.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

/// One row of the list: a conversation, an account the search found that has
/// none yet ([found]), or a group this account waits to be let into ([waiting]).
class _Item {
  final String peer; // the account's address, lower case, or the group's id
  Contact contact;
  final Message last;
  final int unread;
  final bool found;
  final bool waiting;

  /// The last message as it is stored: in a group it says who wrote it.
  final OwnMessageRow? row;

  /// Its line, when the message alone does not give it: a reaction names what
  /// it is about.
  final String? line;

  _Item(this.peer, this.contact, this.last, this.unread, {this.found = false, this.waiting = false, this.row, this.line});
  bool get isGroup => isGroupId(peer);
  bool get isRoom => PublicOSRooms.isRoom(peer);
}

/// Messages tab: the conversations of the signed-in account on PublicOS
/// messages, one per account or group, the most recent first. The
/// invitations to groups and the people who ask to write wait under the
/// Requests chip, which is there only while something waits.
/// The search field filters
/// them and finds any account by name or address to start one with.
///
/// A row opens the account's Chat tab in the pane beside it. Right-click a row to mark it
/// read or to block the account (the home SSP then drops its messages; the
/// row leaves the list and the chat offers Unblock).
///
/// The contact banner behind a row follows the setting
/// `messages_show_contact_banner` (default on).
class MessagesView extends StatefulWidget {
  /// The account whose chat the pane has open (its address, lower case), for
  /// the row's selection mark.
  final String? selectedInboxId;

  const MessagesView({super.key, this.selectedInboxId});

  @override
  State<MessagesView> createState() => _MessagesViewState();
}

class _MessagesViewState extends State<MessagesView> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Map<String, Contact> _contacts = {};
  Map<String, GroupView> _groups = const {};
  List<GroupInvitation> _invitations = const [];
  final Set<String> _answering = {}; // groups and accounts

  /// The Requests chip is on: what waits for an answer, in place of the
  /// conversations.
  bool _showRequests = false;
  final Set<String> _looked = {};
  StreamSubscription<String>? _groupSub;
  final Set<String> _asked = {};
  StreamSubscription<List<OwnConversation>>? _sub;
  List<_Item> _items = const [];
  List<Contact> _found = const [];

  /// The group or chat room whose link is in the search, when it is not in the
  /// list yet.
  _Item? _linked;
  bool _loading = true;
  bool _searching = false;
  bool _showBanner = true;
  String _query = '';
  int _listTurn = 0;
  int _searchTurn = 0;

  /// The list as it last stood, kept for the app session: the shell builds a
  /// new pane each time Messages is shown, and a return paints this at once
  /// instead of the spinner. Tied to the session it was loaded for.
  static ({String? session, List<_Item> items, Map<String, Contact> contacts})? _kept;

  @override
  void initState() {
    super.initState();
    final kept = _kept;
    if (kept != null && kept.session == PublicOS.sessionBlockchainAddress) {
      _items = kept.items;
      _contacts.addAll(kept.contacts);
      _loading = false;
    }
    _searchCtrl.addListener(_onSearchChanged);
    PublicOSMessages.blocked.addListener(_changed);
    PublicOSMessages.requests.addListener(_changed);
    _loadBannerSetting();
    _open();
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    PublicOSMessages.blocked.removeListener(_changed);
    PublicOSMessages.requests.removeListener(_changed);
    PublicOSMessages.connected.removeListener(_loadGroups);
    _groupSub?.cancel();
    _sub?.cancel();
    _kept = (session: PublicOS.sessionBlockchainAddress, items: _items, contacts: _contacts);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadBannerSetting() async {
    try {
      final setting = await PublicOSSettings.getSetting('messages_show_contact_banner');
      if (!mounted) return;
      setState(() => _showBanner = setting?.value != 'false'); // default true
    } catch (_) {
      // not signed in yet, or an error: the default stays
    }
  }

  Future<void> _open() async {
    if (!mounted) return;
    if (PublicOS.sessionBlockchainAddress == null) {
      setState(() => _loading = false);
      return;
    }
    _groupSub = PublicOSGroups.changes.stream.listen((_) => _loadGroups());
    PublicOSMessages.connected.addListener(_loadGroups);
    if (!PublicOSMessages.isStarted) {
      // with no network too: the groups' names are on this device
      unawaited(PublicOSMessages.start().then((_) => _loadGroups(), onError: (_) {}));
    }
    await _loadGroups();
    if (!mounted) return;
    _sub = PublicOSMessages.watchConversations(groups: true).listen(_onConversations);
  }

  // ---- the list ---------------------------------------------------------------

  Contact _addressOnly(String peer) => Contact(
        displayName: shortAccount(peer),
        publicosAddress: EthereumAddress.fromHex(peer),
      );

  /// Rows are shown at once with what this device knows of each account; an
  /// account it does not know is read from the chain after, and its row is
  /// filled in when the answer comes.
  Future<void> _onConversations(List<OwnConversation> list) async {
    final turn = ++_listTurn;
    final items = <_Item>[];
    final unknown = <String>{};
    for (final c in list) {
      final last = await PublicOSMessages.messageOf(c.last);
      final line = last.content.value is Reaction ? await PublicOSMessages.lineOf(c.last) : null;
      if (isGroupId(c.peer)) {
        final notice = PublicOSMessages.noticeOf(c.last);
        for (final a in {c.last.sender, notice?.by, notice?.accounts.firstOrNull}) {
          if (a != null && a.isNotEmpty && await _known(a) == null) unknown.add(a);
        }
        items.add(_Item(c.peer, _groupOf(c.peer), last, c.unread, row: c.last, line: line));
        continue;
      }
      final contact = await _known(c.peer);
      if (contact == null) unknown.add(c.peer);
      items.add(_Item(c.peer, contact ?? _addressOnly(c.peer), last, c.unread, line: line));
    }
    if (!mounted || turn != _listTurn) return;
    // the groups can be read only once the connection was set up
    if (list.any((c) => isGroupId(c.peer) && !_groups.containsKey(c.peer))) unawaited(_loadGroups());
    setState(() {
      _items = items;
      _loading = false;
    });
    _askChain(unknown);
  }

  void _askChain(Iterable<String> unknown) {
    for (final peer in unknown) {
      if (_asked.add(peer)) unawaited(_readFromChain(peer));
    }
  }

  /// What this device knows of an account, without asking the chain.
  Future<Contact?> _known(String account) async {
    final kept = _contacts[account];
    if (kept != null) return kept;
    try {
      final c = await PublicOSContacts.getContact(EthereumAddress.fromHex(account));
      if (c != null) _contacts[account] = c;
      return c;
    } catch (_) {
      return null;
    }
  }

  String _nameOf(String account) => _contacts[account]?.displayName ?? shortAccount(account);

  // ---- groups -------------------------------------------------------------------

  Contact _groupOf(String id) => groupContact(id, _groups[id]?.look,
      unnamed: PublicOSRooms.isRoom(id) ? context.l10n.roomUnnamed : context.l10n.groupUnnamed);

  /// The groups and the invitations as this device has them.
  Future<void> _loadGroups() async {
    if (!mounted || !PublicOSMessages.isStarted) return;
    try {
      final groups = {for (final g in await PublicOSGroups.list()) g.id: g};
      for (final r in await PublicOSRooms.list()) {
        final view = await PublicOSRooms.view(r.id);
        if (view != null) groups[r.id] = view;
      }
      final invitations = await PublicOSGroups.invitations();
      final unknown = [
        for (final i in invitations)
          if (await _known(i.by) == null) i.by
      ];
      if (!mounted) return;
      setState(() {
        _groups = groups;
        // one row per group, whoever else invites to it too
        final seen = <String>{};
        _invitations = [for (final i in invitations) if (seen.add(i.group)) i];
        for (final i in _items) {
          if (i.isGroup) i.contact = _groupOf(i.peer);
        }
      });
      _askChain(unknown);
    } catch (e) {
      debugPrint('[groups] the list could not be read: $e');
    }
  }

  Future<void> _answer(GroupInvitation i, {required bool yes}) async {
    if (!_answering.add(i.group)) return;
    setState(() {});
    try {
      yes ? await PublicOSGroups.accept(i.group) : await PublicOSGroups.decline(i.group);
    } catch (e) {
      debugPrint('[groups] the answer to ${i.group} FAILED: $e');
      if (mounted) {
        final l10n = context.l10n;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupAnswerFailed))));
      }
    } finally {
      _answering.remove(i.group);
      await _loadGroups();
    }
  }

  // ---- people who ask to write -----------------------------------------------------

  /// What is known of an account that asks; read when its row is shown.
  Contact _asking(String account) {
    if (!_contacts.containsKey(account) && _looked.add(account)) {
      unawaited(_known(account).then((c) {
        c == null ? _askChain([account]) : _changed();
      }));
    }
    return _contacts[account] ?? _addressOnly(account);
  }

  Future<void> _answerPerson(String account, {required bool yes}) async {
    if (!_answering.add(account)) return;
    setState(() {});
    final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
    try {
      yes ? await PublicOSMessages.acceptPerson(account) : await PublicOSMessages.denyPerson(account);
      if (yes && mounted) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.messagesRequestAccepted(_nameOf(account)))));
      }
    } catch (e) {
      debugPrint('[messages] the answer to a request FAILED: $e');
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupAnswerFailed))));
      }
    } finally {
      _answering.remove(account);
      _changed();
    }
  }

  String? _previewOf(_Item i) {
    if (i.waiting) return context.l10n.groupWaiting;
    if (PublicOSRooms.isGone(i.peer)) return context.l10n.roomClosed;
    final row = i.row;
    if (row == null) return i.line;
    return groupLastLine(context.l10n, Localizations.localeOf(context).languageCode, row, i.last, _nameOf, line: i.line);
  }

  Future<void> _readFromChain(String peer) async {
    try {
      final c = await PublicOSContacts.resolveByIdentifier(peer);
      if (c == null || !mounted) return;
      setState(() {
        _contacts[peer] = c;
        for (final i in _items) {
          if (i.peer == peer) i.contact = c;
        }
      });
    } catch (_) {
      _asked.remove(peer); // the next change of the list asks again
    }
  }

  Future<void> _onRefresh() async {
    // the app's lifecycle owns the connection; a pull only hurries a retry
    PublicOSMessages.retryNow();
    await _search();
  }

  // ---- search -----------------------------------------------------------------

  void _onSearchChanged() {
    final next = _searchCtrl.text;
    if (next == _query) return;
    setState(() => _query = next);
    _search();
  }

  /// What the user is looking for. A `name/label` (the old way to name one
  /// inbox of an account) is read as the name: there is one chat per account.
  String get _wanted => _query.trim().split('/').first.trim();

  /// The address a chat with [c] goes to, or null when it has none in this
  /// version: no account, an org, or a group. The signed-in account finds itself.
  String? _chatAddress(Contact c) {
    final a = c.publicosAddress?.eip55With0x.toLowerCase();
    if (a == null || c.isGroupChat == true || c.isOrgAccount == true) return null;
    return a;
  }

  Future<void> _search() async {
    final turn = ++_searchTurn;
    final wanted = _wanted;
    if (wanted.isEmpty) {
      if (_found.isNotEmpty || _searching) {
        setState(() {
          _found = const [];
          _searching = false;
        });
      }
      return;
    }
    final link = ChatLink.find(_query);
    if (link != null) return _showLinked(link, turn);
    setState(() => _searching = true);
    final found = <String, Contact>{};
    void take(Contact c) {
      final a = _chatAddress(c);
      if (a != null) found.putIfAbsent(a, () => c);
    }

    try {
      // the people this device knows, by a part of the name
      for (final c in await PublicOSContacts.searchContactsByName(wanted)) {
        take(c);
      }
      if (!mounted || turn != _searchTurn) return;
      // the exact one: a name on chain, an account or a session address
      final exact = await PublicOSContacts.resolveByIdentifier(wanted);
      if (exact != null) take(exact);
    } catch (_) {
      // what was found so far is shown
    }
    if (!mounted || turn != _searchTurn) return;
    setState(() {
      _found = found.values.toList();
      _searching = false;
    });
  }

  /// A row for the chat a link names, with what its server tells anyone.
  Future<void> _showLinked(ChatLink link, int turn) async {
    final l10n = context.l10n;
    _Item row(Map<String, dynamic>? look) => _Item(
          link.chat,
          groupContact(link.chat, look, unnamed: link.room ? l10n.roomUnnamed : l10n.groupUnnamed),
          Message(
            id: 0,
            xmtpConversationTopic: PublicOSMessages.topicOf(link.chat),
            timestamp: DateTime.now(),
            content: MessageContent(type: MessageType.text, value: l10n.chatLinkOpen),
            senderAddress: '',
            isPending: false,
            sendFailed: false,
          ),
          0,
          found: true,
        );
    setState(() {
      _found = const [];
      _linked = row(null);
      _searching = link.room;
    });
    if (!link.room) return; // a group tells its name only to its people
    Map<String, dynamic>? look;
    try {
      look = (await PublicOSRooms.look(RoomAddress(link.chat, link.owner))).room.lookMap;
    } catch (e) {
      debugPrint('[rooms] the room of a link could not be read: $e');
    }
    if (!mounted || turn != _searchTurn) return;
    setState(() {
      if (look != null) _linked = row(look);
      _searching = false;
    });
  }

  List<_Item> get _rows {
    final blocked = PublicOSMessages.blocked.value;
    final shown = {for (final i in _items) i.peer};
    var rows = [
      // said yes, and nobody of the group has let this account in yet
      for (final g in _groups.values)
        if (g.status == 'waiting' && !shown.contains(g.id))
          _Item(
            g.id,
            _groupOf(g.id),
            Message(
              id: 0,
              xmtpConversationTopic: PublicOSMessages.topicOf(g.id),
              timestamp: DateTime.now(),
              content: const MessageContent(type: MessageType.text, value: ''),
              senderAddress: '',
              isPending: false,
              sendFailed: false,
            ),
            0,
            waiting: true,
          ),
      ..._items.where((i) => !blocked.contains(i.peer)),
    ];
    final wanted = _wanted.toLowerCase();
    if (wanted.isEmpty) return rows;

    final link = ChatLink.find(_query);
    if (link != null) {
      final have = rows.where((i) => i.peer == link.chat).toList();
      return have.isNotEmpty ? have : [if (_linked?.peer == link.chat) _linked!];
    }

    rows = rows.where((i) {
      final c = i.contact;
      return c.displayName.toLowerCase().contains(wanted) ||
          c.publicosDisplayName?.toLowerCase().contains(wanted) == true ||
          i.peer.contains(wanted) ||
          (c.sessions?.any((s) => s.address.eip55With0x.toLowerCase().contains(wanted)) ?? false);
    }).toList();

    // An account the search found and that has no row above: a row to start
    // (or, for a blocked account, to reach) its chat.
    for (final c in _found.reversed) {
      final a = _chatAddress(c);
      if (a == null || rows.any((i) => i.peer == a)) continue;
      rows.insert(
        0,
        _Item(
          a,
          c,
          Message(
            id: 0,
            xmtpConversationTopic: PublicOSMessages.topicOf(a),
            timestamp: c.createdAt ?? DateTime.now(),
            content: const MessageContent(type: MessageType.text, value: 'Tap to start conversation'),
            senderAddress: '',
            isPending: false,
            sendFailed: false,
          ),
          0,
          found: true,
        ),
      );
    }
    return rows;
  }

  // ---- a row --------------------------------------------------------------------

  void _openChat(_Item item) {
    final link = item.found ? ChatLink.find(_query) : null;
    // Opening a chat ends the search.
    if (_searchCtrl.text.isNotEmpty) _searchCtrl.clear();
    if (link != null) {
      DeepLinks.handle(link.url);
      return;
    }
    AppNav.onOpenChat?.call(item.contact, item.peer);
  }

  /// Right-click on a row: the contacts menu's glass.
  void _showMenu(_Item item, Offset globalPosition) {
    final l10n = context.l10n;
    GlassContextMenu.show(
      context,
      position: globalPosition,
      frosted: true,
      items: [
        // Local only: no receipt is sent.
        if (item.unread > 0)
          GlassContextMenuItem(
            icon: Icons.mark_chat_read_outlined,
            label: l10n.messagesViewMarkAsRead,
            onTap: () => PublicOSMessages.markRead(item.peer),
          ),
        if (_linkOf(item) != null)
          GlassContextMenuItem(
            icon: Icons.link_rounded,
            label: l10n.postCardCopyLink,
            onTap: () => copyChatLink(context, _linkOf(item)!),
          ),
        if (item.isRoom && PublicOSRooms.canClose(item.peer))
          GlassContextMenuItem(
            icon: Icons.cancel_outlined,
            label: l10n.roomClose,
            destructive: true,
            onTap: () => _endRoom(item.peer, closeRoom),
          ),
        if (item.isRoom)
          GlassContextMenuItem(
            icon: Icons.delete_outline_rounded,
            label: l10n.roomDelete,
            destructive: true,
            onTap: () => _endRoom(item.peer, deleteRoom),
          ),
        if (!item.isGroup && item.peer != PublicOSMessages.me)
          GlassContextMenuItem(
            icon: Icons.block_rounded,
            label: l10n.conversationSettingsSheetBlockConversation,
            destructive: true,
            onTap: () => _block(item.peer),
          ),
      ],
    );
  }

  /// The home SSP drops what a blocked account sends. The row leaves the
  /// list; the account's chat (found by search, or its profile) offers Unblock.
  Future<void> _block(String peer) async {
    final l10n = context.l10n;
    try {
      await PublicOSMessages.setBlocked(peer, true);
    } catch (e) {
      debugPrint('[messages] block from the list FAILED: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.conversationSettingsSheetConsentUpdateFailed)),
      );
    }
  }

  void _newGroup() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const NewGroupPage()));
  }

  Future<void> _newRoom() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final id = await Navigator.of(context).push(CupertinoPageRoute<String>(builder: (_) => const NewGroupPage.room()));
    if (id == null || !mounted) return;
    await _loadGroups();
    if (mounted) AppNav.onOpenChat?.call(_groupOf(id), id);
  }

  /// The link a chat can be shared by: a room that is there, a group that
  /// takes requests.
  ChatLink? _linkOf(_Item item) {
    final view = _groups[item.peer];
    if (item.isRoom) {
      return PublicOSRooms.isGone(item.peer) ? null : ChatLink(item.peer, PublicOSRooms.get(item.peer)!.owner, room: true);
    }
    return view != null && view.isIn && view.byAsking ? ChatLink(item.peer, view.owner, room: false) : null;
  }

  Future<void> _endRoom(String id, Future<void> Function(BuildContext, String) step) async {
    final l10n = context.l10n, messenger = ScaffoldMessenger.of(context);
    try {
      await step(context, id);
    } catch (e) {
      debugPrint('[rooms] not done: $e');
      messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupNotDone))));
    }
  }

  void _toggleRequests() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_searchCtrl.text.isNotEmpty) _searchCtrl.clear();
    setState(() => _showRequests = !_showRequests);
  }

  void _openSettings() {
    showMessagesSettingsSheet(context).then((_) {
      // A setting may have changed: the rows read the banner setting.
      if (mounted) _loadBannerSetting();
    });
  }

  // ---- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final waiting = _invitations.length + PublicOSMessages.requests.value.length;
    if (waiting == 0) _showRequests = false; // the last one was answered

    return Column(
      children: [
        _SearchField(
          controller: _searchCtrl,
          tokens: tokens,
          isSearching: _searching,
        ),
        MessagesChipBar(
          requests: waiting,
          showingRequests: _showRequests,
          onTapRequests: _toggleRequests,
          onTapNewGroup: _newGroup,
          onTapNewRoom: _newRoom,
          onTapSettings: _openSettings,
        ),
        Expanded(
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(color: tokens.starkWhite, strokeWidth: 2),
                )
              : _buildList(tokens),
        ),
      ],
    );
  }

  /// What waits for an answer: the invitations to groups, then the people.
  Widget _buildRequests(GlassTokens tokens) {
    final l10n = context.l10n;
    final asking = PublicOSMessages.requests.value;
    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: tokens.starkWhite,
      backgroundColor: tokens.surfaceElevated,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
        itemCount: _invitations.length + asking.length,
        itemBuilder: (context, index) {
          if (index < _invitations.length) {
            final i = _invitations[index];
            return AnswerRow(
              key: ValueKey('invitation-${i.group}'),
              contact: groupContact(i.group, i.look, unnamed: l10n.groupUnnamed),
              line: l10n.groupInviteFrom(_nameOf(i.by)),
              busy: _answering.contains(i.group),
              onAccept: () => _answer(i, yes: true),
              onIgnore: () => _answer(i, yes: false),
              showBanner: _showBanner,
            );
          }
          final account = asking[index - _invitations.length].account;
          return AnswerRow(
            key: ValueKey('request-$account'),
            contact: _asking(account),
            line: l10n.messagesRequestLine,
            busy: _answering.contains(account),
            onAccept: () => _answerPerson(account, yes: true),
            onIgnore: () => _answerPerson(account, yes: false),
            onTap: () => AppNav.toProfile(context, account),
            showBanner: _showBanner,
          );
        },
      ),
    );
  }

  Widget _buildList(GlassTokens tokens) {
    if (_showRequests && _query.trim().isEmpty) return _buildRequests(tokens);
    final rows = _rows;
    if (rows.isEmpty) {
      return RefreshIndicator(
        onRefresh: _onRefresh,
        color: tokens.starkWhite,
        backgroundColor: tokens.surfaceElevated,
        child: ListView(
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.5,
              child: _EmptyState(tokens: tokens, hasQuery: _query.trim().isNotEmpty),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: tokens.starkWhite,
      backgroundColor: tokens.surfaceElevated,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final item = rows[index];
          return ConversationRow(
            key: ValueKey('chat-${item.peer}'),
            contact: item.contact,
            lastMessage: item.last,
            preview: _previewOf(item),
            showTime: !item.waiting,
            onTap: () => _openChat(item),
            room: item.isRoom,
            // a group has only "Mark as read" in its menu for now
            onSecondaryTap: item.found || item.waiting || (item.isGroup && !item.isRoom && item.unread == 0 && _linkOf(item) == null)
                ? null
                : (pos) => _showMenu(item, pos),
            iconSize: 56,
            isNew: false,
            unreadCount: item.unread,
            showBanner: _showBanner,
            selected: widget.selectedInboxId == item.peer,
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Search field
// ---------------------------------------------------------------------------

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final GlassTokens tokens;
  final bool isSearching;

  const _SearchField({
    required this.controller,
    required this.tokens,
    required this.isSearching,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Container(
        // Borderless, matching the contacts pane's field and the shell's
        // borderless direction: one tone step down from the list
        // panel carries the edge, no hairline, so the two columns read as
        // one design.
        decoration: BoxDecoration(
          color: tokens.glassFill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: TextField(
          controller: controller,
          style: TextStyle(
            fontFamily: 'SpaceGrotesk',
            color: tokens.starkWhite,
            fontSize: 14,
          ),
          cursorColor: tokens.starkWhite,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: tokens.textDim,
            ),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                if (isSearching) {
                  return Padding(
                    padding: const EdgeInsets.all(10),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        color: tokens.textDim,
                        strokeWidth: 2,
                      ),
                    ),
                  );
                }
                if (value.text.isEmpty) return const SizedBox.shrink();
                return IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: tokens.textDim,
                  ),
                  splashRadius: 16,
                  onPressed: controller.clear,
                );
              },
            ),
            hintText: context.l10n.messagesViewSearchHint,
            hintStyle: TextStyle(
              fontFamily: 'SpaceGrotesk',
              color: tokens.textDim,
              fontSize: 13,
            ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 12,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty state
// ---------------------------------------------------------------------------

class _EmptyState extends StatelessWidget {
  final GlassTokens tokens;
  final bool hasQuery;

  const _EmptyState({
    required this.tokens,
    required this.hasQuery,
  });

  @override
  Widget build(BuildContext context) {
    final IconData icon;
    final String title;
    final String subtitle;
    if (hasQuery) {
      icon = Icons.search_off_rounded;
      title = context.l10n.messagesViewEmptyNoMatchesTitle;
      subtitle = context.l10n.messagesViewEmptyNoMatchesSubtitle;
    } else {
      icon = Icons.message_outlined;
      title = context.l10n.messagesViewEmptyNoConversationsTitle;
      subtitle = context.l10n.messagesViewEmptyNoConversationsSubtitle;
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: tokens.textDim),
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: tokens.starkWhite,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: tokens.textDim,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
