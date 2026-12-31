import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/contact_banner.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Something that waits for an answer: an invitation to a
/// group, or a person who asks to write. The conversations' row, with the two
/// answers under it. [busy] while an answer is on its way.
class AnswerRow extends StatelessWidget {
  final Contact contact;
  final String line;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onIgnore;
  final VoidCallback? onTap;

  /// The banner behind it, as the conversations have.
  final bool showBanner;

  const AnswerRow({
    super.key,
    required this.contact,
    required this.line,
    required this.busy,
    required this.onAccept,
    required this.onIgnore,
    this.onTap,
    this.showBanner = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          GlassContactIcon(contact: contact, size: 56),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: tokens.starkWhite,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AnswerButton(label: l10n.publicContactsAccept, onTap: busy ? null : onAccept),
                    const SizedBox(width: 8),
                    AnswerButton(label: l10n.messagesIgnore, quiet: true, onTap: busy ? null : onIgnore),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (showBanner)
              Positioned.fill(
                child: Opacity(
                  opacity: 0.12,
                  child: ClipRect(child: ContactBanner(contact: contact, fallback: const SizedBox.shrink())),
                ),
              ),
            row,
          ],
        ),
      ),
    );
  }
}

/// A question over a chat's messages: whose it is, in a line, and its answers.
class AskStrip extends StatelessWidget {
  final Contact contact;
  final String line;
  final List<Widget> answers;
  const AskStrip({super.key, required this.contact, required this.line, required this.answers});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              GlassContactIcon(contact: contact, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontSize: 13, height: 1.35, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 8, children: answers),
        ],
      ),
    );
  }
}

class AnswerButton extends StatelessWidget {
  final String label;
  final bool quiet;
  final VoidCallback? onTap;
  const AnswerButton({super.key, required this.label, this.quiet = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final dim = quiet || onTap == null;
    return Material(
      color: quiet ? Colors.transparent : tokens.glassFill,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'SpaceGrotesk',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.3,
              letterSpacing: 0.3,
              color: dim ? tokens.textDim : tokens.starkWhite,
            ),
          ),
        ),
      ),
    );
  }
}
