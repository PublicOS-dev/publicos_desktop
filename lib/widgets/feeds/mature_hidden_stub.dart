import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// What a post, repost or quote shows in place of its content while its
/// account is a mature one the viewer has not accepted
/// (utils/mature_accounts.dart): the account's icon, which opens its profile
/// (where the 18+ question is), and one line. Twin of the client's.
class MatureHiddenStub extends StatelessWidget {
  final Contact contact;
  final EdgeInsetsGeometry padding;

  const MatureHiddenStub({
    super.key,
    required this.contact,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          GlassContactIcon(contact: contact, size: 32, opensProfile: true),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.matureHiddenContent,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: tokens.textDim,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
