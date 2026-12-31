import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

/// The two money messages of a chat, drawn as objects instead of bubbles:
/// a transaction receipt is a slip torn from a book ([ReceiptSlip]), a
/// payment request is a cheque ([RequestCheque]). Both take one of two skins,
/// paper or dark, chosen by one setting ([MoneyCardPrefs]).
///
/// These widgets only draw. Who the parties are, what the amount is and what
/// a tap does are decided by the caller, which knows the message.

/// The colours of a money card.
class MoneyCardSkin {
  final Color card;
  final Color cardLow;
  final Color ink;
  final Color inkDim;
  final Color line;
  final Color good;
  final Color button;
  final Color buttonInk;

  const MoneyCardSkin({
    required this.card,
    required this.cardLow,
    required this.ink,
    required this.inkDim,
    required this.line,
    required this.good,
    required this.button,
    required this.buttonInk,
  });

  static const paper = MoneyCardSkin(
    card: Color(0xFFF4F1E8),
    cardLow: Color(0xFFECE8DB),
    ink: Color(0xFF17181C),
    inkDim: Color(0x9417181C),
    line: Color(0x2917181C),
    good: Color(0xFF0C6B57),
    button: Color(0xFF17181C),
    buttonInk: Color(0xFFFFFFFF),
  );

  static const dark = MoneyCardSkin(
    card: Color(0xFF1D1D1F),
    cardLow: Color(0xFF19191B),
    ink: Color(0xFFFFFFFF),
    inkDim: Color(0x8CFFFFFF),
    line: Color(0x24FFFFFF),
    good: Color(0xFF64FFDA),
    button: Color(0xFFFFFFFF),
    buttonInk: Color(0xFF111111),
  );
}

/// Paper or dark, for receipts and requests alike. Kept in the settings table
/// under [key]; paper unless the stored value is 'false'.
class MoneyCardPrefs {
  static const key = 'messages_money_cards_paper';

  /// True = paper. Cards listen to this, so a change in the settings sheet
  /// repaints the open chat.
  static final ValueNotifier<bool> paper = ValueNotifier<bool>(true);

  static bool _loaded = false;

  /// Reads the stored choice once. Safe to call from every card's build.
  static void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    PublicOSSettings.getSetting(key).then((s) {
      paper.value = s?.value != 'false';
    }).catchError((_) {});
  }

  static MoneyCardSkin get skin =>
      paper.value ? MoneyCardSkin.paper : MoneyCardSkin.dark;
}

/// A person on a money card: the avatar the caller built and a name.
class MoneyParty {
  final Widget avatar;
  final String name;
  const MoneyParty({required this.avatar, required this.name});
}

const _labelStyle = TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w700,
  letterSpacing: 2.2,
  height: 1.1,
);

/// The top row of both cards: what the card is, and the network's mark.
class _CardTop extends StatelessWidget {
  final String label;
  final Widget? networkIcon;
  final String networkName;
  final MoneyCardSkin skin;
  const _CardTop({
    required this.label,
    required this.networkIcon,
    required this.networkName,
    required this.skin,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      // The label may take two lines ("TRANSACTION / REQUEST") on a narrow
      // card; the network's mark stays on the first one.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label.toUpperCase(),
              maxLines: 2,
              style: _labelStyle.copyWith(color: skin.inkDim, height: 1.35)),
        ),
        const SizedBox(width: 10),
        if (networkIcon != null) ...[
          // The marks are drawn for a dark surface: tint them to the ink.
          ColorFiltered(
            colorFilter: ColorFilter.mode(skin.ink, BlendMode.srcIn),
            child: networkIcon,
          ),
          const SizedBox(width: 5),
        ],
        Text(networkName,
            style: TextStyle(
                color: skin.ink, fontSize: 12, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

/// The amount as the headline: the number large, the token beside it.
class _Amount extends StatelessWidget {
  final String? number;
  final String symbol;
  final double size;
  final MoneyCardSkin skin;
  const _Amount({
    required this.number,
    required this.symbol,
    required this.size,
    required this.skin,
  });

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(number ?? '—',
              style: TextStyle(
                  color: skin.ink,
                  fontSize: size,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.2,
                  height: 1.0)),
          if (number != null && symbol.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(symbol,
                style: TextStyle(
                    color: skin.inkDim,
                    fontSize: size * 0.43,
                    fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}

Widget _party(MoneyParty p, MoneyCardSkin skin, {double fontSize = 15}) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      p.avatar,
      const SizedBox(width: 7),
      Flexible(
        child: Text(p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: skin.ink,
                fontSize: fontSize,
                fontWeight: FontWeight.w600)),
      ),
    ],
  );
}

/// The left edge of a slip torn off its book: a row of teeth.
class _TornLeftClipper extends CustomClipper<Path> {
  static const double depth = 8;
  static const double tooth = 13;
  static const double radius = 14;
  const _TornLeftClipper();

  @override
  Path getClip(Size size) {
    final teeth = (size.height / tooth).round().clamp(2, 400);
    final step = size.height / teeth;
    final path = Path()
      ..moveTo(depth, 0)
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(Offset(size.width, radius),
          radius: const Radius.circular(radius))
      ..lineTo(size.width, size.height - radius)
      ..arcToPoint(Offset(size.width - radius, size.height),
          radius: const Radius.circular(radius))
      ..lineTo(depth, size.height);
    for (var i = teeth; i > 0; i--) {
      path
        ..lineTo(0, step * (i - 0.5))
        ..lineTo(depth, step * (i - 1));
    }
    return path..close();
  }

  @override
  bool shouldReclip(covariant _TornLeftClipper old) => false;
}

/// A dashed rule, the kind a slip is folded on.
class _DashedLine extends StatelessWidget {
  final Color color;
  const _DashedLine(this.color);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 1,
        width: double.infinity,
        child: CustomPaint(painter: _DashPainter(color)),
      );
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0.5), Offset(x + 4, 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => old.color != color;
}

/// A transaction receipt: the amount, who paid whom, and the transaction.
/// It shows only what the receipt carries. [onTap] opens the transaction.
class ReceiptSlip extends StatelessWidget {
  final MoneyCardSkin skin;
  final String label;
  final Widget? networkIcon;
  final String networkName;

  /// The number alone ("100"); null while it is being read or when unknown.
  final String? amount;
  final String symbol;
  final MoneyParty? payer;
  final MoneyParty? payee;

  /// When the transaction happened, as the chain says, ready to show. Null
  /// while it is read; [timeUnknown] when the chain does not know it.
  final String? time;
  final String timeLabel;
  final bool timeUnknown;

  /// The transaction hash, already shortened for display.
  final String transaction;
  final String transactionLabel;
  final String sentLabel;
  final VoidCallback? onTap;

  const ReceiptSlip({
    super.key,
    required this.skin,
    required this.label,
    required this.networkIcon,
    required this.networkName,
    required this.amount,
    required this.symbol,
    required this.payer,
    required this.payee,
    required this.time,
    required this.timeLabel,
    this.timeUnknown = false,
    required this.transaction,
    required this.transactionLabel,
    required this.sentLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = PhysicalShape(
      clipper: const _TornLeftClipper(),
      color: skin.card,
      elevation: 6,
      shadowColor: Colors.black,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            18 + _TornLeftClipper.depth, 15, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _CardTop(
                label: label,
                networkIcon: networkIcon,
                networkName: networkName,
                skin: skin),
            const SizedBox(height: 16),
            _Amount(number: amount, symbol: symbol, size: 44, skin: skin),
            const SizedBox(height: 14),
            _DashedLine(skin.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  if (payer != null) Flexible(child: _party(payer!, skin)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text('→',
                        style: TextStyle(color: skin.inkDim, fontSize: 15)),
                  ),
                  if (payee != null) Flexible(child: _party(payee!, skin)),
                ],
              ),
            ),
            _DashedLine(skin.line),
            const SizedBox(height: 11),
            Row(
              children: [
                Text(timeLabel.toUpperCase(),
                    style: _labelStyle.copyWith(
                        color: skin.inkDim, fontSize: 10, letterSpacing: 1.4)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(time ?? (timeUnknown ? '—' : '…'),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: skin.ink,
                          fontSize: 11.5,
                          fontFamily: 'monospace')),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Text(transactionLabel.toUpperCase(),
                    style: _labelStyle.copyWith(
                        color: skin.inkDim, fontSize: 10, letterSpacing: 1.4)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(transaction,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: skin.ink,
                          fontSize: 11.5,
                          fontFamily: 'monospace')),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration:
                      BoxDecoration(color: skin.good, shape: BoxShape.circle),
                ),
                const SizedBox(width: 5),
                Text(sentLabel.toUpperCase(),
                    style: _labelStyle.copyWith(
                        color: skin.good, letterSpacing: 1.4)),
                const Spacer(),
                if (onTap != null)
                  Icon(Icons.open_in_new, size: 13, color: skin.inkDim),
              ],
            ),
          ],
        ),
      ),
    );
    // Opaque: the paper between the lines must take the pointer too, or a
    // tap, a long press or a right click only lands on the text.
    return GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}

/// A payment request: who gets paid, how much, and a button to pay.
/// [onPay] is null on a request the viewer sent themselves.
class RequestCheque extends StatelessWidget {
  final MoneyCardSkin skin;
  final String label;
  final Widget? networkIcon;
  final String networkName;
  final String payToLabel;
  final MoneyParty? payTo;

  /// The number alone ("25"); null while it is being read or when unknown.
  final String? amount;
  final String symbol;

  /// The wallet that gets paid, as one short line ("main · 0x10eA…6B63").
  final String accountLine;
  final String payLabel;
  final VoidCallback? onPay;

  const RequestCheque({
    super.key,
    required this.skin,
    required this.label,
    required this.networkIcon,
    required this.networkName,
    required this.payToLabel,
    required this.payTo,
    required this.amount,
    required this.symbol,
    required this.accountLine,
    required this.payLabel,
    this.onPay,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [skin.card, skin.cardLow],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
              color: Color(0x80000000), blurRadius: 14, offset: Offset(0, 6)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _CardTop(
              label: label,
              networkIcon: networkIcon,
              networkName: networkName,
              skin: skin),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(payToLabel.toUpperCase(),
                        style: _labelStyle.copyWith(
                            color: skin.inkDim,
                            fontSize: 9.5,
                            letterSpacing: 1.6)),
                    const SizedBox(height: 6),
                    if (payTo != null) _party(payTo!, skin, fontSize: 16),
                    const SizedBox(height: 6),
                    Container(height: 1, color: skin.line),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child:
                    _Amount(number: amount, symbol: symbol, size: 38, skin: skin),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                // without a button it may be a sentence: why there is none
                child: Text(accountLine,
                    maxLines: onPay == null ? 4 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: skin.inkDim,
                        fontSize: 10.5,
                        fontFamily: 'monospace')),
              ),
              if (onPay != null) ...[
                const SizedBox(width: 12),
                TextButton(
                  onPressed: onPay,
                  style: TextButton.styleFrom(
                    backgroundColor: skin.button,
                    foregroundColor: skin.buttonInk,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 11),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(payLabel.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2.6)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
