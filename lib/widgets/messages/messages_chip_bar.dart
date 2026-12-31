import 'package:flutter/material.dart';

import 'package:publicos_desktop/widgets/explorer_chip.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Horizontal chip bar above the messages list. Thin wrapper around
/// [ExplorerChipBar] / [ExplorerChip] with the messages-tab semantic API.
///
/// The requests that wait for an answer (only while there are any), new group,
/// new chat room and the messages settings.
class MessagesChipBar extends StatelessWidget {
  final int requests;
  final bool showingRequests;
  final VoidCallback onTapRequests;
  final VoidCallback onTapNewGroup;
  final VoidCallback onTapNewRoom;
  final VoidCallback onTapSettings;

  const MessagesChipBar({
    super.key,
    required this.requests,
    required this.showingRequests,
    required this.onTapRequests,
    required this.onTapNewGroup,
    required this.onTapNewRoom,
    required this.onTapSettings,
  });

  @override
  Widget build(BuildContext context) {
    return ExplorerChipBar(
      children: [
        if (requests > 0) ...[
          ExplorerChip(
            label: context.l10n.messagesChipBarRequests,
            icon: Icons.mark_chat_unread_outlined,
            active: showingRequests,
            accentColor: GlassTokens.of(context).starkWhite,
            count: requests,
            onTap: onTapRequests,
          ),
          const SizedBox(width: 8),
        ],
        ExplorerChip(
          label: context.l10n.messagesChipBarNewGroup,
          icon: Icons.group_add_outlined,
          active: false,
          onTap: onTapNewGroup,
        ),
        const SizedBox(width: 8),
        ExplorerChip(
          label: context.l10n.messagesChipBarNewRoom,
          icon: Icons.forum_outlined,
          active: false,
          onTap: onTapNewRoom,
        ),
        const SizedBox(width: 8),
        ExplorerChip(
          label: context.l10n.messagesChipBarSettings,
          icon: Icons.tune_rounded,
          active: false,
          onTap: onTapSettings,
        ),
      ],
    );
  }
}
