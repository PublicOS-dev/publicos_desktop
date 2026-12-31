import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pages.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The per-service deposit notice — privates only, one axis at a time, shown
/// before anything leaves the wallet.
class TourDepositSheet extends StatelessWidget {
  final String title;
  final String name, region;
  final BigInt? cost;
  final BigInt? balance;

  const TourDepositSheet({
    super.key,
    required this.title,
    required this.name,
    required this.region,
    required this.cost,
    required this.balance,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    // Glass-dark shell, the twin of `network_access_sheets.dart`'s `_SheetShell`
    // (top radius 20, blur 30, `surfaceDeep` at 92 %), with its own drag handle
    // — the host passes `wrapInChrome: false`, so nothing else paints one.
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
          color: tokens.surfaceDeep.withValues(alpha: 0.92),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: tokens.borderMedium,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                l10n.onbProvDepositLabel.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: tokens.textDim,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: tokens.starkWhite,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$title · $region',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.textDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    cost == null ? '—' : formatOx(cost!),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: tokens.fallbackAccent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              richTourBody(
                l10n.onbProvDepositWhy(
                  balance == null ? '—' : formatOx(balance!),
                ),
                TextStyle(fontSize: 12, color: tokens.textDim, height: 1.55),
                tokens.starkWhite,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      label: l10n.actionCancel,
                      icon: Icons.close_rounded,
                      onTap: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    flex: 2,
                    child: _ActionButton(
                      label: l10n.onbProvDepositGo,
                      icon: Icons.account_balance_rounded,
                      filled: true,
                      onTap: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The skip confirmation. Cancel / Skip, and it carries the Treasury icon
/// because that is where the thing being skipped can still be done.
///
/// A dialog rather than a bare link: a one-tap exit is precisely the failure
/// the no-SKIP rule was written against.
class TourSkipDialog extends StatelessWidget {
  final String missing;

  const TourSkipDialog({super.key, required this.missing});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    return Dialog(
      constraints: const BoxConstraints(
          minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
      backgroundColor: tokens.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: tokens.borderMedium),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.connectedAccent.withValues(alpha: 0.32),
                ),
                color: tokens.connectedAccent.withValues(alpha: 0.10),
              ),
              child: Icon(
                Icons.account_balance_rounded,
                size: 23,
                color: tokens.connectedAccent,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.onbProvSkipTitle,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: tokens.starkWhite,
              ),
            ),
            const SizedBox(height: 9),
            richTourBody(
              l10n.onbProvSkipBody(missing),
              TextStyle(fontSize: 12.5, color: tokens.textDim, height: 1.6),
              tokens.starkWhite,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    label: l10n.actionCancel,
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).pop(false),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _ActionButton(
                    label: l10n.onbProvSkip,
                    icon: Icons.arrow_forward_rounded,
                    onTap: () => Navigator.of(context).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// OX with two decimals, from the token's 18. Display only.
String formatOx(BigInt wei) {
  final whole = wei ~/ BigInt.from(10).pow(18);
  final frac = (wei % BigInt.from(10).pow(18)) ~/ BigInt.from(10).pow(16);
  return '$whole.${frac.toString().padLeft(2, '0')} OX';
}

class _ActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  /// Left-hand glyph. Defaults to S1's compass so the Domain Store button is
  /// unchanged; S4b's undo passes its own.
  final IconData icon;

  /// Solid stark-white treatment for the one press in a sheet that *does*
  /// something — the subscribe sheets' primary. Default is the quiet glass fill.
  final bool filled;

  const _ActionButton({
    required this.label,
    required this.onTap,
    this.icon = Icons.travel_explore_rounded,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final fg = filled ? tokens.background : tokens.starkWhite;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: filled
                ? tokens.starkWhite
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
