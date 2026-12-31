import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/glass_context_menu.dart';
import 'package:publicos_desktop/widgets/growing_list.dart';
import 'package:publicos_desktop/widgets/inline_flow_host.dart';
import 'package:publicos_desktop/widgets/messages/answer_row.dart';
import 'package:publicos_desktop/widgets/messages/chat_tabs.dart';
import 'package:publicos_desktop/widgets/messages/group_form.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/widgets/pixel_rain_loading_label.dart';
import 'package:publicos_desktop/widgets/profile_image_picker.dart';
import 'package:publicos_desktop/widgets/system_app_scaffold.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/screens/new_group_page.dart';
import 'package:publicos_desktop/router_helpers.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

/// The one place a group chat or a chat room is managed: a tall dialog, opened
/// by the gear. [media] draws its page of files and reading.
Future<String?> showGroupSettings(BuildContext context,
        {required String group, required Widget Function(VoidCallback back) media}) =>
    showDialog<String>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        child: SizedBox(
          width: DialogWidth.l,
          height: MediaQuery.of(dialogCtx).size.height * 0.9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: GroupChatSettings(group: group, media: media),
          ),
        ),
      ),
    );

enum _Page { main, look, who, invited, asks, out, tab, media }

/// A group's settings: its name and picture, who may do what, its people, and
/// the way out. What this account may not change is shown, not offered.
class GroupChatSettings extends StatefulWidget {
  final String group;
  final Widget Function(VoidCallback back) media;
  const GroupChatSettings({super.key, required this.group, required this.media});

  @override
  State<GroupChatSettings> createState() => _GroupChatSettingsState();
}

class _GroupChatSettingsState extends State<GroupChatSettings> with SingleTickerProviderStateMixin {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _pictureCtrl = TextEditingController();
  final TextEditingController _aboutCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<String>? _changes, _moves, _gone;
  GroupView? _view;
  Map<String, Contact> _contacts = const {};
  bool _loading = true;
  bool _busy = false;
  _Page _at = _Page.main;

  /// The page over the main one; still there while it slides out.
  _Page? _sub;
  late final AnimationController _slide =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 280))
        ..addStatusListener((s) {
          if (s == AnimationStatus.dismissed && mounted) setState(() => _sub = null);
        });
  late final Animation<double> _in =
      CurvedAnimation(parent: _slide, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  /// A chat room: who has it open is listed, not who is in it.
  bool get _room => PublicOSRooms.isRoom(widget.group);
  List<String> _here = const [];
  bool _told = false; // the server said who is in

  /// What the room's server says of it: on or off, its status, how long it keeps messages.
  RoomPage? _page;
  final TextEditingController _noteCtrl = TextEditingController();
  String _note = ''; // what the field was last filled with

  /// Before the server has answered, what the connection to the room says.
  bool get _off => _page?.off ?? PublicOSRooms.state.value == RoomState.off;

  /// This account turns the room on and off: the switch is shown.
  bool get _switches =>
      _room &&
      PublicOSRooms.canSwitch(widget.group) &&
      (_page != null || PublicOSRooms.state.value == RoomState.off || PublicOSRooms.state.value == RoomState.open);

  void _fillNote(String note) {
    if (_noteCtrl.text.trim() == _note) _noteCtrl.text = note;
    _note = note;
  }

  /// Who was put out of the room, for who may do that.
  List<String> _out = const [];

  /// What the fields were last filled with.
  String _name = '', _picture = '', _about = '';

  /// A picture uploaded here; it is deleted again when it is not saved.
  int? _uploaded;

  static String _text(Object? v) => v is String ? v.trim() : '';

  @override
  void initState() {
    super.initState();
    for (final c in [_nameCtrl, _pictureCtrl, _aboutCtrl, _searchCtrl, _noteCtrl]) {
      c.addListener(_redraw);
    }
    _changes = PublicOSGroups.changes.stream.where((g) => g == widget.group).listen((_) => _load());
    _moves = PublicOSRooms.moves.stream.where((g) => g == widget.group).listen((_) => _loadHere());
    // the room is no longer in the list: nothing is left to set
    _gone = PublicOSRooms.removed.stream.where((g) => g == widget.group).listen((_) {
      if (mounted) Navigator.of(context).pop();
    });
    PublicOSMessages.connected.addListener(_onConnected);
    PublicOSRooms.state.addListener(_onRoomState);
    if (_room && PublicOSRooms.state.value == RoomState.off) _fillNote(PublicOSRooms.note.value);
    _loadContacts();
    _onConnected();
  }

  @override
  void dispose() {
    _slide.dispose();
    _changes?.cancel();
    _moves?.cancel();
    _gone?.cancel();
    PublicOSMessages.connected.removeListener(_onConnected);
    PublicOSRooms.state.removeListener(_onRoomState);
    _noteCtrl.dispose();
    _nameCtrl.dispose();
    _pictureCtrl.dispose();
    _aboutCtrl.dispose();
    _searchCtrl.dispose();
    final left = _uploaded;
    // while a change is being saved the group may already have it
    if (left != null && !_busy) unawaited(PublicOSSsp.deleteMedia(left));
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _loadContacts() async {
    try {
      final stored = await PublicOSContacts.getStoredContacts();
      if (!mounted) return;
      setState(
        () => _contacts = {
          for (final c in stored)
            if (c.publicosAddress != null) c.publicosAddress!.eip55With0x.toLowerCase(): c,
        },
      );
    } catch (e) {
      debugPrint('[groups] the contacts could not be read: $e');
    }
  }

  /// Shows what this device has, and asks the group's server what is new: an
  /// invitation sent from somewhere else is not told to this device.
  void _onConnected() {
    _load();
    if (PublicOSMessages.isStarted && !_room) unawaited(PublicOSGroups.refresh(widget.group));
  }

  /// The room on the screen came on, went off or was deleted.
  void _onRoomState() {
    if (_room) unawaited(_loadHere());
  }

  /// What the room's server says, and who has it open. A server that does not
  /// tell who: only how many.
  Future<void> _loadHere() async {
    if (PublicOSRooms.isGone(widget.group)) {
      _here = _out = const [];
      return _redraw();
    }
    try {
      final page = await PublicOSRooms.look(RoomAddress(widget.group, PublicOSRooms.get(widget.group)!.owner));
      if (!mounted) return;
      _fillNote(page.note);
      setState(() => _page = page);
    } catch (e) {
      debugPrint('[rooms] the room could not be read: $e');
    }
    try {
      final p = await PublicOSRooms.people(widget.group);
      if (!mounted) return;
      setState(() {
        _here = p.here;
        _told = true;
        _out = p.out ?? const [];
      });
      if (_at == _Page.out && _out.isEmpty) _go(_Page.main);
    } catch (e) {
      debugPrint('[rooms] who is in could not be read: $e');
      _redraw();
    }
  }

  Future<void> _load() async {
    if (!PublicOSMessages.isStarted) return; // `connected` calls again
    GroupView? view;
    try {
      view = await groupOrRoom(widget.group);
    } catch (e) {
      debugPrint('[groups] ${widget.group} could not be read: $e');
    }
    if (!mounted) return;
    if (view != null) _fill(view);
    setState(() {
      _view = view ?? _view;
      _loading = false;
    });
    final owner = view?.owner;
    if (owner != null && !_contacts.containsKey(owner)) {
      unawaited(_MemberRowState.find(owner).then((_) => _redraw()));
    }
    if (_room) await _loadHere();
  }

  /// Puts the group's name, picture and description in the fields, except over what is
  /// being typed.
  void _fill(GroupView view) {
    final name = _text(view.look['name']), picture = _text(view.look['picture']);
    if (_nameCtrl.text.trim() == _name) _nameCtrl.text = name;
    if (_pictureCtrl.text.trim() == _picture) _pictureCtrl.text = picture;
    if (_aboutCtrl.text.trim() == _about) _aboutCtrl.text = view.about.trim();
    _about = view.about.trim();
    _name = name;
    _picture = picture;
  }

  bool get _isOwner => _view?.owner == PublicOSMessages.me;

  bool get _aboutChanged => _isOwner && _aboutCtrl.text.trim() != _about;

  bool get _lookChanged => _nameCtrl.text.trim() != _name || _pictureCtrl.text.trim() != _picture;

  /// Runs one change, says [done] or why not, and reads the group again.
  Future<bool> _run(Future<void> Function() change, {String? done}) async {
    if (_busy) return false;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    var ok = false;
    try {
      await change();
      ok = true;
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      debugPrint('[groups] change FAILED: $e');
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e == GroupError.noLook ? l10n.groupRestartNeedsName : localizedError(l10n, e, fallback: l10n.groupNotDone),
          ),
        ),
      );
    }
    if (!mounted) return ok;
    setState(() => _busy = false);
    await _load();
    return ok;
  }

  Future<bool> _confirm(String title, String body, String action) async {
    return await confirmGroupStep(context, title, body, action) && mounted;
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final name = _nameCtrl.text.trim(), picture = _pictureCtrl.text.trim();
    final about = _aboutCtrl.text.trim();
    final look = _lookChanged ? {'name': name, 'picture': picture.isEmpty ? null : picture} : null;
    final settings = _aboutChanged ? {'about': about.isEmpty ? null : about} : null;
    final ok = await _run(() => _room
        ? PublicOSRooms.change(widget.group, look: look, settings: settings)
        : PublicOSGroups.change(widget.group, look: look, settings: settings));
    if (!ok) return;
    _uploaded = null; // the group has it now
    if (mounted) _go(_Page.main);
  }

  Future<void> _invite() async {
    await showFlowPageDialog<void>(
      context,
      page: NewGroupPage.invite(group: widget.group, members: _view!.members),
    );
  }

  Future<void> _letIn(String account) async {
    await _run(() => PublicOSGroups.approve(widget.group, account));
    if (mounted && _at == _Page.asks && (_view?.asks.isEmpty ?? true)) _go(_Page.main);
  }

  /// A profile was picked for the chat to be a tab of.
  Future<void> _pickTab(Contact who) async {
    if (!await pickChatTab(context, _view!, who) || !mounted) return;
    await _load();
    if (mounted) _go(_Page.main);
  }

  Future<void> _kick(String account) async {
    final l10n = context.l10n;
    if (!await _confirm(l10n.groupKickTitle(_nameOf(account)), l10n.groupKickBody, l10n.groupKick)) return;
    await _run(() => PublicOSGroups.change(widget.group, kick: [account]));
  }

  Future<void> _setAdmin(String account, bool admin) => _run(() => _room
      ? PublicOSRooms.change(widget.group, admins: [..._view!.admins.where((a) => a != account), if (admin) account])
      : PublicOSGroups.change(widget.group, addAdmins: [if (admin) account], removeAdmins: [if (!admin) account]));

  Future<void> _putOut(String account, {required bool out}) async {
    final l10n = context.l10n;
    if (out && !await _confirm(l10n.groupKickTitle(_nameOf(account)), l10n.roomPutOutBody, l10n.roomPutOut)) return;
    await _run(() => PublicOSRooms.putOut(widget.group, account, out: out));
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context), l10n = context.l10n, view = _view!;
    if (!_room && !view.byAsking) {
      // the link is of no use until people may ask
      if (!await confirmGroupStep(context, l10n.groupLinkOnTitle, l10n.groupLinkOnBody, l10n.groupLinkOn, danger: false)) return;
      if (!await _run(() => PublicOSGroups.change(widget.group, settings: {'join': 'ask'}))) return;
      if (!mounted) return;
    }
    final link = ChatLink(widget.group, view.owner, room: _room).url;
    await Clipboard.setData(ClipboardData(text: link));
    messenger.showSnackBar(SnackBar(content: Text(l10n.roomLinkCopied)));
  }

  Future<void> _closeRoom() => _run(() => closeRoom(context, widget.group));

  Future<void> _delete() => _run(() => deleteRoom(context, widget.group));

  /// Turns the room on or off, or saves its status while it is off.
  Future<void> _turn({required bool on}) {
    // the status shows only while the room is off: nothing unseen is sent
    if (on || !_off) _noteCtrl.clear();
    return _run(() => PublicOSRooms.turn(widget.group, off: !on, note: _noteCtrl.text.trim()));
  }

  Future<void> _restart() async {
    final l10n = context.l10n;
    if (!await _confirm(l10n.groupRestart, l10n.groupRestartBody, l10n.groupRestart)) return;
    final name = _nameCtrl.text.trim();
    await _run(() => PublicOSGroups.restart(widget.group, name: name.isEmpty ? null : name), done: l10n.groupRestarted);
  }

  Future<void> _leave() async {
    final l10n = context.l10n;
    if (!await _confirm(l10n.groupLeave, l10n.groupLeaveBody, l10n.groupLeave)) return;
    await _run(() => PublicOSGroups.leave(widget.group));
  }

  Future<void> _close() async {
    final l10n = context.l10n;
    if (!await _confirm(l10n.groupClose, l10n.groupCloseBody, l10n.groupClose)) return;
    await _run(() => PublicOSGroups.close(widget.group));
  }

  String _nameOf(String account) =>
      (_contacts[account] ?? _MemberRowState._found[account])?.displayName ?? shortAccount(account);

  bool _matches(String account) {
    final query = _searchCtrl.text.trim().toLowerCase();
    return query.isEmpty || account.contains(query) || _nameOf(account).toLowerCase().contains(query);
  }

  /// The owner, the admins, then everyone else by name, less what the search
  /// leaves out.
  List<String> _people(GroupView view, [List<String>? of]) {
    int rank(String a) => a == view.owner ? 0 : (view.admins.contains(a) ? 1 : 2);
    return (of ?? (_room ? _here : view.members))
        .where(_matches)
        .toList()
      ..sort((a, b) {
        final d = rank(a).compareTo(rank(b));
        return d != 0 ? d : _nameOf(a).toLowerCase().compareTo(_nameOf(b).toLowerCase());
      });
  }

  /// Opens a page of the sheet. What was typed and not saved does not stay.
  void _go(_Page to) {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _searchCtrl.clear();
    if (_at == _Page.look) {
      _nameCtrl.text = _name;
      _pictureCtrl.text = _picture;
      _aboutCtrl.text = _about;
      final left = _uploaded;
      _uploaded = null;
      if (left != null) unawaited(PublicOSSsp.deleteMedia(left));
    }
    setState(() {
      _at = to;
      if (to != _Page.main) _sub = to;
    });
    to == _Page.main ? _slide.reverse() : _slide.forward();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final sub = _sub;
    // built once; the slide only moves them
    final main = _framed(_Page.main, tokens);
    final over = sub == null
        ? null
        : ColoredBox(key: ValueKey(sub), color: tokens.surfaceDeep, child: _framed(sub, tokens));
    return PopScope<Object?>(
      canPop: _at == _Page.main,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _go(_Page.main);
      },
      child: Scaffold(
        backgroundColor: tokens.surfaceDeep,
        body: AnimatedBuilder(
          animation: _slide,
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              // the main page stays under the others, where it was scrolled to
              Offstage(
                offstage: _slide.isCompleted,
                child: FractionalTranslation(
                  translation: Offset(-0.3 * _in.value, 0),
                  child: main,
                ),
              ),
              if (over != null) FractionalTranslation(translation: Offset(1 - _in.value, 0), child: over),
            ],
          ),
        ),
      ),
    );
  }

  /// A page of the sheet with its title, which moves with it.
  Widget _framed(_Page page, GlassTokens tokens) {
    final l10n = context.l10n;
    final view = _view;
    // it has its own title
    if (page == _Page.media) return widget.media(() => _go(_Page.main));
    return Column(
      children: [
        SizedBox(
          height: 60,
          child: Row(
            children: [
              if (page == _Page.main)
                const SizedBox(width: 20)
              else
                IconButton(
                  icon: Icon(Icons.chevron_left_rounded, size: 28, color: tokens.starkWhite),
                  onPressed: () => _go(_Page.main),
                ),
              Expanded(
                child: Text(
                  switch (page) {
                    _Page.look => l10n.groupEdit,
                    _Page.who => l10n.groupWho,
                    _Page.invited => l10n.groupOpenInvitations,
                    _Page.asks => l10n.groupAsking,
                    _Page.out => l10n.roomOut,
                    _Page.tab => l10n.chatTabFor,
                    _ => l10n.browserTabSettings,
                  },
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    color: tokens.starkWhite,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, color: tokens.starkWhite),
                onPressed: () => Navigator.pop(context),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
        Expanded(
          child: view == null
              ? (_loading
                  ? const PixelRainLoadingCorner(safeBottom: true)
                  : Center(
                      child: Text(
                        l10n.groupNotDone,
                        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim),
                      ),
                    ))
              : AbsorbPointer(
                  absorbing: _busy,
                  child: page == _Page.tab ? ChatTabPicker(onPicked: _pickTab) : _list(page, view, tokens),
                ),
        ),
      ],
    );
  }

  Widget _list(_Page page, GroupView view, GlassTokens tokens) {
    final rows = switch (page) {
      _Page.look => _lookPage(view, tokens),
      _Page.who => _whoPage(view, tokens),
      _Page.invited => [
          for (final a in _sorted(view.invited)) _MemberRow(key: ValueKey('invited $a'), account: a, known: _contacts[a]),
        ],
      _Page.asks => [
          for (final a in _sorted(view.asks))
            _MemberRow(
              key: ValueKey('asks $a'),
              account: a,
              known: _contacts[a],
              action: AnswerButton(label: context.l10n.groupLetIn, onTap: _busy ? null : () => _letIn(a)),
            ),
        ],
      _Page.out => [for (final a in _people(view, _out)) _outRow(a)],
      _ => _mainPage(view, tokens),
    };
    return ListView.builder(
      padding: EdgeInsets.only(bottom: 40 + MediaQuery.viewPaddingOf(context).bottom),
      itemCount: rows.length,
      itemBuilder: (context, i) => rows[i],
    );
  }

  List<String> _sorted(List<String> of) =>
      [...of]..sort((a, b) => _nameOf(a).toLowerCase().compareTo(_nameOf(b).toLowerCase()));

  List<Widget> _mainPage(GroupView view, GlassTokens tokens) {
    final l10n = context.l10n;
    // who may turn a room on sees that it is off on the switch
    final trouble = _room
        ? (PublicOSRooms.state.value == RoomState.off && PublicOSRooms.canSwitch(widget.group)
            ? null
            : roomCannotWrite(l10n, view))
        : !view.isIn || view.problem.isNotEmpty || view.hidden
            ? groupCannotWrite(l10n, view)
            : null;
    final mayLook = view.isIn && view.can.contains(GroupMay.look);
    final owner = _contacts[view.owner] ??
        _MemberRowState._found[view.owner] ??
        Contact(displayName: shortAccount(view.owner), publicosAddress: EthereumAddress.fromHex(view.owner));
    final dim = TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13, height: 1.4);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Row(
          children: [
            // the same picture its row and its bar show
            GlassContactIcon(
              contact: groupContact(widget.group, view.look, unnamed: _room ? l10n.roomUnnamed : l10n.groupUnnamed),
              size: 48,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _name.isEmpty ? (_room ? l10n.roomUnnamed : l10n.groupUnnamed) : _name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      color: tokens.starkWhite,
                      fontSize: 18,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  // the owner: a tap opens their profile
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      // the profile opens under this dialog
                      final dialog = Navigator.of(context);
                      AppNav.toContact(context, owner);
                      dialog.pop();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.groupHost, style: dim),
                          const SizedBox(width: 6),
                          GlassContactIcon(contact: owner, size: 20),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(owner.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: dim),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (mayLook)
              TextButton(
                onPressed: () => _go(_Page.look),
                child: Text(
                  l10n.groupEdit,
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    color: tokens.starkWhite,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
      // what may arrive late grows into its place
      GrowIn(
        child: _about.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: SizedBox(width: double.infinity, child: Text(_about, style: dim.copyWith(fontSize: 14))),
              ),
      ),
      GrowIn(
        child: trouble == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(trouble, style: dim.copyWith(color: tokens.fallbackAccent)),
                ),
              ),
      ),
      if (_room && view.isIn)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(_page == null ? l10n.roomOpenNoteNew : l10n.roomOpenNote(_page!.hours), style: dim),
        ),
      if (_room && view.isIn)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(l10n.roomReportNote, style: dim),
        ),
      // an owner's new phone may not have the name: it is written here again,
      // for "Restart group"
      if (!_room && _isOwner && _name.isEmpty && !mayLook)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: GroupNameField(controller: _nameCtrl, tokens: tokens),
        ),
      GrowIn(
        child: !_switches
            ? null
            : RoomSwitch(
                on: !_off,
                note: _noteCtrl,
                tokens: tokens,
                onSwitch: (on) => _turn(on: on),
                onSaveNote: _off && _noteCtrl.text.trim() != _note ? () => _turn(on: false) : null,
              ),
      ),
      if (_room ? view.isIn : view.members.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Row(
            children: [
              Expanded(child: GroupSectionHeader(label: _count(view).toUpperCase())),
              if (view.isIn && (_room || view.can.contains(GroupMay.invite)))
                Padding(
                  // level with the header, whose words sit low in it
                  padding: const EdgeInsets.only(top: 12),
                  child: TextButton.icon(
                    onPressed: _room ? _share : _invite,
                    icon: Icon(
                      _room ? Icons.link_rounded : Icons.person_add_alt_1_rounded,
                      size: 16,
                      color: tokens.starkWhite,
                    ),
                    label: Text(
                      _room ? l10n.roomShare : l10n.newGroupWhoInvite,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        color: tokens.starkWhite,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ..._peopleList(view, tokens),
      GrowIn(
        child: view.tab == null && !(_isOwner && view.isIn)
            ? null
            : ChatTabSection(
          chat: view,
          onPick: () => _go(_Page.tab),
          onOpen: (c) {
            // the profile opens under this dialog
            final dialog = Navigator.of(context);
            AppNav.toContact(context, c);
            dialog.pop();
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: Material(
          color: tokens.glassFill,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              GrowIn(
                child: view.asks.isEmpty || !view.can.contains(GroupMay.invite)
                    ? null
                    : _Line(l10n.groupAsking, '${view.asks.length}', () => _go(_Page.asks), tokens),
              ),
              if (!_room && view.isIn && (view.byAsking || _isOwner)) _Line(l10n.roomShare, '', _share, tokens),
              _Line(l10n.groupWho, '', () => _go(_Page.who), tokens),
              GrowIn(
                child: view.invited.isEmpty
                    ? null
                    : _Line(l10n.groupOpenInvitations, '${view.invited.length}', () => _go(_Page.invited), tokens),
              ),
              GrowIn(child: _out.isEmpty ? null : _Line(l10n.roomOut, '${_out.length}', () => _go(_Page.out), tokens)),
              _Line(l10n.groupMedia, '', () => _go(_Page.media), tokens),
            ],
          ),
        ),
      ),
      ..._ways(view, tokens.softDanger),
    ];
  }

  String _count(GroupView view) => _room
      ? context.l10n.roomHere(_here.isEmpty ? PublicOSRooms.here.value : _here.length)
      : context.l10n.groupPeople(view.members.length);

  /// The owner and the admins of a room who do not have it open.
  List<String> _away(GroupView view) => _told && !_off && view.isIn
      ? _people(view, [
          for (final a in {view.owner, ...view.admins})
            if (!_here.contains(a)) a,
        ])
      : const [];

  List<Widget> _lookPage(GroupView view, GlassTokens tokens) {
    final l10n = context.l10n;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Row(
          children: [
            GroupPicture(url: _pictureCtrl.text.trim(), tokens: tokens),
            const SizedBox(width: 12),
            Expanded(
              child: GroupNameField(controller: _nameCtrl, tokens: tokens, hint: _room ? l10n.roomNameHint : null),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        child: ProfileImagePicker(
          controller: _pictureCtrl,
          isAvatar: true,
          showPreview: false,
          noServerMessage: l10n.createGroupPageNoSspMessage,
          dismissedWarningPrefsKey: 'new_group_no_server_dismissed',
          onUploaded: (id) => _uploaded = id,
          onUploadDeleted: () => _uploaded = null,
        ),
      ),
      if (_isOwner) GroupAboutField(controller: _aboutCtrl, tokens: tokens, room: _room),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: SystemAppActionButton(
          label: _busy ? l10n.groupChatSettingsSaving : l10n.groupChatSettingsSaveChanges,
          icon: Icons.save_rounded,
          onTap: _busy || _nameCtrl.text.trim().isEmpty || !(_lookChanged || _aboutChanged) ? null : _save,
        ),
      ),
    ];
  }

  static const double _rowHeight = 60; // of _MemberRow
  static const String _awayHeader = '-', _awayMark = '-';

  /// The people, at most ten rows tall and scrolling inside, with a search
  /// once they are more than that. A room's list ends with its owner and
  /// admins who are not there.
  List<Widget> _peopleList(GroupView view, GlassTokens tokens) {
    final l10n = context.l10n;
    final away = _away(view), searching = _searchCtrl.text.trim().isNotEmpty;
    final ids = [
      ..._people(view),
      if (away.isNotEmpty) _awayHeader,
      for (final a in away) '$_awayMark$a',
    ];
    return [
      GrowIn(
        child: (_room ? _here : view.members).length <= 10 && !searching
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: GroupNameField(
                  controller: _searchCtrl,
                  tokens: tokens,
                  hint: l10n.groupChatSettingsSearchHint,
                ),
              ),
      ),
      GrowIn(
        child: ids.isEmpty && !searching
            ? null
            : GrowingList(
                ids: ids,
                animate: !searching,
                rowHeight: _rowHeight,
                // on a small screen some of the page stays in reach around it
                maxHeight: math.min(10 * _rowHeight, MediaQuery.sizeOf(context).height * 0.65),
                row: (context, id) => id == _awayHeader
                    ? GroupSectionHeader(label: l10n.roomAway.toUpperCase())
                    : _member(view, id.startsWith(_awayMark) ? id.substring(1) : id, tokens),
              ),
      ),
    ];
  }

  List<Widget> _whoPage(GroupView view, GlassTokens tokens) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: GroupWhoList(
            who: view.settings,
            room: _room,
            onChanged: view.isIn && _isOwner
                ? (what, who) => _run(
                      () => _room
                          ? PublicOSRooms.change(widget.group, settings: {what: int.tryParse(who) ?? who})
                          : PublicOSGroups.change(widget.group, settings: {what: who}),
                    )
                : null,
          ),
        ),
        if (!_isOwner)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(
              context.l10n.groupWhoOnlyOwner,
              style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13),
            ),
          ),
      ];

  Widget _outRow(String a) => _MemberRow(
        key: ValueKey('out $a'),
        account: a,
        known: _contacts[a],
        menu: [
          GlassContextMenuItem(
            iconBuilder: (size, color) => Icon(Icons.undo_rounded, size: size, color: color),
            label: context.l10n.roomLetBack,
            onTap: () => _putOut(a, out: false),
          ),
        ],
      );

  /// The ways out of it.
  List<Widget> _ways(GroupView view, Color danger) {
    final l10n = context.l10n;
    Widget button(String label, IconData icon, VoidCallback onTap, {Color? accent}) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: SystemAppActionButton(label: label.toUpperCase(), icon: icon, onTap: onTap, accent: accent),
        );
    return [
      const SizedBox(height: 12),
      if (_room) ...[
        if (PublicOSRooms.canClose(widget.group))
          button(l10n.roomClose, Icons.cancel_outlined, _closeRoom, accent: danger),
        button(l10n.roomDelete, Icons.delete_outline_rounded, _delete, accent: danger),
      ] else if (view.isIn) ...[
        if (_isOwner) ...[
          button(l10n.groupRestart, Icons.restart_alt_rounded, _restart),
          button(l10n.groupClose, Icons.cancel_outlined, _close, accent: danger),
        ] else
          button(l10n.groupLeave, Icons.logout_rounded, _leave, accent: danger),
      ],
    ];
  }

  Widget _member(GroupView view, String account, GlassTokens tokens) {
    final l10n = context.l10n;
    final me = account == PublicOSMessages.me;
    final owner = account == view.owner, admin = view.admins.contains(account);
    final mayKick = view.isIn && !me && !owner && view.can.contains(GroupMay.kick) && (_isOwner || !admin);
    final mayAdmin = view.isIn && _isOwner && !owner;
    return _MemberRow(
      key: ValueKey(account),
      account: account,
      known: _contacts[account],
      role: owner ? l10n.groupRoleOwner : (admin ? l10n.groupChatSettingsRoleAdmin : null),
      menu: [
        if (mayAdmin)
          GlassContextMenuItem(
            iconBuilder: (size, color) => Icon(Icons.shield_outlined, size: size, color: color),
            label: admin ? l10n.groupChatSettingsRemoveAdmin : l10n.groupChatSettingsMakeAdmin,
            onTap: () => _setAdmin(account, !admin),
          ),
        if (mayKick)
          GlassContextMenuItem(
            iconBuilder: (size, color) => Icon(Icons.person_remove_alt_1_outlined, size: size, color: color),
            label: _room ? l10n.roomPutOut : l10n.groupKick,
            onTap: () => _room ? _putOut(account, out: true) : _kick(account),
          ),
      ],
    );
  }
}

/// One person of the group. A tap opens their profile; the dots, what this
/// account may do about them.
class _MemberRow extends StatefulWidget {
  final String account;

  /// The person as this device holds them; null = looked up on chain.
  final Contact? known;
  final String? role;
  final List<GlassContextMenuItem> menu;

  /// In place of the dots.
  final Widget? action;
  const _MemberRow({super.key, required this.account, this.known, this.role, this.menu = const [], this.action});

  @override
  State<_MemberRow> createState() => _MemberRowState();
}

class _MemberRowState extends State<_MemberRow> {
  // account -> who it is, for people who are not in this device's contacts
  static final Map<String, Contact> _found = {};

  @override
  void initState() {
    super.initState();
    if (widget.known == null && _found[widget.account] == null) _find();
  }

  /// Looks an account up once.
  static Future<void> find(String account) async {
    if (_found.containsKey(account)) return;
    try {
      final c = await PublicOSContacts.resolveByIdentifier(account);
      if (c != null) _found[account] = c;
    } catch (_) {
      // the account's short form stays
    }
  }

  Future<void> _find() async {
    await find(widget.account);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final contact =
        widget.known ??
        _found[widget.account] ??
        Contact(displayName: shortAccount(widget.account), publicosAddress: EthereumAddress.fromHex(widget.account));
    final role = widget.role;
    return InkWell(
      onTap: () {
        // the profile opens under this dialog
        final dialog = Navigator.of(context);
        AppNav.toContact(context, contact);
        dialog.pop();
      },
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 8),
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              GlassContactIcon(contact: contact, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  contact.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    color: tokens.starkWhite,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (role != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    role,
                    style: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      color: tokens.textDim,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              if (widget.action != null) Padding(padding: const EdgeInsets.only(right: 12), child: widget.action) else SizedBox(
                width: 40,
                child: widget.menu.isEmpty
                    ? null
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => GlassContextMenu.show(
                          context,
                          position: d.globalPosition,
                          frosted: true,
                          items: widget.menu,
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
    );
  }
}

/// A row that opens a page of the sheet.
class _Line extends StatelessWidget {
  final String label, value;
  final VoidCallback onTap;
  final GlassTokens tokens;
  const _Line(this.label, this.value, this.onTap, this.tokens);

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      color: tokens.starkWhite,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(value, style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13)),
                Icon(Icons.chevron_right_rounded, size: 20, color: tokens.textDim),
              ],
            ),
          ),
        ),
      );
}
