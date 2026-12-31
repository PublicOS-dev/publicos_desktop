import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Pages the welcome tour and "What's new" share.
const double kTourPageHPad = 36;

/// Render body copy with `**bold**` spans.
///
/// With the page headings gone, the body is the only thing telling the user
/// what the page is for — so the subject word carries the weight the title
/// used to: *your **bio***, *your **profile cards***.
/// A deliberately tiny parser: `**` toggles, nothing else is markup, and an
/// unclosed marker just renders the rest of the string bold rather than
/// throwing. Copy lives in the `.arb` files, so translators mark their own
/// keyword — which in Spanish is rarely the same word position.
Text richTourBody(String text, TextStyle base, Color boldColor) {
  final parts = text.split('**');
  return Text.rich(
    TextSpan(
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isOdd
                ? base.copyWith(
                    fontWeight: FontWeight.w700,
                    color: boldColor,
                  )
                : null,
          ),
      ],
      style: base,
    ),
  );
}

/// How a message travels, and who keeps what.
class MessagesTourPage extends StatelessWidget {
  /// Words above the drawing.
  final String? intro;

  const MessagesTourPage({super.key, this.intro});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TourPage(
      intro: intro,
      drawing: const MessageRoad(),
      body: l10n.onbMsgBody,
      rows: [
        TourRow(
          icon: Icons.dns_rounded,
          title: l10n.onbMsgServerTitle,
          subtitle: l10n.onbMsgServerSub,
        ),
        TourRow(
          icon: Icons.groups_rounded,
          title: l10n.onbMsgHostTitle,
          subtitle: l10n.onbMsgHostSub,
        ),
        TourRow(
          icon: Icons.smartphone_rounded,
          title: l10n.onbMsgDevicesTitle,
          subtitle: l10n.onbMsgDevicesSub,
        ),
      ],
    );
  }
}

/// The three kinds of chat, and which are encrypted.
class ChatsTourPage extends StatelessWidget {
  const ChatsTourPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TourPage(
      body: l10n.onbChatsBody,
      rows: [
        TourRow(
          icon: Icons.person_rounded,
          title: l10n.onbChatsOneTitle,
          subtitle: l10n.onbChatsOneSub,
          encrypted: true,
        ),
        TourRow(
          icon: Icons.groups_rounded,
          title: l10n.onbChatsGroupTitle,
          subtitle: l10n.onbChatsGroupSub,
          encrypted: true,
        ),
        TourRow(
          icon: Icons.forum_rounded,
          title: l10n.onbChatsRoomTitle,
          subtitle: l10n.onbChatsRoomSub,
          encrypted: false,
        ),
      ],
    );
  }
}

/// The road of a message: you, your server, theirs, your friend. A lit
/// envelope goes along it, stopping at each.
class MessageRoad extends StatefulWidget {
  const MessageRoad({super.key});

  @override
  State<MessageRoad> createState() => _MessageRoadState();
}

class _MessageRoadState extends State<MessageRoad>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 5200))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final tokens = GlassTokens.of(context);
    final stops = [
      (Icons.person_rounded, l.onbMsgYou),
      (Icons.dns_rounded, l.onbMsgYourServer),
      (Icons.dns_rounded, l.onbMsgTheirServer),
      (Icons.person_rounded, l.onbMsgFriend),
    ];
    const tile = 48.0;
    return Semantics(
      label: stops.map((s) => s.$2).join(', '),
      excludeSemantics: true,
      child: SizedBox(
        height: 108,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            // Three legs, each with a rest at its end, then a pause.
            final t = _c.value * 4;
            final leg = t.floor();
            final at = leg >= 3
                ? 3.0
                : leg +
                    Curves.easeInOutCubic
                        .transform(((t - leg) / 0.65).clamp(0.0, 1.0));
            final fade = leg >= 3 ? (1 - (t - 3) * 2).clamp(0.0, 1.0) : 1.0;
            // Fractions, no LayoutBuilder: the page measures its height first.
            return Stack(
              children: [
                Positioned.fill(
                  top: 30 + tile / 2 - 1,
                  child: FractionallySizedBox(
                    alignment: Alignment.topCenter,
                    widthFactor: 0.75,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                          height: 2,
                          color: Colors.white.withValues(alpha: 0.12)),
                    ),
                  ),
                ),
                Positioned.fill(
                  top: 30,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, s) in stops.indexed)
                        Expanded(
                          child: Column(
                            children: [
                              Container(
                                width: tile,
                                height: tile,
                                decoration: BoxDecoration(
                                  color: tokens.surfaceElevated,
                                  borderRadius: BorderRadius.circular(
                                      s.$1 == Icons.dns_rounded
                                          ? 12
                                          : tile / 2),
                                  border: Border.all(
                                    width: 1.5,
                                    color: Color.lerp(
                                        Colors.white.withValues(alpha: 0.12),
                                        tokens.connectedAccent,
                                        (1 - (at - i).abs() * 2.5)
                                                .clamp(0.0, 1.0) *
                                            fade)!,
                                  ),
                                ),
                                child: Icon(s.$1,
                                    size: 22, color: tokens.starkWhite),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12, color: tokens.textDim),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment(at * 2 / 3 - 1, -1),
                    widthFactor: 0.25,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Opacity(
                        opacity: fade,
                        child: Icon(Icons.mail_rounded,
                            size: 20, color: tokens.connectedAccent),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A page about chats: an intro and a drawing if it has them, the words, then
/// rows.
class TourPage extends StatelessWidget {
  final String? intro;
  final Widget? drawing;
  final String body;
  final List<TourRow> rows;

  const TourPage(
      {super.key, this.intro, this.drawing, required this.body, required this.rows});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final words = TextStyle(fontSize: 14, color: tokens.textDim, height: 1.6);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kTourPageHPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (intro != null) ...[
            richTourBody(intro!, words, tokens.starkWhite),
            const SizedBox(height: 4),
          ],
          if (drawing != null) ...[drawing!, const SizedBox(height: 22)],
          richTourBody(
            body,
            words,
            tokens.starkWhite,
          ),
          const SizedBox(height: 18),
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            r,
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// One kind of tab, or of chat, as a row. **Inert on purpose** — no `onTap`, no chevron,
/// no ripple. Every other list in this tour is something to act on; this one is
/// a menu the user is being shown, and giving the rows an affordance they do
/// not have would send them tapping at a page that cannot answer.
class TourRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  /// A chat: whether its servers can read it. Null for anything else.
  final bool? encrypted;

  const TourRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.encrypted,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: tokens.textDim),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: tokens.starkWhite,
                        ),
                      ),
                    ),
                    if (encrypted != null) ...[
                      Icon(
                        encrypted!
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                        size: 12,
                        color: encrypted!
                            ? tokens.connectedAccent
                            : tokens.fallbackAccent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        encrypted!
                            ? context.l10n.onbChatsEncrypted
                            : context.l10n.onbChatsNotEncrypted,
                        style: TextStyle(
                          fontSize: 12,
                          color: encrypted!
                              ? tokens.connectedAccent
                              : tokens.fallbackAccent,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: tokens.textDim,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The safe glyph at the card's bottom-right corner. [reveal] 0→1 drives a plain
/// vertical bob — it comes DOWN then settles back UP to its resting peek. No
/// horizontal slide, no rotation. At rest (reveal 1) it sits partially tucked
/// under the card so the vault reads as part of the account. Knob: [_bobDepth].

/// The bottom primary, in one of two weights.
///
/// [solid] is the loud one and is spent deliberately: it marks a press that
/// **performs** something — saving a bio or an arrangement, entering the app.
/// Everything else is navigation and renders as a ghost, so a page's own
/// action (the presets, the tabs button) stays the
/// brightest thing on it.
class TourButton extends StatelessWidget {
  final String label;

  /// Null while it can't be pressed.
  final VoidCallback? onTap;
  final bool solid;

  const TourButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.solid,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            // The ghost is borderless.
            // The ring had been what kept it from
            // reading as disabled, so its FILL takes that job over: stepped up
            // from 6% to 10% white. Disabled is the dashed outline with no fill
            // at all, so a filled, ringless pill stays tellable apart from it.
            backgroundColor: solid
                ? tokens.starkWhite
                : Colors.white.withValues(alpha: 0.10),
            foregroundColor: solid
                ? tokens.background
                : tokens.starkWhite.withValues(alpha: 0.72),
            disabledBackgroundColor: Colors.white.withValues(alpha: 0.06),
            disabledForegroundColor: tokens.textDim,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: onTap,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
            ),
          ),
        ),
      ),
    );
  }
}
