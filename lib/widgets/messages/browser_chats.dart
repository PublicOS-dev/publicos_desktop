import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/messages/chat_tabs.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/utils/mature_accounts.dart';

/// The group chats and chat rooms of one browser: the one it has open, and
/// those that are tabs of the profile it shows.
///
/// A chat room stays entered while the browser is there, whatever tab is on
/// the screen, until another of its chats is opened.
class BrowserChats extends ChangeNotifier {
  BrowserChats({required this.unnamed, required this.onGone}) {
    _sub = PublicOSGroups.changes.stream.where((g) => g == _chat).listen((_) => load());
    _removed = PublicOSRooms.removed.stream.where((r) => r == _chat).listen(onGone);
    _changed = PublicOSChatTabs.changed.stream.listen(_onChanged);
    PublicOSMessages.connected.addListener(load);
  }

  /// The name of a chat that has none.
  final String Function(bool room) unnamed;

  /// The open chat room was taken off this device.
  final void Function(String chat) onGone;

  late final StreamSubscription<String> _sub, _removed;
  late final StreamSubscription<({String profile, List<Record> records})> _changed;

  /// The chats the profile and the chat itself agree on.
  List<ChatTab> tabs = const [];

  /// The open chat. It stays after its tab is left, for the header to shrink.
  String? get chat => _chat;
  String? _chat, _inRoom, _look, _name;
  RoomAddress? _at;

  /// How the open chat is drawn. Null until it was read.
  Contact? contact;

  /// The room a link or a tab named could not be opened.
  bool notReached = false;

  final Map<String, Contact> _faces = {};
  String? _profile;
  bool _ended = false;
  int _reads = 0;

  /// How [tab] is drawn in a list of tabs.
  Contact faceOf(ChatTab tab) => _faces[tab.chat] ?? groupContact(tab.chat, null, unnamed: _nameOf(tab));

  String _nameOf(ChatTab t) => t.name.trim().isEmpty ? unnamed(t.room) : t.name.trim();

  /// Reads which chats are tabs of [profile]. [fresh] asks the chats again.
  Future<void> readTabs(String profile, List<Record> records, {bool fresh = false}) async {
    _profile = profile.toLowerCase();
    final turn = ++_reads;
    final found = await PublicOSChatTabs.shownOn(profile, records, fresh: fresh);
    for (final t in found) {
      final look = await lookOf(t);
      if (look != null) _faces[t.chat] = groupContact(t.chat, look, unnamed: _nameOf(t));
    }
    if (_ended || turn != _reads) return;
    tabs = found;
    notifyListeners();
  }

  /// A profile's chats changed, here or on another screen.
  void _onChanged(({String profile, List<Record> records}) c) {
    if (_ended) return;
    if (c.profile == _profile) {
      unawaited(readTabs(c.profile, c.records, fresh: true)
          .catchError((Object e) => debugPrint('[browser] the chats of the profile could not be read: $e')));
    }
    if (_chat != null) notifyListeners(); // the open chat may be on it now, or no more
  }

  /// No profile is shown any more, only the open chat.
  void forgetProfile() {
    _reads++;
    _profile = null;
    tabs = const [];
  }

  /// A room tells anyone its name and picture; a group, only its people.
  static Future<Map<String, dynamic>?> lookOf(ChatTab t) async {
    try {
      if (!t.room) return (await PublicOSGroups.get(t.chat))?.look;
      return (PublicOSRooms.get(t.chat) ?? (await PublicOSRooms.look(RoomAddress(t.chat, t.owner))).room).lookMap;
    } catch (_) {
      return null; // the profile's name for it stands
    }
  }

  /// Opens [id]. [at] is a room's address, for one this device may not have
  /// yet, and [seen] how the caller drew the chat.
  Future<void> open(String id, {RoomAddress? at, Contact? seen}) {
    final tab = tabs.where((t) => t.chat == id).firstOrNull;
    if (_chat != id) {
      _chat = id;
      _look = null;
      contact = seen ?? (tab == null ? null : faceOf(tab));
      notReached = false;
      _at = null;
    }
    _name = tab == null ? _name : _nameOf(tab);
    _at = at ?? (tab != null && tab.room ? RoomAddress(tab.chat, tab.owner) : _at);
    // for who is not in it: its door
    if (tab != null && !tab.room) openedChatLinks[id] = ChatLink(id, tab.owner, room: false);
    return load();
  }

  /// Puts a room that was named by an address on the list, and goes in.
  Future<void> _comeIn(String id) async {
    await PublicOSRooms.load();
    final at = _at;
    if (at != null && !PublicOSRooms.isRoom(id) && PublicOSMessages.isStarted) {
      try {
        await PublicOSRooms.add(at);
        notReached = false;
      } catch (e) {
        debugPrint('[browser] the chat room could not be opened: $e');
        notReached = true;
      }
    }
    if (_ended || _chat != id || _inRoom == id) return;
    final before = _inRoom;
    _inRoom = PublicOSRooms.isRoom(id) ? id : null;
    if (_inRoom != null) unawaited(PublicOSRooms.enter(id));
    if (before != null) unawaited(PublicOSRooms.leave(before));
  }

  /// Reads the open chat from this device: nothing about it is on chain.
  Future<void> load() async {
    final id = _chat;
    if (id == null) return;
    Map<String, dynamic>? seen;
    try {
      await _comeIn(id);
      if (PublicOSRooms.isRoom(id)) {
        seen = PublicOSRooms.get(id)?.lookMap;
      } else if (PublicOSMessages.isStarted) {
        // not in it yet: as the invitation shows it
        seen = (await PublicOSGroups.get(id))?.look ?? (await PublicOSGroups.invitationTo(id))?.look;
      }
    } catch (e) {
      debugPrint('[browser] the chat could not be read: $e');
    }
    if (_ended || _chat != id) return;
    // the chat draws its list again for a new contact: only when it changed
    if (contact == null || (seen != null && '$seen' != _look)) {
      contact = groupContact(id, seen, unnamed: _name ?? unnamed(_at != null || PublicOSRooms.isRoom(id)));
      if (seen != null) _faces[id] = contact!;
      _look = '$seen';
    }
    notifyListeners();
  }

  /// The profile the open chat is a tab of, or null. A profile that asks for
  /// 18+ first is not brought to a chat opened on its own.
  Future<Contact?> profile() async {
    final id = _chat;
    if (id != null && readProfile != null) return readProfile!(id);
    try {
      final view = id == null ? null : await groupOrRoom(id);
      final on = view == null ? null : await PublicOSChatTabs.profileOf(view);
      if (on == null) return null;
      final c = await PublicOSContacts.resolveByIdentifier(EthereumAddress.fromHex(on).eip55With0x);
      return matureHidden(c) || _chat != id ? null : c;
    } catch (e) {
      debugPrint('[browser] whose tab the chat is could not be read: $e');
      return null;
    }
  }

  /// True when the open chat is no tab of [profile] any more: one of the two
  /// ends was taken away. Not known is not true.
  Future<bool> left(String profile) async {
    final id = _chat;
    if (id == null) return false;
    try {
      if (readProfile != null) return (await readProfile!(id)) == null;
      final view = await groupOrRoom(id);
      if (view == null) return false;
      return (await PublicOSChatTabs.profileOf(view))?.toLowerCase() != profile.toLowerCase();
    } catch (e) {
      debugPrint('[browser] whose tab the chat is could not be read: $e');
      return false;
    }
  }

  @visibleForTesting
  static Future<Contact?> Function(String chat)? readProfile;

  @override
  void dispose() {
    _ended = true;
    _sub.cancel();
    _removed.cancel();
    _changed.cancel();
    PublicOSMessages.connected.removeListener(load);
    final room = _inRoom;
    if (room != null) unawaited(PublicOSRooms.leave(room));
    super.dispose();
  }
}
