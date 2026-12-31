import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/l10n/app_localizations.dart';

/// An account in few characters, for one this device has no name of yet.
String shortAccount(String a) => a.length < 10 ? a : '${a.substring(0, 6)}…${a.substring(a.length - 4)}';

/// The line of something that happened in a group (who joined, what changed),
/// for the Messages list and the group's chat. [nameOf] gives an account's name.
String groupNoticeLine(AppLocalizations l10n, GroupNotice n, String Function(String account) nameOf) {
  final me = PublicOSMessages.me;
  final person = n.accounts.firstOrNull ?? n.by;
  // who did it: the person themself for joined, left and asks
  final actor = switch (n.kind) { 'joined' || 'left' || 'asks' => person, _ => n.by };
  final who = actor == me ? 'you' : 'other';
  final name = nameOf(actor);
  return switch (n.kind) {
    'created' => l10n.groupNoticeCreated(who, name),
    'opened' => l10n.roomNoticeOpened(who, name),
    'joined' => l10n.groupNoticeJoined(who, name),
    'left' => l10n.groupNoticeLeft(who, name),
    'removed' => l10n.groupNoticeRemoved(person == me ? 'me' : who, name, nameOf(person)),
    'admins' => l10n.groupNoticeAdmins(who, name),
    'look' => l10n.groupNoticeLook(who, name),
    'closed' => l10n.groupNoticeClosed(who, name),
    'asks' => l10n.groupNoticeAsks(name),
    _ => l10n.groupNoticeSettings(who, name),
  };
}

/// The Messages list's line for the last thing in a group: a notice, or a
/// message with who wrote it.
String groupLastLine(
    AppLocalizations l10n, String languageCode, OwnMessageRow row, Message message, String Function(String account) nameOf,
    {String? line}) {
  final notice = PublicOSMessages.noticeOf(row);
  if (notice != null) return groupNoticeLine(l10n, notice, nameOf);
  line ??= PublicOSConversations.messageLine(
      message, MessageWords.of(languageCode, mine: row.outgoing, inGroup: true));
  if (!row.outgoing) return '${nameOf(row.sender ?? '')}: $line';
  // the other kinds say "You sent…" by themselves
  return message.body?.isNotEmpty == true ? l10n.groupLineYou(line) : line;
}

/// A group as the rows draw it: its name, its picture and a colour that stays
/// the same for the same group.
Contact groupContact(String group, Map<String, dynamic>? look, {required String unnamed}) {
  final name = look?['name'], picture = look?['picture'];
  const colors = [0xFF42A5F5, 0xFF26A69A, 0xFFAB47BC, 0xFFFFA726, 0xFFEC407A, 0xFF9CCC65, 0xFF7E57C2, 0xFF26C6DA];
  return Contact(
    displayName: name is String && name.trim().isNotEmpty ? name.trim() : unnamed,
    xmtpConversationTopic: PublicOSMessages.topicOf(group),
    records: [
      Record.asProfile(key: 'profile.color', value: '${colors[(int.tryParse(group.substring(0, 2), radix: 16) ?? 0) % colors.length]}'),
      if (picture is String && picture.isNotEmpty) Record.asProfile(key: 'profile.avatar', value: picture),
    ],
  );
}

/// A group, or a chat room as the screens of a group show it. Null when this
/// device has neither.
Future<GroupView?> groupOrRoom(String id) async =>
    await PublicOSRooms.view(id) ?? (PublicOSRooms.isRoom(id) ? null : await PublicOSGroups.get(id));

/// Why this account can not write in the chat room on the screen, or null
/// when it can.
String? roomCannotWrite(AppLocalizations l10n, GroupView r) {
  if (!r.isIn) return l10n.roomClosed;
  switch (PublicOSRooms.state.value) {
    case RoomState.gone:
      return l10n.roomClosed;
    case RoomState.off:
      return l10n.roomOff;
    case RoomState.full:
      return l10n.roomFull;
    case RoomState.refused:
      return switch (PublicOSRooms.why) {
        'CITIZENS_ONLY' => l10n.roomOnlyCitizensJoin,
        'PUT_OUT' => l10n.roomYouAreOut,
        _ => l10n.roomNotReached,
      };
    case RoomState.connecting || RoomState.open:
  }
  if (r.can.contains(GroupMay.write)) return null;
  return switch (r.settings[GroupMay.write]) {
    ChatRoom.citizens => l10n.roomOnlyCitizensWrite,
    'owner' => l10n.groupOnlyOwnerWrites,
    _ => l10n.groupOnlyAdminsWrite,
  };
}

/// Why this account can not write in a group, or null when it can.
String? groupCannotWrite(AppLocalizations l10n, GroupView g) {
  switch (g.status) {
    case 'waiting':
      return l10n.groupWaiting;
    case 'left':
      return l10n.groupOverLeft;
    case 'removed':
      return l10n.groupOverRemoved;
    case 'closed':
      return l10n.groupOverClosed;
  }
  if (g.problem.isNotEmpty || g.hidden) return l10n.groupNeedsRestart;
  if (g.can.contains(GroupMay.write)) return null;
  return g.settings[GroupMay.write] == 'owner' ? l10n.groupOnlyOwnerWrites : l10n.groupOnlyAdminsWrite;
}
