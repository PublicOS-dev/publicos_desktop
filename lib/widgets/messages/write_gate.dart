import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/messages/answer_row.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

/// The input bar of a chat with [account], or what has to happen before there
/// is one: ask to write, wait for the answer, or answer their request.
/// Anything else than a 1:1 chat (a group's id, no id) is just the [child].
class WriteGate extends StatefulWidget {
  final String? account;
  final String name;
  final Widget child;
  const WriteGate({super.key, required this.account, required this.name, required this.child});

  @override
  State<WriteGate> createState() => WriteGateState();
}

class WriteGateState extends State<WriteGate> {
  /// What was last known, by who looks and at whom: a chat opened again shows
  /// it at once.
  static final Map<String, MessagesStanding> _last = {};

  StreamSubscription<String>? _contacts;
  int _turn = 0;
  bool _busy = false;

  String? get _account {
    final a = widget.account?.toLowerCase();
    return PublicOSMessages.isAccount(a) && a != PublicOSMessages.me ? a : null;
  }

  String get _key => '${PublicOSMessages.me}|$_account';

  @override
  void initState() {
    super.initState();
    PublicOSMessages.requests.addListener(check);
    PublicOSMessages.connected.addListener(check);
    _contacts = PublicOSMessages.contacts.listen((a) {
      if (a.toLowerCase() == _account) check();
    });
    check();
  }

  @override
  void didUpdateWidget(WriteGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account != widget.account) check();
  }

  @override
  void dispose() {
    PublicOSMessages.requests.removeListener(check);
    PublicOSMessages.connected.removeListener(check);
    _contacts?.cancel();
    super.dispose();
  }

  /// Asks again where the two accounts are. When it can not be told, the last
  /// answer stands: a send says by itself what went wrong.
  Future<void> check() async {
    final who = _account;
    if (who == null) return;
    final turn = ++_turn, key = _key;
    try {
      final now = await PublicOSMessages.standingWith(who);
      if (turn != _turn) return;
      _last[key] = now;
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('[messages] may this account write to $who: not known: $e');
    }
  }

  Future<void> _do(Future<void> Function(String account) what) async {
    final who = _account;
    if (who == null || _busy) return;
    setState(() => _busy = true);
    try {
      await what(who);
      await check();
    } catch (e) {
      debugPrint('[messages] a request with $who FAILED: $e');
      if (mounted) {
        final l10n = context.l10n;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(localizedError(l10n, e, fallback: l10n.groupAnswerFailed))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return switch (_account == null ? null : _last[_key]) {
      MessagesStanding.mustAsk => _Bar(l10n.messagesMustAsk(widget.name), [
          AnswerButton(label: l10n.messagesAskToWrite, onTap: _busy ? null : () => _do(PublicOSMessages.askToWrite)),
        ]),
      MessagesStanding.asked => _Bar(l10n.messagesRequestSent, const []),
      MessagesStanding.asksMe => _Bar(l10n.messagesRequestLine, [
          AnswerButton(label: l10n.publicContactsAccept, onTap: _busy ? null : () => _do(PublicOSMessages.acceptPerson)),
          AnswerButton(
              label: l10n.messagesIgnore,
              quiet: true,
              onTap: _busy ? null : () => _do(PublicOSMessages.denyPerson)),
        ]),
      _ => widget.child,
    };
  }
}

class _Bar extends StatelessWidget {
  final String line;
  final List<Widget> buttons;
  const _Bar(this.line, this.buttons);

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: tokens.borderSubtle))),
      child: Row(
        children: [
          Expanded(
            child: Text(
              line,
              textAlign: buttons.isEmpty ? TextAlign.center : TextAlign.start,
              style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13),
            ),
          ),
          for (final b in buttons) ...[const SizedBox(width: 8), b],
        ],
      ),
    );
  }
}
