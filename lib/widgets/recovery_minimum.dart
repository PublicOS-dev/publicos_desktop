import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/growing_list.dart';
import 'package:publicos_desktop/widgets/system_app_action_button.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// How many recovery contacts must agree to recover the account: the number,
/// what it means in a sentence, SAVE once it changed, and the button that
/// explains it. The number is on chain, so nothing is sent until SAVE.
class RecoveryMinimumCard extends StatefulWidget {
  final List<Contact> contacts;

  /// What the chain has now.
  final int minimum;
  final bool busy;
  final ValueChanged<int> onSave;
  const RecoveryMinimumCard({
    super.key,
    required this.contacts,
    required this.minimum,
    required this.onSave,
    this.busy = false,
  });

  @override
  State<RecoveryMinimumCard> createState() => _RecoveryMinimumCardState();
}

class _RecoveryMinimumCardState extends State<RecoveryMinimumCard> {
  late int _picked = widget.minimum;

  @override
  void didUpdateWidget(RecoveryMinimumCard old) {
    super.didUpdateWidget(old);
    // saved, or the list changed under it: back to what the chain says
    if (old.minimum != widget.minimum || old.contacts.length != widget.contacts.length) {
      _picked = widget.minimum;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = GlassTokens.of(context);
    final total = widget.contacts.length;
    final alone = _picked <= 1;
    final everyone = total > 1 && _picked >= total;
    final meaning = total == 1
        ? l10n.recoveryMinOnlyOne
        : alone
            ? (total == 2 ? l10n.recoveryMinAloneTwo : l10n.recoveryMinAlone(total ~/ 2 + 1))
            : everyone
                ? l10n.recoveryMinAll(total)
                : l10n.recoveryMinSome(_picked, total);
    final tone = alone || everyone ? tokens.fallbackAccent : tokens.textDim;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.glassFill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    l10n.recoveryMinTitle,
                    style: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: tokens.starkWhite,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StepButton(
                        icon: Icons.remove_rounded,
                        tooltip: l10n.recoveryMinLess,
                        onTap: widget.busy || _picked <= 1 ? null : () => setState(() => _picked--),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          l10n.recoveryMinOf(_picked, total),
                          style: TextStyle(
                            fontFamily: 'SpaceGrotesk',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: tokens.starkWhite,
                          ),
                        ),
                      ),
                      _StepButton(
                        icon: Icons.add_rounded,
                        tooltip: l10n.recoveryMinMore,
                        onTap: widget.busy || _picked >= total ? null : () => setState(() => _picked++),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Text(
                  meaning,
                  style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 12, height: 1.4, color: tone),
                ),
              ),
              GrowIn(
                child: _picked == widget.minimum
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: SystemAppActionButton(
                          label: widget.busy ? l10n.recoveryMinSaving : l10n.recoveryMinSave,
                          icon: Icons.check_rounded,
                          onTap: widget.busy ? null : () => widget.onSave(_picked),
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SystemAppActionButton(
          label: l10n.recoveryMinHow,
          icon: Icons.help_outline_rounded,
          onTap: () => showRecoveryHowDialog(context, contacts: widget.contacts, minimum: _picked),
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  const _StepButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      color: tokens.starkWhite,
      disabledColor: tokens.textDim.withValues(alpha: 0.3),
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        side: BorderSide(color: onTap == null ? tokens.borderSubtle : tokens.borderMedium),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// "How does this work?": the person's own contacts agreeing one by one until
/// the new phone gets in, then the same in words.
Future<void> showRecoveryHowDialog(
  BuildContext context, {
  required List<Contact> contacts,
  required int minimum,
}) {
  final l10n = context.l10n;
  final tokens = GlassTokens.of(context);
  TextStyle style(Color color, [FontWeight weight = FontWeight.w500]) =>
      TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 13, height: 1.4, color: color, fontWeight: weight);
  final steps = [
    l10n.recoveryHowStep1,
    minimum == 1 ? l10n.recoveryHowStep2Alone : l10n.recoveryHowStep2,
    l10n.recoveryHowStep3(minimum),
  ];
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: tokens.surfaceDeep,
      scrollable: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      title: Text(
        l10n.recoveryHowTitle,
        style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.starkWhite, fontWeight: FontWeight.w800),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.recoveryHowYouChose(contacts.length, minimum), style: style(tokens.starkWhite, FontWeight.w700)),
          const SizedBox(height: 14),
          RecoveryScene(contacts: contacts, minimum: minimum),
          const SizedBox(height: 16),
          for (final (i, step) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: MediaQuery.textScalerOf(dialogContext).scale(10),
                    child: Text('${i + 1}', style: style(tokens.starkWhite, FontWeight.w800)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(step, style: style(tokens.textDim))),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(l10n.recoveryHowCare, style: style(tokens.fallbackAccent)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(l10n.recoveryHowClose, style: style(tokens.starkWhite, FontWeight.w700)),
        ),
      ],
    ),
  );
}

/// The picture: contacts on top, a bar with one piece for each who must agree,
/// the new phone under it. Every round starts with another contact, because it
/// can be any of them.
class RecoveryScene extends StatefulWidget {
  final List<Contact> contacts;
  final int minimum;
  const RecoveryScene({super.key, required this.contacts, required this.minimum});

  @override
  State<RecoveryScene> createState() => _RecoverySceneState();
}

class _RecoverySceneState extends State<RecoveryScene> with SingleTickerProviderStateMixin {
  static const _wait = 900, _gap = 5000, _hold = 3200; // ms; the agreeing shares [_gap] at most
  late final int _each = math.min(900, _gap ~/ widget.minimum);
  late final int _total = _wait + _each * widget.minimum + _hold;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: _total))
        ..addStatusListener((s) {
          if (s != AnimationStatus.completed || !mounted) return;
          setState(() => _first = (_first + 1) % widget.contacts.length);
          _c.forward(from: 0);
        });
  int _first = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
      _c.value = (_total - 1) / _total; // the end of the story, standing still
    } else if (!_c.isAnimating) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = GlassTokens.of(context);
    final n = widget.contacts.length;
    final size = n <= 4 ? 44.0 : n <= 10 ? 34.0 : 24.0;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final now = _c.value * _total;
        final agreed = ((now - _wait) / _each).floor().clamp(0, widget.minimum);
        final open = agreed == widget.minimum;
        final tone = open ? tokens.connectedAccent : tokens.textDim;
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
          decoration: BoxDecoration(
            color: tokens.glassFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (i, contact) in widget.contacts.indexed)
                    RecoveryVoter(contact: contact, size: size, says: (i - _first) % n < agreed ? true : null),
                ],
              ),
              const SizedBox(height: 14),
              RecoveryBar(agreed: agreed, minimum: widget.minimum),
              const SizedBox(height: 8),
              Text(
                l10n.recoveryHowCount(agreed, widget.minimum),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 12, color: tokens.textDim),
              ),
              const SizedBox(height: 14),
              AnimatedScale(
                scale: open ? 1.08 : 1,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutBack,
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(Icons.smartphone_rounded, size: 56, color: tone),
                      Icon(open ? Icons.lock_open_rounded : Icons.lock_rounded, size: 18, color: tone),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              // both words keep their room, so nothing moves when they swap
              Stack(
                alignment: Alignment.center,
                children: [
                  for (final (text, shown) in [(l10n.recoveryHowNewPhone, !open), (l10n.recoveryHowOpen, open)])
                    AnimatedOpacity(
                      opacity: shown ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'SpaceGrotesk',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tone,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One piece for each contact who must agree, filled as they do.
class RecoveryBar extends StatelessWidget {
  final int agreed, minimum;
  const RecoveryBar({super.key, required this.agreed, required this.minimum});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Row(
      children: [
        for (var i = 0; i < minimum; i++)
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 5,
              margin: EdgeInsets.symmetric(horizontal: minimum > 12 ? 1 : 2),
              decoration: BoxDecoration(
                color: i < agreed ? tokens.connectedAccent : tokens.borderMedium,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
      ],
    );
  }
}

/// One contact, dim until they vote; then a check or a cross on the corner.
class RecoveryVoter extends StatelessWidget {
  final Contact contact;
  final double size;
  final bool? says;
  const RecoveryVoter({super.key, required this.contact, required this.size, required this.says});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final badge = size * 0.42;
    return SizedBox(
      width: size + 4,
      height: size + 4,
      child: Stack(
        children: [
          AnimatedOpacity(
            opacity: says == null ? 0.45 : 1,
            duration: const Duration(milliseconds: 250),
            child: GlassContactIcon(contact: contact, address: contact.publicosAddress?.eip55With0x, size: size),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: AnimatedScale(
              scale: says == null ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              child: Container(
                width: badge,
                height: badge,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: says == false ? tokens.fallbackAccent : tokens.connectedAccent,
                  border: Border.all(color: tokens.surfaceDeep, width: 1.5),
                ),
                child: Icon(says == false ? Icons.close_rounded : Icons.check_rounded,
                    size: badge * 0.6, color: tokens.surfaceDeep),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
