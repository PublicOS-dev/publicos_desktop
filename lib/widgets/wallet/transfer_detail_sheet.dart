import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/wallet/wallet_avatar.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/utils/glass_sheet_dialog.dart';
import 'package:publicos_desktop/utils/notification_kinds.dart';
import 'package:publicos_desktop/utils/own_wallets.dart';

/// Detail view for one wallet-transfer notification.
///
/// A Pattern-C sheet (Styling Guide §7): raw `showModalBottomSheet`, transparent
/// barrier at 0.45, `tokens.background` + top-only border, hand-rolled 36×4
/// handle. `showPhigitalBottomSheet` is deliberately bypassed.
///
/// Reads top-to-bottom as the money moved: **who sent → what → who received →
/// the receipt**. Both parties get a full-size mark; the user's own side uses
/// the same [WalletAvatar] the Wallet tab shows, the other side its contact
/// avatar — or, when the other end is not a PublicOS account (a bare EOA, or
/// `address(0)` on a mint), **no avatar at all** and just the address.
Future<void> showTransferDetailSheet(
  BuildContext context, {
  required ActivityEvent event,
  required OwnWallet? ownWallet,
  required Contact? counterparty,
}) {
  return showGlassSheetDialog<void>(
    context: context,
    width: DialogWidth.l,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (sheetCtx) => _TransferDetailSheet(
      event: event,
      ownWallet: ownWallet,
      counterparty: counterparty,
    ),
  );
}

class _TransferDetailSheet extends StatelessWidget {
  final ActivityEvent event;
  final OwnWallet? ownWallet;
  final Contact? counterparty;

  const _TransferDetailSheet({
    required this.event,
    required this.ownWallet,
    required this.counterparty,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.borderSubtle, width: 1),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Flexible(
              child: TransferDetailBody.fromEvent(
                event,
                ownWallet: ownWallet,
                counterparty: counterparty,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The content of the transfer detail: who sent, what, who received, the
/// receipt. One widget for both places that show a transfer: the notification's
/// sheet above (from an [ActivityEvent]) and the wallet's history sheet (from a
/// stored `TokenTransfer`), which slides to it in place.
class TransferDetailBody extends StatelessWidget {
  /// `from` and `to` as hex. Direction is [isIn] / [isSelf], so the content
  /// reads the same way whichever side is ours.
  final String fromAddr;
  final String toAddr;

  /// The amount as shown, symbol included ("5 OX").
  final String amount;
  final bool isIn;
  final bool isSelf;
  final DateTime when;
  final int blockNumber;
  final String txHash;
  final OwnWallet? ownWallet;
  final Contact? counterparty;
  final EdgeInsets padding;

  const TransferDetailBody({
    super.key,
    required this.fromAddr,
    required this.toAddr,
    required this.amount,
    required this.isIn,
    this.isSelf = false,
    required this.when,
    required this.blockNumber,
    required this.txHash,
    required this.ownWallet,
    required this.counterparty,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 20),
  });

  /// `actor` is always `from`, `target` always `to`; direction lives in the
  /// event's type.
  factory TransferDetailBody.fromEvent(
    ActivityEvent event, {
    required OwnWallet? ownWallet,
    required Contact? counterparty,
  }) =>
      TransferDetailBody(
        fromAddr: event.actor,
        toAddr: event.target ?? event.actor,
        amount: transferAmountText(event),
        isIn: event.eventType == ActivityEventType.transferIn,
        isSelf: event.eventType == ActivityEventType.transferSelf,
        when: DateTime.fromMillisecondsSinceEpoch(event.timestamp),
        blockNumber: event.blockNumber,
        txHash: event.txHash,
        ownWallet: ownWallet,
        counterparty: counterparty,
      );

  bool get _isIn => isIn;
  bool get _isSelf => isSelf;

  static const _zero = '0x0000000000000000000000000000000000000000';

  @override
  Widget build(BuildContext context) {
    // The other end is nobody we can name: the transaction may say what this
    // was (a fee that was burned, its share for the citizen stipend, a claim
    // from the pool). One read, kept by Core.
    if (isSelf || counterparty != null) return _body(context, null);
    return FutureBuilder<Map<String, dynamic>?>(
      future: PublicOSWalletActivity.feeOfTx(txHash),
      builder: (context, snap) => _body(context, snap.data),
    );
  }

  Widget _body(BuildContext context, Map<String, dynamic>? why) {
    final tokens = GlassTokens.of(context);
    return ListView(
      shrinkWrap: true,
      padding: padding,
      children: [
        _party(context, tokens, fromAddr, isFrom: true, why: why),
        _amountBlock(context, tokens, amount, why),
        _party(context, tokens, toAddr, isFrom: false, why: why),
        const SizedBox(height: 24),
        Divider(height: 1, color: tokens.borderSubtle),
        const SizedBox(height: 16),
        _details(context, tokens, when, why),
      ],
    );
  }

  /// One end of the transfer. Which mark to draw depends on whose side it is:
  ///   * **ours** → the [WalletAvatar] the Wallet tab shows for that wallet.
  ///   * **theirs, a PublicOS account** → their contact avatar.
  ///   * **theirs, not an account** → nothing. Just the address.
  Widget _party(
    BuildContext context,
    GlassTokens tokens,
    String addr, {
    required bool isFrom,
    Map<String, dynamic>? why,
  }) {
    final ours = ownWallet != null &&
        addr.toLowerCase() == ownWallet!.address.toLowerCase();
    // A self-move: BOTH ends are ours, but `ownWallet` only names one of them.
    // The other side is still one of the user's wallets — we just don't have
    // its label here, so it degrades to the address rather than lying.
    // The other end of a fee or of a claim is not an address worth showing:
    // it is named by what it is.
    final burnedEnd = !ours && !isFrom && addr.toLowerCase() == _zero;
    final stipendEnd =
        !ours && !isFrom && !burnedEnd && why != null && why['fee'] != null;
    final claimEnd = !ours && isFrom && why != null && why['income'] != null;
    final label = ours
        ? ownWallet!.name
        : burnedEnd
            ? context.l10n.walletActivityBurned
            : stipendEnd
                ? context.l10n.transferDetailStipendParty
                : claimEnd
                    ? context.l10n.transferDetailClaimParty
                    : (counterparty?.publicosDisplayName ??
                        counterparty?.displayName ??
                        shortAddr(addr));

    Widget mark;
    if (ours) {
      mark = WalletAvatar(
        contact: ownWallet!.contact,
        emoji: ownWallet!.emoji,
        colorValue: ownWallet!.colorValue,
        size: 44,
      );
    } else if (counterparty != null) {
      mark = GlassContactIcon(opensProfile: true, contact: counterparty, size: 44);
    } else {
      // Not a PublicOS account — a bare EOA, a contract, or address(0) on a
      // mint. No avatar, by design.
      mark = _blankMark(
          tokens,
          burnedEnd
              ? Icons.local_fire_department_rounded
              : (stipendEnd || claimEnd)
                  ? Icons.groups_rounded
                  : Icons.tag_rounded);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          mark,
          const SizedBox(width: 12),
          Expanded(
            child: ContactProfileTap(contact: ours ? null : counterparty, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFrom
                      ? context.l10n.transferDetailFrom
                      : context.l10n.transferDetailTo,
                  style: TextStyle(
                    color: tokens.textDim,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.starkWhite,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            )),
          ),
        ],
      ),
    );
  }

  /// The mark for an address with no PublicOS identity behind it. A muted
  /// outline, deliberately NOT an identicon — an identicon would imply an
  /// identity we could not verify.
  Widget _blankMark(GlassTokens tokens,
          [IconData icon = Icons.tag_rounded]) =>
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Icon(icon, size: 18, color: tokens.textDim),
      );

  Widget _amountBlock(BuildContext context, GlassTokens tokens, String amount,
      Map<String, dynamic>? why) {
    // Green in, plain out. A self-move is neither — no money left the user.
    final color = _isSelf
        ? tokens.textDim
        : (_isIn ? tokens.connectedAccent : tokens.starkWhite);
    final verb = _isSelf
        ? context.l10n.transferDetailMoved
        : (!_isIn && toAddr.toLowerCase() == _zero)
            ? context.l10n.transferDetailBurned
            : (_isIn && why != null && why['income'] != null)
                ? context.l10n.transferDetailClaimed
                : context.l10n.transferDetailSent;
    final sign = _isSelf ? '' : (_isIn ? '+' : '−');

    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 10, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            verb,
            style: TextStyle(color: tokens.textDim, fontSize: 12),
          ),
          const SizedBox(height: 2),
          Text(
            '$sign$amount',
            style: TextStyle(
              color: color,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _details(BuildContext context, GlassTokens tokens, DateTime when,
      Map<String, dynamic>? why) {
    // what a burn paid for, or what a claim was made of
    final reason = why == null
        ? null
        : (transferFeeReason(why, context.l10n) ??
            transferIncomeText(why, context.l10n));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (reason != null)
          _detailRow(tokens, context.l10n.transferDetailFor, reason),
        _detailRow(tokens, context.l10n.transferDetailTime, _formatTime(when)),
        _detailRow(tokens, context.l10n.transferDetailBlock, '#$blockNumber'),
        _detailRow(
          tokens,
          context.l10n.transferDetailTransaction,
          shortAddr(txHash),
          onTap: () {
            Clipboard.setData(ClipboardData(text: txHash));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(context.l10n.walletActivityTxCopied)),
            );
          },
        ),
        // TODO: link out to the block explorer once the chain has one wired.
        // The row shape above is already the right slot for it.
      ],
    );
  }

  Widget _detailRow(GlassTokens tokens, String label, String value,
      {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        // At a large text size the value goes under its label, whole.
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(label, style: TextStyle(color: tokens.textDim, fontSize: 13)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      color: tokens.starkWhite,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.copy_rounded, size: 13, color: tokens.textDim),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} '
        '${two(l.hour)}:${two(l.minute)}';
  }
}
