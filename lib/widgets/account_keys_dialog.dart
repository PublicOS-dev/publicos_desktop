import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:wallet/wallet.dart';

import '../theme/glass_tokens.dart';

/// The keys of one account held on this device: which one the account signs
/// in with, choosing another, removing one. Opened from the account's card on
/// the sign-in screen, where no account is open yet. The publicos_client
/// equivalent is the bottom sheet `components/account_keys_sheet.dart`; this
/// is the same list as a glass dialog.
///
/// Completes `true` when the key in use changed.
Future<bool?> showAccountKeysDialog(
    BuildContext context, EthereumAddress account) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _AccountKeysDialog(account: account),
  );
}

class _AccountKeysDialog extends StatefulWidget {
  const _AccountKeysDialog({required this.account});

  final EthereumAddress account;

  @override
  State<_AccountKeysDialog> createState() => _AccountKeysDialogState();
}

class _AccountKeysDialogState extends State<_AccountKeysDialog> {
  List<({String session, bool active, bool hasPhrase})>? _keys;
  bool _busy = false;
  String? _asking; // the key whose removal is being confirmed
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final keys = await PublicOSAccounts.getStoredSessions(widget.account);
      if (mounted) setState(() => _keys = keys);
    } catch (_) {
      if (mounted) setState(() => _keys = const []);
    }
  }

  Future<void> _use(String session) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await PublicOSAccounts.selectStoredSession(
          widget.account, EthereumAddress.fromHex(session));
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = context.l10n.accountKeysFailed;
      });
    }
  }

  Future<void> _remove(String session) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await PublicOSAccounts.deleteStoredSession(
          widget.account, EthereumAddress.fromHex(session));
    } catch (_) {}
    await _load();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _asking = null;
      if (!ok) _error = context.l10n.accountKeysFailed;
    });
  }

  static String _short(String a) =>
      '${a.substring(0, 8)}…${a.substring(a.length - 6)}';

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final keys = _keys;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: GlassTheme.glassBox(context).copyWith(
              color: tokens.surfaceDeep.withValues(alpha: 0.92),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: DialogWidth.m),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.accountKeysTitle.toUpperCase(),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                            color: tokens.starkWhite,
                          ),
                        ),
                      ),
                      InkResponse(
                        onTap: _busy ? null : () => Navigator.pop(context),
                        radius: 18,
                        child: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: tokens.textDim,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.accountKeysSubtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.textDim,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (keys == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  else
                    for (final k in keys) ...[
                      _row(tokens, k),
                      const SizedBox(height: 8),
                    ],
                  if (_error != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(
      GlassTokens tokens, ({String session, bool active, bool hasPhrase}) k) {
    final l10n = context.l10n;
    final asking = _asking == k.session;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: k.active
            ? tokens.starkWhite.withValues(alpha: 0.14)
            : tokens.glassFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _short(k.session),
                      style: TextStyle(
                        fontSize: 14,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: tokens.starkWhite,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      k.hasPhrase
                          ? l10n.accountKeysHasPhrase
                          : l10n.accountKeysNoPhrase,
                      style: TextStyle(fontSize: 11, color: tokens.textDim),
                    ),
                  ],
                ),
              ),
              if (k.active)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    l10n.accountKeysInUse.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                      color: tokens.starkWhite,
                    ),
                  ),
                )
              else if (!asking) ...[
                _action(tokens, l10n.accountKeysRemove,
                    () => setState(() => _asking = k.session)),
                const SizedBox(width: 6),
                _action(tokens, l10n.accountKeysUse, () => _use(k.session),
                    primary: true),
              ],
            ],
          ),
          if (asking) ...[
            const SizedBox(height: 10),
            Text(
              l10n.accountKeysRemoveBody,
              style: TextStyle(fontSize: 12, color: tokens.textDim),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _action(tokens, l10n.dlgCancel,
                    () => setState(() => _asking = null)),
                const SizedBox(width: 6),
                _action(tokens, l10n.accountKeysRemove,
                    () => _remove(k.session),
                    primary: true),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _action(GlassTokens tokens, String label, VoidCallback onTap,
      {bool primary = false}) {
    return MouseRegion(
      cursor: _busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _busy ? null : onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: primary ? tokens.starkWhite : tokens.glassFillHover,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: primary ? tokens.background : tokens.starkWhite,
            ),
          ),
        ),
      ),
    );
  }
}
