import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/protocol_agreement_dialog.dart';

/// The wall for a new agreement version (twin of the client's
/// `components/agreement_gate.dart`; here it is a dialog over the shell).
///
/// An account accepts the protocol agreement when it is made. When a newer
/// version comes into force the chain answers "not agreed" for the account.
/// [check] asks the chain once the shell is up; when the signed-in account
/// has not accepted the version in force it shows the text in a dialog that
/// cannot be dismissed, sends `agree` on ACCEPT, and returns when the chain
/// confirmed it.
///
/// If the chain cannot be read, nothing is shown: a network problem must not
/// lock the app. The next start checks again.
class AgreementGate {
  /// The wall is raised only for a version in force at or above this one.
  // Version 3 is the first one published after accounts existed that had
  // never been asked; the app does not go back and ask for version 2.
  static const int minVersion = 3;

  static bool _running = false;

  static Future<void> check(BuildContext context) async {
    if (_running) return;
    _running = true;
    try {
      final address = PublicOS.myPublicosAddress;
      if (address == null || address.isEmpty) return;
      final account = EthereumAddress.fromHex(address);
      final version =
          await PublicOSAgreements.currentVersion(PublicOSAgreements.kindProtocol);
      if (version.toInt() < minVersion) return;
      if (await PublicOSAgreements.hasAgreed(
          PublicOSAgreements.kindProtocol, account)) {
        return;
      }
      final agreement =
          await PublicOSAgreements.currentText(PublicOSAgreements.kindProtocol);
      if (agreement == null) return;

      String? failure;
      while (context.mounted) {
        final l10n = context.l10n;
        final accepted = await showProtocolAgreementDialog(
          context,
          agreement: agreement,
          wall: true,
          title: l10n.agreementUpdateTitle,
          lead: failure == null
              ? l10n.agreementUpdateLead
              : (failure.isEmpty
                  ? l10n.agreementUpdateFailed
                  : '${l10n.agreementUpdateFailed} ($failure)'),
        );
        if (!accepted || !context.mounted) return;
        final ok = await _send(context);
        if (ok) return;
        failure = PublicOS.lastError ?? '';
      }
    } catch (_) {
      // Not read: say nothing, the next start checks again.
    } finally {
      _running = false;
    }
  }

  /// Sends the acceptance behind a small notice that cannot be dismissed.
  static Future<bool> _send(BuildContext context) async {
    final tokens = GlassTokens.of(context);
    final label = context.l10n.agreementUpdateSending;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: tokens.surfaceDeep,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      color: tokens.starkWhite, strokeWidth: 2),
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(label,
                      style: TextStyle(
                          fontFamily: 'SpaceGrotesk',
                          color: tokens.starkWhite,
                          fontSize: 14)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    bool ok = false;
    try {
      ok = await PublicOSAgreements.agree(PublicOSAgreements.kindProtocol);
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
    return ok;
  }
}
