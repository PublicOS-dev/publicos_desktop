import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:zero_cached_image/zero_cached_image.dart';

import 'package:publicos_desktop/widgets/growing_list.dart';
import 'package:publicos_desktop/widgets/glass_context_menu.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

// The pieces a new group and a group's settings share.

/// Asks before a step. True = go on.
/// [danger]: it takes something away, and its button says so.
Future<bool> confirmGroupStep(BuildContext context, String title, String body, String action, {bool danger = true}) async {
  final tokens = GlassTokens.of(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
      backgroundColor: tokens.surfaceDeep,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        title,
        style: TextStyle(
          fontFamily: 'SpaceGrotesk',
          color: tokens.starkWhite,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: Text(
        body,
        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13, height: 1.4),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(
            dialog.l10n.dlgCancel,
            style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(
            action,
            style: TextStyle(fontFamily: 'SpaceGrotesk', color: danger ? tokens.softDanger : tokens.starkWhite, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
  return yes == true;
}

/// Turns a chat room on and off, and the status its people see while it is off.
class RoomSwitch extends StatelessWidget {
  final bool on;
  final TextEditingController note;
  final GlassTokens tokens;
  final ValueChanged<bool> onSwitch;

  /// Not null when the status was changed while the room is off.
  final VoidCallback? onSaveNote;
  const RoomSwitch(
      {super.key, required this.on, required this.note, required this.tokens, required this.onSwitch, this.onSaveNote});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final save = onSaveNote;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
            decoration: BoxDecoration(color: tokens.glassFill, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    on ? l10n.roomIsOn : l10n.roomOff,
                    style: TextStyle(
                        fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                Switch(
                  value: on,
                  onChanged: onSwitch,
                  activeThumbColor: tokens.starkWhite,
                  activeTrackColor: tokens.borderMedium,
                  inactiveThumbColor: tokens.textDim,
                  inactiveTrackColor: tokens.borderSubtle,
                ),
              ],
            ),
          ),
          // a status is for a room that is off
          GrowIn(
            child: on
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: GroupNameField(controller: note, tokens: tokens, hint: l10n.roomNoteHint, maxLines: 3, maxLength: ChatRoom.maxNote),
                  ),
          ),
          GrowIn(
            child: save == null
                ? null
                : Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: save,
                child: Text(
                  l10n.roomNoteSave,
                  style: TextStyle(
                      fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks, and closes a chat room of this account for everyone; what was said in
/// it stays on this device. Throws when that could not be done.
Future<void> closeRoom(BuildContext context, String id) async {
  final l10n = context.l10n;
  if (!await confirmGroupStep(context, l10n.roomCloseTitle, l10n.roomCloseBody, l10n.roomClose)) return;
  await PublicOSRooms.close(id);
}

/// Asks, and takes a chat room off this account's list; one of this account
/// ends for everyone. Throws when that could not be done.
Future<void> deleteRoom(BuildContext context, String id) async {
  final l10n = context.l10n;
  final body = PublicOSRooms.isGone(id)
      ? l10n.roomDeleteGoneBody
      : PublicOSRooms.get(id)?.owner == PublicOSMessages.me
          ? l10n.roomDeleteOwnBody
          : l10n.roomDeleteBody;
  if (!await confirmGroupStep(context, l10n.roomDeleteTitle, body, l10n.roomDelete)) return;
  await PublicOSRooms.remove(id);
}

class GroupSectionHeader extends StatelessWidget {
  final String label;
  const GroupSectionHeader({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'SpaceGrotesk',
          color: GlassTokens.of(context).textDim,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

/// The group's picture, in the shape groups have.
class GroupPicture extends StatelessWidget {
  final String url;
  final GlassTokens tokens;
  const GroupPicture({super.key, required this.url, required this.tokens});

  static const double _size = 56;

  @override
  Widget build(BuildContext context) {
    final empty = Icon(Icons.group_outlined, size: 24, color: tokens.textDim);
    final shown = Uri.tryParse(url)?.hasAbsolutePath ?? false;
    return Container(
      width: _size,
      height: _size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.glassFill,
        borderRadius: BorderRadius.circular(_size * 0.15),
      ),
      child: url.isEmpty || !shown
          ? empty
          : ZeroCachedImage(
              imageUrl: url,
              fit: BoxFit.cover,
              width: _size,
              height: _size,
              placeholder: (_, __) => empty,
              errorWidget: (_, __, ___) => Icon(Icons.broken_image_outlined, size: 24, color: tokens.textDim),
            ),
    );
  }
}

class GroupNameField extends StatelessWidget {
  final TextEditingController controller;
  final GlassTokens tokens;
  final String? hint;
  final int maxLines, maxLength;
  const GroupNameField({
    super.key,
    required this.controller,
    required this.tokens,
    this.hint,
    this.maxLines = 1,
    this.maxLength = 80,
  });

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: color, width: width),
        );
    return TextField(
      controller: controller,
      textCapitalization: TextCapitalization.sentences,
      minLines: 1,
      maxLines: maxLines,
      maxLength: maxLength,
      style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 15),
      cursorColor: tokens.starkWhite,
      decoration: InputDecoration(
        hintText: hint ?? context.l10n.newGroupNameHint,
        hintStyle: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 15),
        counterText: '',
        filled: true,
        fillColor: tokens.surfaceElevated,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
        border: border(tokens.borderSubtle, 1),
        enabledBorder: border(tokens.borderSubtle, 1),
        focusedBorder: border(tokens.borderMedium, 1.5),
      ),
    );
  }
}

/// One thing a group's owner decides, and who may do it. A tap opens the
/// choices where the finger is.
class _WhoRow extends StatelessWidget {
  final String label;
  final String value;
  final List<String> choices;
  final GlassTokens tokens;

  /// Null = shown, not changed.
  final ValueChanged<String>? onChanged;
  const _WhoRow({
    required this.label,
    required this.value,
    required this.choices,
    required this.tokens,
    required this.onChanged,
  });

  String _name(BuildContext context, String who) => switch (who) {
        'anyone' => context.l10n.newGroupWhoEveryone,
        'admins' => context.l10n.newGroupWhoAdmins,
        ChatRoom.citizens => context.l10n.roomWhoCitizens,
        'ask' => context.l10n.groupJoinAsking,
        'invited' => context.l10n.groupJoinInvited,
        _ when int.tryParse(who) != null => who,
        _ => context.l10n.newGroupWhoOwner,
      };

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return InkWell(
      onTapUp: change == null ? null : (d) => GlassContextMenu.show(
        context,
        position: d.globalPosition,
        frosted: true,
        items: [
          for (final c in choices)
            GlassContextMenuItem(
              iconBuilder: (size, color) =>
                  c == value ? Icon(Icons.check_rounded, size: size, color: color) : SizedBox(width: size, height: size),
              label: _name(context, c),
              onTap: () => change(c),
            ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        // side by side; the answer goes under the label when both do not fit
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  color: tokens.starkWhite,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      _name(context, value),
                      style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13),
                    ),
                  ),
                  if (change != null) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: tokens.textDim),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The group's description, and that it is not encrypted.
class GroupAboutField extends StatelessWidget {
  final TextEditingController controller;
  final GlassTokens tokens;

  /// A chat room says it of all of it, once: not here again.
  final bool room;
  const GroupAboutField({super.key, required this.controller, required this.tokens, this.room = false});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GroupNameField(
            controller: controller,
            tokens: tokens,
            hint: l10n.groupAboutHint,
            maxLines: 4,
            maxLength: 500,
          ),
          if (!room) const SizedBox(height: 6),
          if (!room) Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              l10n.groupAboutNote,
              style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 12, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Who may do what in a group: how people come in (`join`) and the five things
/// its owner decides. In a chat
/// room: who comes in, writes, takes people out and turns it off, and how many fit.
class GroupWhoList extends StatelessWidget {
  final Map<String, dynamic> who;

  /// Null = shown, not changed.
  final void Function(String what, String who)? onChanged;
  final bool room;
  const GroupWhoList({super.key, required this.who, this.onChanged, this.room = false});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final change = onChanged;
    return Material(
      color: tokens.glassFill,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (room)
            for (final (what, label, choices) in [
              (ChatRoom.mayJoin, l10n.roomWhoJoin, const ['anyone', ChatRoom.citizens]),
              (GroupMay.write, l10n.newGroupWhoWrite, const ['anyone', ChatRoom.citizens, 'admins', 'owner']),
              (GroupMay.kick, l10n.newGroupWhoKick, const ['admins', 'owner']),
              (ChatRoom.maySwitch, l10n.roomWhoSwitch, const ['admins', 'owner']),
              ('max', l10n.roomMax, const ['10', '25', '50', '100', '250', '500']),
            ])
              _WhoRow(
                label: label,
                value: '${who[what] ?? 500}',
                choices: choices,
                tokens: tokens,
                onChanged: change == null ? null : (v) => change(what, v),
              )
          else ...[
            _WhoRow(
              label: l10n.groupWhoJoin,
              value: who['join'] == 'ask' ? 'ask' : 'invited',
              choices: const ['invited', 'ask'],
              tokens: tokens,
              onChanged: change == null ? null : (v) => change('join', v),
            ),
          for (final (what, label) in [
            (GroupMay.write, l10n.newGroupWhoWrite),
            (GroupMay.invite, l10n.newGroupWhoInvite),
            (GroupMay.kick, l10n.newGroupWhoKick),
            (GroupMay.look, l10n.newGroupWhoLook),
            (GroupMay.money, l10n.newGroupWhoMoney),
          ])
            _WhoRow(
              label: label,
              value: groupWho(jsonEncode(who), what),
              // nobody lets anyone take people out
              choices: [if (what != GroupMay.kick) 'anyone', 'admins', 'owner'],
              tokens: tokens,
              onChanged: change == null ? null : (v) => change(what, v),
            ),
          ],
        ],
      ),
    );
  }
}
