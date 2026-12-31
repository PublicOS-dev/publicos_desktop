import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/utils/notification_sound.dart';

// DELTA(desktop): a centered glass dialog, and the chime's own player.
Future<void> showMessageSoundSheet(BuildContext context, MessageSound picked, ValueChanged<MessageSound> onPicked) => showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: DialogWidth.m, maxHeight: MediaQuery.of(dialogCtx).size.height * 0.85),
          child: MessageSoundSheet(picked: picked, onPicked: onPicked),
        ),
      ),
    );

String messageSoundName(BuildContext context, MessageSound s) => s == MessageSounds.device
    ? context.l10n.desktopMessageSoundBell
    : s == MessageSounds.silence
        ? context.l10n.messageSoundSilence
        : s.name;

/// The sound of a new message on this device. Pressing one plays it and keeps
/// it at once; [onPicked] is told.
class MessageSoundSheet extends StatefulWidget {
  const MessageSoundSheet({super.key, required this.picked, required this.onPicked, this.play, this.keep = MessageSounds.choose});

  final MessageSound picked;
  final ValueChanged<MessageSound> onPicked;

  /// Stand-ins for a test.
  final Future<void> Function(MessageSound)? play;
  final Future<bool> Function(MessageSound) keep;

  @override
  State<MessageSoundSheet> createState() => _MessageSoundSheetState();
}

class _MessageSoundSheetState extends State<MessageSoundSheet> {
  late MessageSound _picked = widget.picked, _kept = widget.picked;
  bool _failed = false;

  Future<void> _play(MessageSound s) => NotificationSound.instance.preview(s);

  Future<void> _pick(MessageSound s) async {
    setState(() {
      _picked = s;
      _failed = false;
    });
    unawaited((widget.play ?? _play)(s));
    final ok = await widget.keep(s);
    if (ok) {
      _kept = s;
      widget.onPicked(s);
    }
    // the last press is the one that counts
    if (!ok && mounted && _picked == s) {
      setState(() {
        _picked = _kept;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context), l10n = context.l10n;
    String title(MessageSoundGroup g) => switch (g) {
          MessageSoundGroup.birds => l10n.messageSoundBirds,
          MessageSoundGroup.chip => l10n.messageSoundChip,
          MessageSoundGroup.sciFi => l10n.messageSoundSciFi,
          MessageSoundGroup.warm => l10n.messageSoundWarm,
          MessageSoundGroup.small => l10n.messageSoundSmall,
        };
    Widget words(String text, {bool strong = false, bool failed = false}) => Padding(
          padding: EdgeInsets.fromLTRB(4, strong ? 12 : 0, 4, 6),
          child: Text(text,
              style: TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  color: failed ? tokens.softDanger : tokens.textDim,
                  fontSize: 12,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                  height: 1.3)),
        );
    Widget tile(MessageSound s, String name) => _SoundTile(name: name, icon: s == MessageSounds.silence ? Icons.notifications_off_outlined : Icons.play_arrow_rounded, picked: _picked == s, onTap: () => _pick(s), tokens: tokens);
    // two side by side; one under the other when large text would break the names
    Widget pair(Widget a, Widget b) => LayoutBuilder(
          builder: (context, box) => box.maxWidth / (MediaQuery.textScalerOf(context).scale(14) / 14) < 245
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 8), b])
              : Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]),
        );
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceDeep,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.borderSubtle, width: 1),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(l10n.messageSound,
                        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
                  ),
                  IconButton(icon: Icon(Icons.close_rounded, color: tokens.starkWhite), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    words(_failed ? l10n.messageSoundNotKept : l10n.messageSoundHint, failed: _failed),
                    pair(tile(MessageSounds.device, l10n.desktopMessageSoundBell), tile(MessageSounds.silence, l10n.messageSoundSilence)),
                    for (final g in MessageSounds.groups.entries) ...[
                      words(title(g.key), strong: true),
                      for (var i = 0; i < g.value.length; i += 2)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                          child: pair(tile(g.value[i], g.value[i].name), tile(g.value[i + 1], g.value[i + 1].name)),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SoundTile extends StatelessWidget {
  const _SoundTile({required this.name, required this.icon, required this.picked, required this.onTap, required this.tokens});
  final String name;
  final IconData icon;
  final bool picked;
  final VoidCallback onTap;
  final GlassTokens tokens;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: picked,
        child: Material(
          color: tokens.glassFill,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12), side: BorderSide(color: picked ? tokens.connectedAccent : tokens.borderSubtle)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Icon(picked ? Icons.check_circle_rounded : icon, size: 20, color: picked ? tokens.connectedAccent : tokens.textDim),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(name,
                        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 14, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}
