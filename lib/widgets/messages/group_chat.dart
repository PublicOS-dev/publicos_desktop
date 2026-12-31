import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/growing_list.dart';
import 'package:publicos_desktop/widgets/messages/answer_row.dart';
import 'package:publicos_desktop/widgets/messages/chat_tabs.dart';
import 'package:publicos_desktop/widgets/messages/group_words.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/screens/chat_screen.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

/// The browser's chat tab of a group: the chat screen every conversation uses,
/// with what the group lets this account do. For one it is invited to, or back
/// to, the invitation and its two answers are over the messages.
class GroupChat extends StatefulWidget {
  final String group;
  final Contact contact;
  final ValueChanged<VoidCallback?>? onChatSettingsAvailable;

  const GroupChat({super.key, required this.group, required this.contact, this.onChatSettingsAvailable});

  @override
  State<GroupChat> createState() => _GroupChatState();
}

class _GroupChatState extends State<GroupChat> {
  StreamSubscription<String>? _sub;
  GroupView? _view;
  GroupInvitation? _invitation;
  Contact? _from; // who invites
  bool _read = false, _answering = false;

  @override
  void initState() {
    super.initState();
    _sub = PublicOSGroups.changes.stream.where((g) => g == widget.group).listen((_) => _load());
    PublicOSMessages.connected.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    PublicOSMessages.connected.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!PublicOSMessages.isStarted) return; // `connected` calls again
    try {
      final view = await groupOrRoom(widget.group);
      final invitation = (view == null || const {'removed', 'left'}.contains(view.status)) && !PublicOSRooms.isRoom(widget.group)
          ? await PublicOSGroups.invitationTo(widget.group) : null;
      Contact? from;
      if (invitation != null) {
        final by = invitation.by;
        from = await PublicOSContacts.getContact(EthereumAddress.fromHex(by)) ??
            await PublicOSContacts.resolveByIdentifier(by) ??
            Contact(displayName: shortAccount(by), publicosAddress: EthereumAddress.fromHex(by));
      }
      if (!mounted) return;
      setState(() {
        _view = view;
        _invitation = invitation;
        _from = from;
        _read = true;
      });
    } catch (e) {
      debugPrint('[groups] ${widget.group} could not be read: $e');
    }
  }

  Future<void> _answer({required bool yes}) async {
    setState(() => _answering = true);
    try {
      yes ? await PublicOSGroups.accept(widget.group) : await PublicOSGroups.decline(widget.group);
    } catch (e) {
      debugPrint('[groups] the answer to ${widget.group} FAILED: $e');
      if (mounted) {
        final l10n = context.l10n;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupAnswerFailed))));
      }
    } finally {
      await _load();
      if (mounted) setState(() => _answering = false);
    }
  }

  /// A chat room: how many are in, that it is not encrypted, and only what may
  /// be written there.
  Widget _room(GroupView view) => ListenableBuilder(
        listenable: Listenable.merge([PublicOSRooms.state, PublicOSRooms.here, PublicOSRooms.note]),
        builder: (context, _) {
          final l10n = context.l10n;
          final open = PublicOSRooms.state.value == RoomState.open;
          final no = roomCannotWrite(l10n, view);
          return SimpleChatScreen(
            contact: widget.contact,
            inboxId: widget.group,
            room: true,
            cannotWrite: no,
            topNote: PublicOSRooms.state.value == RoomState.off && PublicOSRooms.note.value.isNotEmpty ? PublicOSRooms.note.value : null,
            topAsk: ChatTabAsk(chat: view),
            aboveInput: no != null && !open
                ? null
                : '${open ? l10n.roomHere(PublicOSRooms.here.value) : l10n.roomConnecting} · ${l10n.roomNotEncrypted}',
            onChatSettingsAvailable: widget.onChatSettingsAvailable,
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final view = _view, from = _invitation == null ? null : _from, l10n = context.l10n;
    if (view != null && PublicOSRooms.isRoom(widget.group)) return _room(view);
    final link = view == null && _read ? openedChatLinks[widget.group] : null;
    return SimpleChatScreen(
      contact: widget.contact,
      inboxId: widget.group,
      topAsk: Column(mainAxisSize: MainAxisSize.min, children: [
        GrowIn(
          child: from == null
              ? null
              : AskStrip(
                  contact: from,
                  line: l10n.groupInviteFrom(from.displayName),
                  answers: [
                    AnswerButton(label: l10n.messagesIgnore, quiet: true, onTap: _answering ? null : () => _answer(yes: false)),
                    AnswerButton(label: l10n.publicContactsAccept, onTap: _answering ? null : () => _answer(yes: true)),
                  ],
                ),
        ),
        if (view != null && view.isIn) ChatTabAsk(chat: view),
      ]),
      cannotWrite: view != null ? groupCannotWrite(l10n, view) : (_read ? l10n.groupNotIn : null),
      inPlaceOfInput: link == null || link.room || from != null ? null : GroupDoor(link: link),
      canMoney: view?.can.contains(GroupMay.money) ?? false,
      onChatSettingsAvailable: widget.onChatSettingsAvailable,
    );
  }
}
