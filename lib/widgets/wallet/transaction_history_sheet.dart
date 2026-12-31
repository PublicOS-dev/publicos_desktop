import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/widgets/pixel_rain_loading_label.dart';
import 'package:publicos_desktop/widgets/pixel_rain_loading_widget.dart';
import 'package:publicos_desktop/widgets/wallet/transfer_detail_sheet.dart';
import 'package:publicos_desktop/utils/notification_kinds.dart'
    show transferFeeReason, transferIncomeText;
import 'package:publicos_desktop/utils/own_wallets.dart';
import 'package:publicos_desktop/widgets/send_icon.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';

/// Compact relative time — "now / 5m / 2h / 3d / 2w / 4mo / 1y". Shared by the
/// wallet card's in-line transaction preview and this sheet.
String txRelativeTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  if (d.inDays < 30) return '${(d.inDays / 7).floor()}w';
  if (d.inDays < 365) return '${(d.inDays / 30).floor()}mo';
  return '${(d.inDays / 365).floor()}y';
}

/// Incoming (received) accent and outgoing (sent) accent for a transfer row.
const _kIncoming = Color(0xFF34d399); // green
const _kOutgoing = Color(0xFFf87171); // soft red

/// Full transaction-history bottom sheet for one wallet. Presentational: it's
/// handed the first page of [transfers] (OX, newest-first, from the device's
/// stored history, `PublicOSWallets.getTransferHistory`) and asks its caller
/// for each older page as the user scrolls ([onLoadMore]).
/// It never reads the chain or the database itself.
/// A quiet wallet shows the empty state; the loader shows while the first scan
/// is still in flight.
class TransactionHistorySheet extends StatefulWidget {
  /// The wallet (Safe) address whose activity this is — decides send/receive.
  final String address;
  final List<TokenTransfer> transfers;
  final bool loading;

  /// Counterparty **wallet** address (lowercase) -> their [Contact].
  ///
  /// Resolved by the caller (`wallet_view._loadTransfers`), never here — this
  /// sheet stays presentational. A wallet absent from the map is the intended
  /// "no account" case (bare EOA, contract, or `address(0)` on a mint/burn):
  /// the row shows the short hex and **no icon**.
  final Map<String, Contact> counterparties;

  /// Fires when the caller adds a name to [counterparties] (the same map, so
  /// the sheet has no other way to know): the rows are redrawn.
  final Listenable? counterpartiesChanged;

  /// This wallet as the Wallet tab shows it (name and mark), for our side of
  /// the detail view. Null = our side shows as a plain address.
  final OwnWallet? ownWallet;

  /// The page after [last] (the oldest transfer showing), oldest pages last.
  /// Null = no paging: the sheet shows [transfers] and nothing more.
  final Future<List<TokenTransfer>> Function(TokenTransfer last)? onLoadMore;

  /// Rows per page. A page shorter than this is the last one.
  final int pageSize;

  const TransactionHistorySheet({
    super.key,
    required this.address,
    required this.transfers,
    this.loading = false,
    this.counterparties = const {},
    this.counterpartiesChanged,
    this.ownWallet,
    this.onLoadMore,
    this.pageSize = 25,
  });

  @override
  State<TransactionHistorySheet> createState() =>
      _TransactionHistorySheetState();
}

class _TransactionHistorySheetState extends State<TransactionHistorySheet>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();

  /// The transfer whose detail is showing (the list has slid out to the left),
  /// or null while the list shows. It stays set while the detail slides away.
  TokenTransfer? _open;
  late final AnimationController _nav = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final Animation<double> _slide = CurvedAnimation(
    parent: _nav,
    curve: Curves.easeOutCubic,
  );
  late final List<TokenTransfer> _transfers = [...widget.transfers];
  late bool _hasMore =
      widget.onLoadMore != null && widget.transfers.length >= widget.pageSize;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    widget.counterpartiesChanged?.addListener(_onNames);
  }

  void _onNames() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.counterpartiesChanged?.removeListener(_onNames);
    _nav.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openDetail(TokenTransfer t) {
    setState(() => _open = t);
    _nav.forward();
  }

  Future<void> _closeDetail() async {
    if (_open == null) return;
    await _nav.reverse();
    if (mounted) setState(() => _open = null);
  }

  void _onScroll() {
    if (!_hasMore || _loadingMore || !_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 240) _loadMore();
  }

  Future<void> _loadMore() async {
    final more = widget.onLoadMore;
    if (more == null || _transfers.isEmpty) return;
    setState(() => _loadingMore = true);
    List<TokenTransfer> page = const [];
    try {
      page = await more(_transfers.last);
    } catch (_) {
      // Leave what is showing; the next scroll tries again.
    }
    if (!mounted) return;
    setState(() {
      _transfers.addAll(page);
      _hasMore = page.length >= widget.pageSize;
      _loadingMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final address = widget.address;
    final loading = widget.loading;
    final counterparties = widget.counterparties;
    final transfers = _transfers;
    final me = EthereumAddress.fromHex(address);
    final open = _open;

    // The list page: the loader, the empty line or the rows. It stays mounted
    // under the detail, so coming back finds the scroll where it was.
    final Widget listPage;
    if (loading && transfers.isEmpty) {
      listPage = const SizedBox(
        width: double.infinity,
        height: 112,
        child: PixelRainLoadingCorner(),
      );
    } else if (transfers.isEmpty) {
      listPage = SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
          child: Text(
            context.l10n.walletActivityEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'SpaceGrotesk',
              fontSize: 13,
              height: 1.4,
              color: tokens.textDim,
            ),
          ),
        ),
      );
    } else {
      listPage = ListView.separated(
        controller: _scroll,
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        // One more row while an older page is being read.
        itemCount: transfers.length + (_loadingMore ? 1 : 0),
        separatorBuilder: (_, __) =>
            Divider(color: tokens.borderSubtle, height: 1, indent: 52),
        itemBuilder: (_, i) {
          if (i >= transfers.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: PixelRainLoadingWidget(size: 18, showShadows: false),
              ),
            );
          }
          final t = transfers[i];
          final other = t.isOutgoing(me) ? t.to : t.from;
          return _TransferRow(
            transfer: t,
            me: me,
            counterparty: counterparties[other.eip55With0x.toLowerCase()],
            onTap: () => _openDetail(t),
          );
        },
      );
    }

    Widget? detailPage;
    if (open != null) {
      final out = open.isOutgoing(me);
      final other = out ? open.to : open.from;
      detailPage = GestureDetector(
        behavior: HitTestBehavior.opaque,
        // A swipe to the right goes back to the list.
        onHorizontalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 200) _closeDetail();
        },
        child: TransferDetailBody(
          fromAddr: open.from.eip55With0x,
          toAddr: open.to.eip55With0x,
          amount: PublicOSWallets.formatTokenAmount(
            open.rawAmount,
            18,
            symbol: 'OX',
          ),
          isIn: !out,
          when: open.timestamp,
          blockNumber: open.blockNumber,
          txHash: open.txHash,
          ownWallet: widget.ownWallet,
          counterparty: counterparties[other.eip55With0x.toLowerCase()],
        ),
      );
    }

    return PopScope(
      // Back from the detail goes to the list, not out of the sheet.
      canPop: open == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeDetail();
      },
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        decoration: BoxDecoration(
          color: tokens.surfaceDeep,
          // DELTA (desktop): shown in a centered glass dialog, not a bottom
          // sheet — all-corner radius, no drag handle.
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tokens.borderSubtle, width: 1),
        ),
        child: SafeArea(
          top: false,
          // One transparent Material over the sheet's painted Container, as wide
          // as the sheet: ripples are drawn on it (under the Container they were
          // hidden) and are not cut to the size of the thing pressed.
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                  child: Row(
                    children: [
                      // One 26 px slot for both marks, so the title never moves:
                      // the back arrow fills it (26, the user: at 18 it
                      // was too small), the activity mark sits centred at 18.
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: Center(
                          child: open != null
                              ? InkResponse(
                                  radius: 22,
                                  onTap: _closeDetail,
                                  child: Icon(
                                    Icons.arrow_back_rounded,
                                    size: 26,
                                    color: tokens.starkWhite,
                                  ),
                                )
                              : SendCoinsIcon(
                                  size: 18,
                                  color: tokens.starkWhite,
                                ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          context.l10n.walletActivityTitle,
                          style: TextStyle(
                            fontFamily: 'SpaceGrotesk',
                            color: tokens.starkWhite,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: tokens.starkWhite,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Divider(color: tokens.borderSubtle, height: 1),
                ),
                // Two pages side by side: the list slides out to the left as the
                // detail comes in from the right. The frame is as tall as the
                // taller of the two, and grows smoothly when the detail is taller.
                Flexible(
                  child: ClipRect(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: Stack(
                        children: [
                          IgnorePointer(
                            ignoring: open != null,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset.zero,
                                end: const Offset(-1, 0),
                              ).animate(_slide),
                              child: listPage,
                            ),
                          ),
                          if (detailPage != null)
                            SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(1, 0),
                                end: Offset.zero,
                              ).animate(_slide),
                              child: detailPage,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransferRow extends StatelessWidget {
  final TokenTransfer transfer;
  final EthereumAddress me;

  /// The other end, when they're a PublicOS account. Null ⇒ show the hex and
  /// **no icon** — never an address-derived identicon, which would imply an
  /// identity we haven't verified (same rule as `group_event_line::_person`).
  final Contact? counterparty;

  /// Opens this transfer's detail (the hash is copied from there).
  final VoidCallback onTap;

  const _TransferRow({
    required this.transfer,
    required this.me,
    this.counterparty,
    required this.onTap,
  });

  String _short(EthereumAddress a) {
    final h = a.eip55With0x;
    return '${h.substring(0, 6)}…${h.substring(h.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    // Money that left for nobody we can name may be a fee: a burn, or the
    // share of a fee that goes to the citizen stipend. Its transaction says
    // which, and what it paid for (one read per transaction, kept by Core).
    // (And money that arrived from nobody we can name may be a claim from
    // the pool; the same read says so.)
    if (counterparty != null) return _row(context, null);
    return FutureBuilder<Map<String, dynamic>?>(
      future: PublicOSWalletActivity.feeOfTx(transfer.txHash),
      builder: (context, snap) => _row(context, snap.data),
    );
  }

  Widget _row(BuildContext context, Map<String, dynamic>? fee) {
    final tokens = GlassTokens.of(context);
    final out = transfer.isOutgoing(me);
    final accent = out ? _kOutgoing : _kIncoming;
    final other = out ? transfer.to : transfer.from;
    final burned = out &&
        other.eip55With0x.toLowerCase() ==
            '0x0000000000000000000000000000000000000000';
    final feeShare = out && !burned && fee != null && fee['fee'] != null;
    final claimed = !out && fee != null && fee['income'] != null;
    final amount = PublicOSWallets.formatTokenAmount(
      transfer.rawAmount,
      18,
      symbol: 'OX',
    );
    final l10n = context.l10n;

    // Null unless the other end resolved to a PublicOS account with a name.
    final rawName = counterparty == null
        ? null
        : (counterparty!.publicosDisplayName ?? counterparty!.displayName)
              .trim();
    final name = (rawName != null && rawName.isNotEmpty) ? rawName : null;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                burned
                    ? Icons.local_fire_department_rounded
                    : out
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                size: 18,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    burned
                        ? l10n.walletActivityBurned
                        : feeShare
                            ? l10n.walletActivityStipend
                            : claimed
                                ? l10n.walletActivityClaimed
                                : out
                                    ? l10n.walletActivitySentTo
                                    : l10n.walletActivityReceivedFrom,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.starkWhite,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (name != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlassContactIcon(contact: counterparty, size: 16),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.textDim,
                            ),
                          ),
                        ),
                      ],
                    )
                  else if (burned || feeShare || claimed)
                    // what the fee paid for; a burn with no known reason says
                    // nothing more than "Burned"
                    Text(
                      (fee == null
                              ? null
                              : claimed
                                  ? transferIncomeText(fee, l10n)
                                  : transferFeeReason(fee, l10n)) ??
                          '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tokens.textDim),
                    )
                  else
                    Text(
                      _short(other),
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: tokens.textDim,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${out ? '-' : '+'}$amount',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: accent,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  txRelativeTime(transfer.timestamp),
                  style: TextStyle(fontSize: 11, color: tokens.textDim),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
