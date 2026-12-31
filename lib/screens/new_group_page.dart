import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';
import 'package:publicos_desktop/widgets/explorer_chip.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/grid_settings_sheet.dart';
import 'package:publicos_desktop/widgets/messages/group_form.dart';
import 'package:publicos_desktop/widgets/pixel_rain_loading_label.dart';
import 'package:publicos_desktop/widgets/pixel_rain_loading_widget.dart';
import 'package:publicos_desktop/widgets/profile_image_picker.dart';

/// Makes a new group: whom to invite, then its name and picture.
///
/// A person is one account, whatever phones it has. Orgs are left out: they
/// have no chat of their own yet.
class NewGroupPage extends StatefulWidget {
  /// The group people are invited into; null = a new one is made.
  final String? group;

  /// Who is in [group] already: they are not offered.
  final List<String> members;

  /// A new chat room: nobody is invited, it is shared by its link. The page
  /// closes with its id.
  final bool room;

  const NewGroupPage({super.key})
      : group = null,
        room = false,
        members = const [];
  const NewGroupPage.room({super.key})
      : group = null,
        room = true,
        members = const [];
  const NewGroupPage.invite({super.key, required String this.group, required this.members}) : room = false;

  @override
  State<NewGroupPage> createState() => _NewGroupPageState();
}

/// The grid's order: the people you last talked to first, or A to Z.
enum _SortMode { recent, az }

class _NewGroupPageState extends State<NewGroupPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Contact> _people = const [];
  final List<Contact> _picked = [];

  /// Who the search found on chain, shown first with a ring.
  Contact? _found;
  int _searchTurn = 0;
  String _query = '';
  _SortMode _sortMode = _SortMode.recent;

  /// The place of each account in the Messages list, 0 the most recent.
  Map<String, int> _recent = const {};
  bool _loading = true;
  bool _searching = false;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _pictureCtrl = TextEditingController();
  final TextEditingController _aboutCtrl = TextEditingController();

  /// Who may do what: `anyone`, `admins` or `owner`.
  late final Map<String, String> _who = widget.room ? {
    ChatRoom.mayJoin: 'anyone',
    GroupMay.write: 'anyone',
    GroupMay.kick: 'admins',
    ChatRoom.maySwitch: 'owner',
    'max': '100',
  } : {
    GroupMay.write: 'anyone',
    GroupMay.invite: 'admins',
    GroupMay.kick: 'admins',
    GroupMay.look: 'admins',
    GroupMay.money: 'anyone',
  };
  late bool _details = widget.room; // the second step is shown
  bool _creating = false;

  /// A chat room that starts turned off, with this status.
  bool _off = false;
  final TextEditingController _noteCtrl = TextEditingController();

  /// A picture uploaded here; it is deleted again when no group is made.
  int? _uploaded;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    _nameCtrl.addListener(_redraw);
    _pictureCtrl.addListener(_redraw);
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _pictureCtrl.dispose();
    _aboutCtrl.dispose();
    _noteCtrl.dispose();
    final left = _uploaded;
    if (left != null) unawaited(PublicOSSsp.deleteMedia(left));
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  /// The account a person is invited by, or null when it can not be invited.
  String? _accountOf(Contact c) {
    final a = c.publicosAddress?.eip55With0x.toLowerCase();
    if (a == null || c.isGroupChat == true || c.isOrgAccount == true) return null;
    return a == PublicOSMessages.me || widget.members.contains(a) ? null : a;
  }

  Future<void> _load() async {
    final people = <String, Contact>{};
    var recent = const <String, int>{};
    try {
      for (final c in await PublicOSContacts.getStoredContacts()) {
        final a = _accountOf(c);
        if (a != null) people.putIfAbsent(a, () => c);
      }
      final talks = await PublicOSMessages.watchConversations().first;
      recent = {for (final (i, t) in talks.indexed) t.peer: i};
    } catch (e) {
      debugPrint('[groups] the contacts could not be read: $e');
    }
    if (!mounted) return;
    setState(() {
      _people = people.values.toList();
      _recent = recent;
      _loading = false;
    });
  }

  /// Names filter as you type; the same text is also looked up on chain, an
  /// exact name or an address.
  Future<void> _onSearchChanged() async {
    final query = _searchCtrl.text.trim();
    if (query == _query) return;
    final turn = ++_searchTurn;
    setState(() {
      _query = query;
      _found = null;
      _searching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    Contact? found;
    try {
      found = await PublicOSContacts.resolveByIdentifier(query);
    } catch (_) {
      // nobody found: the names that match are still shown
    }
    if (!mounted || turn != _searchTurn) return;
    setState(() {
      _found = found != null && _accountOf(found) != null ? found : null;
      _searching = false;
    });
  }

  bool _isPicked(Contact c) => _picked.any((p) => _accountOf(p) == _accountOf(c));

  Contact? get _shownFound => _found != null && !_isPicked(_found!) ? _found : null;

  List<Contact> get _shown {
    final query = _query.toLowerCase();
    final found = _found == null ? null : _accountOf(_found!);
    final list = _people
        .where((c) =>
            _accountOf(c) != found && !_isPicked(c) && (query.isEmpty || c.displayName.toLowerCase().contains(query)))
        .toList();
    int byName(Contact a, Contact b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    if (_sortMode == _SortMode.az) return list..sort(byName);
    int place(Contact c) => _recent[_accountOf(c)] ?? _recent.length;
    return list
      ..sort((a, b) {
        final d = place(a).compareTo(place(b));
        return d != 0 ? d : byName(a, b);
      });
  }

  void _pick(Contact c) {
    setState(() => _picked.add(c));
    if (_query.isNotEmpty) _searchCtrl.clear();
  }

  void _toDetails() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _details = true);
  }

  /// Invites the picked people into the group this page was opened for.
  Future<void> _invite() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _creating = true);
    try {
      final answers = await PublicOSGroups.invite(widget.group!, [for (final c in _picked) _accountOf(c)!]);
      final missed = answers.values.where((e) => e != null).length;
      messenger.showSnackBar(SnackBar(
        content: Text(missed == 0 ? l10n.newGroupInvitedNote(_picked.length) : l10n.groupInviteMissed(missed)),
      ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('[groups] nobody was invited: $e');
      if (!mounted) return;
      setState(() => _creating = false);
      messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupNotDone))));
    }
  }

  bool get _canCreate => _nameCtrl.text.trim().isNotEmpty && !_creating;

  Future<void> _create() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final picture = _pictureCtrl.text.trim();
    final about = _aboutCtrl.text.trim();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _creating = true);
    try {
      if (widget.room) {
        final room = await PublicOSRooms.create(
          look: {'name': _nameCtrl.text.trim(), if (picture.isNotEmpty) 'picture': picture},
          settings: {for (final e in _who.entries) e.key: int.tryParse(e.value) ?? e.value, if (about.isNotEmpty) 'about': about},
          off: _off,
          note: _off ? _noteCtrl.text.trim() : '',
        );
        _uploaded = null; // the room has it now
        messenger.showSnackBar(SnackBar(content: Text(l10n.roomCreated)));
        if (mounted) Navigator.of(context).pop(room.id);
        return;
      }
      final group = await PublicOSGroups.create(
        look: {'name': _nameCtrl.text.trim(), if (picture.isNotEmpty) 'picture': picture},
        settings: {..._who, if (about.isNotEmpty) 'about': about},
      );
      _uploaded = null; // the group has it now
      var missed = _picked.length;
      try {
        final answers = await PublicOSGroups.invite(group.id, [for (final c in _picked) _accountOf(c)!]);
        missed = answers.values.where((e) => e != null).length;
      } catch (e) {
        debugPrint('[groups] nobody was invited: $e');
      }
      messenger.showSnackBar(SnackBar(
        content: Text(missed == 0 ? l10n.newGroupCreated : l10n.newGroupCreatedMissed(missed)),
      ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('[groups] create FAILED: $e');
      if (!mounted) return;
      setState(() => _creating = false);
      messenger.showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: !widget.room ? l10n.newGroupFailed : e is MessagesRefused && e.code == 'TOO_MANY_ROOMS' ? l10n.roomTooMany : l10n.roomFailed))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    return PopScope(
      canPop: (!_details || widget.room) && !_creating,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_creating && !widget.room) setState(() => _details = false);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
        child: Scaffold(
          backgroundColor: tokens.background,
          appBar: AppBar(
            backgroundColor: tokens.background,
            elevation: 0,
            scrolledUnderElevation: 0,
            iconTheme: IconThemeData(color: tokens.starkWhite),
            title: Text(
              widget.room
                  ? l10n.messagesChipBarNewRoom
                  : widget.group != null
                  ? l10n.newGroupWhoInvite
                  : (_details ? l10n.createGroupPageDetailsTitle : l10n.messagesChipBarNewGroup),
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: tokens.starkWhite,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            centerTitle: false,
            actions: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                child: _details
                    ? _BarButton(
                        label: l10n.createChannelPageCreate,
                        loading: _creating,
                        onTap: _canCreate ? _create : null,
                      )
                    : _BarButton(
                        label: widget.group != null ? l10n.groupInvite : l10n.createGroupPageNextButton,
                        loading: _creating,
                        onTap: _picked.isEmpty || _creating ? null : (widget.group != null ? _invite : _toDetails),
                      ),
              ),
            ],
          ),
          body: _details ? _detailsStep(tokens) : _peopleStep(tokens),
        ),
      ),
    );
  }

  Widget _peopleStep(GlassTokens tokens) => Column(
        children: [
          _SearchField(controller: _searchCtrl, isSearching: _searching, tokens: tokens),
          _SortChips(mode: _sortMode, onChanged: (m) => setState(() => _sortMode = m)),
          if (_picked.isNotEmpty)
            _SelectedMembersStrip(
              picks: _picked,
              tokens: tokens,
              onRemove: (c) => setState(() => _picked.remove(c)),
            ),
          Expanded(
            child: _loading
                ? const PixelRainLoadingCorner(safeBottom: true)
                : _PeopleGrid(tokens: tokens, people: _shown, found: _shownFound, onTap: _pick),
          ),
        ],
      );

  Widget _detailsStep(GlassTokens tokens) {
    final l10n = context.l10n;
    return AbsorbPointer(
      absorbing: _creating,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          GroupSectionHeader(label: l10n.newGroupSectionLook),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Row(
              children: [
                GroupPicture(url: _pictureCtrl.text.trim(), tokens: tokens),
                const SizedBox(width: 12),
                Expanded(child: GroupNameField(controller: _nameCtrl, tokens: tokens, hint: widget.room ? l10n.roomNameHint : null)),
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
          GroupAboutField(controller: _aboutCtrl, tokens: tokens, room: widget.room),
          GroupSectionHeader(label: l10n.newGroupSectionWho),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: GroupWhoList(who: _who, room: widget.room, onChanged: (what, who) => setState(() => _who[what] = who)),
          ),
          if (widget.room)
            RoomSwitch(on: !_off, note: _noteCtrl, tokens: tokens, onSwitch: (on) => setState(() => _off = !on)),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 4),
            child: Text(
              widget.room ? l10n.roomOpenNoteNew : l10n.newGroupInvitedNote(_picked.length),
              style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 12, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _SortChips extends StatelessWidget {
  final _SortMode mode;
  final ValueChanged<_SortMode> onChanged;
  const _SortChips({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          ExplorerChip(
            label: context.l10n.createGroupPageSortRecent,
            icon: Icons.schedule_rounded,
            active: mode == _SortMode.recent,
            onTap: () => onChanged(_SortMode.recent),
          ),
          const SizedBox(width: 8),
          ExplorerChip(
            label: context.l10n.contactsViewSortAsc,
            icon: Icons.sort_by_alpha_rounded,
            active: mode == _SortMode.az,
            onTap: () => onChanged(_SortMode.az),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final bool isSearching;
  final GlassTokens tokens;
  const _SearchField({required this.controller, required this.isSearching, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Container(
        decoration: BoxDecoration(color: tokens.glassFill, borderRadius: BorderRadius.circular(12)),
        child: TextField(
          controller: controller,
          style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 14),
          cursorColor: tokens.starkWhite,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: tokens.textDim),
            suffixIcon: isSearching
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: PixelRainLoadingWidget(size: 16, showShadows: false),
                  )
                : controller.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        icon: Icon(Icons.close_rounded, size: 16, color: tokens.textDim),
                        splashRadius: 16,
                        onPressed: controller.clear,
                      ),
            hintText: context.l10n.createGroupPageSearchHint,
            hintStyle: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          ),
        ),
      ),
    );
  }
}

class _SelectedMembersStrip extends StatelessWidget {
  final List<Contact> picks;
  final GlassTokens tokens;
  final void Function(Contact) onRemove;
  const _SelectedMembersStrip({
    required this.picks,
    required this.tokens,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 80,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: picks.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final pick = picks[i];
          return _SelectedChip(
            pick: pick,
            tokens: tokens,
            onRemove: () => onRemove(pick),
          );
        },
      ),
    );
  }
}

class _SelectedChip extends StatelessWidget {
  final Contact pick;
  final GlassTokens tokens;
  final VoidCallback onRemove;
  const _SelectedChip({
    required this.pick,
    required this.tokens,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassContactIcon(contact: pick, size: 44),
              const SizedBox(height: 6),
              Text(
                pick.displayName,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
              fontFamily: 'SpaceGrotesk',
                  fontSize: 11,
                  color: tokens.starkWhite,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Positioned(
            right: 4,
            top: -4,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: tokens.softDanger,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.background, width: 2),
                ),
                child: Icon(
                  Icons.close_rounded,
                  size: 12,
                  color: tokens.starkWhite,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The people as in the Contacts tab: a face and a name, four across on a
/// phone and more where there is room. Who the search found on chain comes
/// first, with a ring.
class _PeopleGrid extends StatelessWidget {
  final GlassTokens tokens;
  final List<Contact> people;
  final Contact? found;
  final void Function(Contact) onTap;
  const _PeopleGrid({required this.tokens, required this.people, required this.found, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final all = [if (found != null) found!, ...people];
    if (all.isEmpty) return _Nobody(tokens: tokens);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth - 32;
      final columns = (width / 100).floor().clamp(4, 12);
      final geom = GridGeom.forWidth(
        width,
        columns,
        TextSizeOption.s,
        textScale: MediaQuery.textScalerOf(context).scale(100) / 100,
      );
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: GridGeom.gap,
          crossAxisSpacing: GridGeom.gap,
          mainAxisExtent: geom.tileH,
        ),
        itemCount: all.length,
        itemBuilder: (_, i) => _Person(
          contact: all[i],
          geom: geom,
          ring: found != null && i == 0,
          tokens: tokens,
          onTap: () => onTap(all[i]),
        ),
      );
    });
  }
}

class _Person extends StatelessWidget {
  final Contact contact;
  final GridGeom geom;
  final bool ring;
  final GlassTokens tokens;
  final VoidCallback onTap;
  const _Person({
    required this.contact,
    required this.geom,
    required this.ring,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            foregroundDecoration: ring
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(geom.iconSize * 0.40),
                    border: Border.all(color: tokens.connectedAccent, width: 1.5),
                  )
                : null,
            child: GlassContactIcon(contact: contact, size: geom.iconSize),
          ),
          const SizedBox(height: GridGeom.iconToText),
          SizedBox(
            height: geom.textBlockH,
            child: OverflowBox(
              minHeight: 0,
              maxHeight: double.infinity,
              alignment: Alignment.topCenter,
              child: Text(
                contact.displayName,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  color: tokens.starkWhite,
                  fontSize: geom.fontSize,
                  fontWeight: FontWeight.w600,
                  height: GridGeom.lineHeight,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Nobody extends StatelessWidget {
  final GlassTokens tokens;
  const _Nobody({required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_search_outlined, size: 56, color: tokens.textDim),
            const SizedBox(height: 14),
            Text(
              context.l10n.createGroupPageNoContactsMatch,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: tokens.starkWhite,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.createGroupPageNoContactsHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

/// The grey button at the top right, as on the new channel page.
class _BarButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onTap;
  const _BarButton({required this.label, this.loading = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final on = onTap != null;
    return Material(
      color: on ? tokens.surfaceElevated : tokens.surfaceDeep,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: on ? tokens.borderMedium : tokens.borderSubtle, width: 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Center(
            widthFactor: 1,
            child: loading
                ? const PixelRainLoadingWidget(size: 14, showShadows: false)
                // the bar keeps its height: the word grows a little, not past it
                : MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.25,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        color: on ? tokens.starkWhite : tokens.textDim,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

