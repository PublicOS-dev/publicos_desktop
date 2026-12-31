import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/growing_list.dart';
import 'package:publicos_desktop/widgets/recovery_minimum.dart';
import 'package:publicos_desktop/widgets/system_app_action_button.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/revert_reason_l10n.dart';

/// The person behind an address, or a stand-in with the short address while
/// they load or when they can't be read.
Contact recoveryStandIn(EthereumAddress address) {
  final a = address.eip55With0x;
  final short = '${a.substring(0, 6)}…${a.substring(a.length - 4)}';
  return Contact(displayName: short, publicosDisplayName: short, publicosAddress: address, records: []);
}

/// "9h 40m remaining", for a vote.
String recoveryTimeLeft(AppLocalizations l10n, DateTime endsAt) {
  final left = endsAt.difference(DateTime.now());
  if (left.isNegative) return l10n.accountCenterExpired;
  return left.inHours > 0
      ? l10n.accountCenterRemainingHours(left.inHours, left.inMinutes % 60)
      : l10n.accountCenterRemainingMinutes(left.inMinutes);
}

/// What to tell the person about a vote that did not simply count, or null.
String? recoveryResultText(AppLocalizations l10n, RecoveryVoteResult result, String name) => switch (result.outcome) {
      RecoveryVoteOutcome.counted => null,
      RecoveryVoteOutcome.recovered => l10n.recoveryVoteDone(name),
      RecoveryVoteOutcome.stopped => l10n.recoveryVoteStopped,
      RecoveryVoteOutcome.passedButFailed => l10n.recoveryVotePassedFailed(name),
      RecoveryVoteOutcome.unconfirmed => l10n.recoveryVoteUnconfirmed,
      RecoveryVoteOutcome.refused => localizedRevertReason(l10n, result.reason, fallback: l10n.errCastVoteFailed),
    };

/// An open recovery vote: how many agreed, who, how long is left, and my vote.
/// The same panel after scanning the code and in the Account app.
class RecoveryVotePanel extends StatefulWidget {
  /// Where it stands; its vote is open.
  final RecoveryStatus status;

  /// The person being recovered.
  final String name;
  final EthereumAddress? me;

  /// The key in the code I scanned, when I got here by scanning. A vote for
  /// another key only takes a no from here.
  final EthereumAddress? scannedKey;

  /// I started it just now.
  final bool mine;

  /// The vote is over, by my vote.
  final ValueChanged<RecoveryVoteOutcome>? onEnded;

  /// The chain, replaceable in tests.
  final Future<RecoveryVoteResult> Function(bool yes)? vote;
  final Future<RecoveryStatus> Function()? read;
  final Future<Contact> Function(EthereumAddress)? person;

  const RecoveryVotePanel({
    super.key,
    required this.status,
    required this.name,
    required this.me,
    this.scannedKey,
    this.mine = false,
    this.onEnded,
    this.vote,
    this.read,
    this.person,
  });

  @override
  State<RecoveryVotePanel> createState() => _RecoveryVotePanelState();
}

class _RecoveryVotePanelState extends State<RecoveryVotePanel> {
  late RecoveryStatus _status = widget.status;
  final Map<EthereumAddress, Contact> _people = {};
  bool? _sending; // the answer on its way
  RecoveryVoteResult? _result;

  RecoveryVote get _vote => _status.vote!;
  bool get _over => switch (_result?.outcome) {
        RecoveryVoteOutcome.recovered || RecoveryVoteOutcome.stopped || RecoveryVoteOutcome.passedButFailed => true,
        _ => false,
      };

  /// Everyone who can vote, and whoever voted and was taken off the list since.
  List<EthereumAddress> get _everyone => {
        ..._status.contacts,
        _vote.startedBy,
        for (final a in _vote.voters?.keys ?? const <String>[]) EthereumAddress.fromHex(a),
      }.toList();

  @override
  void initState() {
    super.initState();
    _loadPeople();
    if (widget.mine) _reread();
  }

  @override
  void didUpdateWidget(RecoveryVotePanel old) {
    super.didUpdateWidget(old);
    if (old.status != widget.status) {
      _status = widget.status;
      _loadPeople();
    }
  }

  Future<void> _loadPeople() => Future.wait([
        for (final a in _everyone)
          if (!_people.containsKey(a))
            (widget.person ?? PublicOSContacts.fetchContact)(a).then((c) {
              if (mounted) setState(() => _people[a] = c);
            }, onError: (_) {}),
      ]);

  /// The count on the chain may lag on another node: what my own receipt said
  /// stays until a read has it too.
  Future<void> _reread() async {
    try {
      final now = await (widget.read ?? () => PublicOSRecovery.getRecoveryStatus(_status.account))();
      if (!mounted || now.vote == null || now.vote!.yes + now.vote!.no < _vote.yes + _vote.no) return;
      setState(() => _status = now);
      _loadPeople();
    } catch (_) {}
  }

  Future<void> _send(bool yes) async {
    setState(() {
      _sending = yes;
      _result = null;
    });
    RecoveryVoteResult result;
    try {
      result = await (widget.vote ??
          (yes) => PublicOSRecovery.castRecoveryVoteAndConfirm(
              targetAccountAddress: _status.account, voteToAdd: yes))(yes);
    } catch (e) {
      result = RecoveryVoteResult(RecoveryVoteOutcome.refused, e.toString());
    }
    if (!mounted) return;
    final v = _vote, me = widget.me;
    setState(() {
      _sending = null;
      _result = result;
      if (result.wasCounted) {
        _status = RecoveryStatus(
          account: _status.account,
          contacts: _status.contacts,
          minimum: _status.minimum,
          vote: RecoveryVote(
            newSession: v.newSession,
            startedBy: v.startedBy,
            endsAt: v.endsAt,
            minimum: v.minimum,
            yes: v.yes + (yes ? 1 : 0),
            no: v.no + (yes ? 0 : 1),
            voters: {...?v.voters, if (me != null) me.eip55With0x.toLowerCase(): yes},
          ),
        );
      }
    });
    if (_over) {
      widget.onEnded?.call(result.outcome);
    } else {
      _reread();
    }
  }

  String _names(bool yes, AppLocalizations l10n) => [
        for (final a in _everyone)
          if (_vote.voteOf(a) == yes)
            a == widget.me ? l10n.recoveryVoteYou : (_people[a] ?? recoveryStandIn(a)).displayName,
      ].join(', ');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = GlassTokens.of(context);
    TextStyle style(Color color, [double size = 12, FontWeight weight = FontWeight.w500]) =>
        TextStyle(fontFamily: 'SpaceGrotesk', fontSize: size, height: 1.4, color: color, fontWeight: weight);

    final everyone = _everyone;
    final size = everyone.length <= 8 ? 38.0 : 28.0;
    final my = widget.me == null ? null : _vote.voteOf(widget.me!);
    final otherPhone = widget.scannedKey != null && widget.scannedKey != _vote.newSession;
    final closed = _over || !_vote.endsAt.isAfter(DateTime.now());
    final key = recoveryStandIn(_vote.newSession).displayName;
    final said = _result == null ? null : recoveryResultText(l10n, _result!, widget.name);
    final good = _result?.outcome == RecoveryVoteOutcome.recovered;
    final agreed = _names(true, l10n), rejected = _names(false, l10n);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.glassFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(l10n.recoveryHowCount(_vote.yes, _vote.minimum), style: style(tokens.starkWhite, 15, FontWeight.w800)),
                  if (!_over) Text(recoveryTimeLeft(l10n, _vote.endsAt), style: style(tokens.textDim)),
                ],
              ),
              const SizedBox(height: 10),
              RecoveryBar(agreed: _vote.yes, minimum: _vote.minimum),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in everyone)
                    RecoveryVoter(contact: _people[a] ?? recoveryStandIn(a), size: size, says: _vote.voteOf(a)),
                ],
              ),
              const SizedBox(height: 10),
              // names only when they were read; the counts are always right
              if (_vote.voters != null) Text(l10n.recoveryVoteAgreedBy(agreed), style: style(tokens.starkWhite)),
              GrowIn(
                child: _vote.no == 0
                    ? null
                    : Text(
                        rejected.isEmpty ? l10n.recoveryVoteRejectedCount(_vote.no) : l10n.recoveryVoteRejectedBy(rejected),
                        style: style(tokens.fallbackAccent),
                      ),
              ),
              Text(l10n.recoveryVoteNewKey(key), style: style(tokens.textDim)),
            ],
          ),
        ),
        GrowIn(
          child: said == null
              ? null
              : _Said(
                  icon: good ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                  color: good ? tokens.connectedAccent : tokens.fallbackAccent,
                  text: said,
                ),
        ),
        GrowIn(
          child: closed || my != null || !otherPhone
              ? null
              : _Said(
                  icon: Icons.warning_amber_rounded,
                  color: tokens.fallbackAccent,
                  text: l10n.recoveryVoteOtherPhone,
                ),
        ),
        GrowIn(
          child: closed || my == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        my
                            ? l10n.recoveryVoteYouAgreed(_vote.minimum - _vote.yes)
                            : l10n.recoveryVoteYouRejected(_vote.minimum),
                        style: style(tokens.starkWhite, 13, FontWeight.w700),
                      ),
                      if (my) ...[
                        const SizedBox(height: 4),
                        Text(l10n.recoveryVoteTellOthers(widget.name), style: style(tokens.textDim)),
                      ],
                    ],
                  ),
                ),
        ),
        GrowIn(
          child: closed || my != null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!otherPhone) ...[
                      const SizedBox(height: 12),
                      Text(l10n.recoveryVoteAsk(widget.name), style: style(tokens.fallbackAccent)),
                    ],
                    const SizedBox(height: 12),
                    if (_sending != null)
                      SystemAppActionButton(
                          label: l10n.recoveryVoteSending, icon: Icons.hourglass_top_rounded, onTap: null)
                    else
                      // side by side, or one over the other when the words don't fit
                      LayoutBuilder(builder: (context, box) {
                        final stacked = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 270;
                        return Flex(
                          direction: stacked ? Axis.vertical : Axis.horizontal,
                          mainAxisSize: stacked ? MainAxisSize.min : MainAxisSize.max,
                          children: [
                            for (final (i, yes) in [if (!otherPhone) true, false].indexed) ...[
                              if (i > 0) const SizedBox(width: 10, height: 10),
                              Flexible(
                                flex: stacked ? 0 : 1,
                                child: SystemAppActionButton(
                                  label: yes ? l10n.accountCenterApprove : l10n.accountCenterReject,
                                  icon: yes ? Icons.check_circle_rounded : Icons.cancel_rounded,
                                  onTap: () => _send(yes),
                                ),
                              ),
                            ],
                          ],
                        );
                      }),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Said extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Said({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontFamily: 'SpaceGrotesk', fontSize: 12, height: 1.4, fontWeight: FontWeight.w600, color: color)),
            ),
          ],
        ),
      );
}

/// Someone who has me as a contact and has a vote open: tap to see it.
class OpenRecoveryRow extends StatelessWidget {
  final RecoveryStatus status;
  final Contact contact;
  final EthereumAddress? me;
  final VoidCallback onTap;
  const OpenRecoveryRow({super.key, required this.status, required this.contact, required this.me, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = GlassTokens.of(context);
    final vote = status.vote!;
    final voted = me != null && vote.voteOf(me!) != null;
    TextStyle style(Color color, double size, FontWeight weight) =>
        TextStyle(fontFamily: 'SpaceGrotesk', fontSize: size, height: 1.35, color: color, fontWeight: weight);
    return Material(
      color: tokens.glassFill,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              GlassContactIcon(contact: contact, address: status.account.eip55With0x, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(contact.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style(tokens.starkWhite, 14, FontWeight.w700)),
                    Text(
                        '${l10n.recoveryHowCount(vote.yes, vote.minimum)} · ${recoveryTimeLeft(l10n, vote.endsAt)}',
                        style: style(tokens.textDim, 12, FontWeight.w500)),
                    Text(voted ? l10n.recoveryVoteYouVoted : l10n.recoveryVoteWaiting,
                        style: style(voted ? tokens.textDim : tokens.fallbackAccent, 12, FontWeight.w700)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: tokens.textDim),
            ],
          ),
        ),
      ),
    );
  }
}
