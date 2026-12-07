import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/widgets/add_session_dialog.dart';
import 'package:publicos_desktop/widgets/new_account_dialog.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_core/publicos_core.dart';

/// Pulls the `publicos-claim:` consent message out of pasted text. Accepts the
/// bare message (what the link-device dialog copies), the `publicos://<route>/…`
/// link a QR holds, and either one with text around it (a chat app's "name:"
/// prefix, a trailing newline). Null when there is no message in it.
String? consentUriFromPaste(String pasted) {
  var text = pasted.trim();
  if (text.isEmpty) return null;
  // The QR's link carries the message percent-encoded.
  if (text.contains('%3A') || text.contains('%3a')) {
    try {
      text = Uri.decodeComponent(text);
    } catch (_) {/* not an encoded link; read it as typed */}
  }
  final i = text.indexOf('$consentUriScheme:');
  if (i < 0) return null;
  // base64url has no whitespace: the message ends at the first one.
  final rest = text.substring(i);
  final end = rest.indexOf(RegExp(r'\s'));
  return end < 0 ? rest : rest.substring(0, end);
}

/// The citizen's side of "copy your signed message": paste the message a
/// newcomer (or one's own new device) sent, and continue into the same confirm
/// dialog a scanned QR opens. Nothing is submitted here; the pasted text goes
/// through `decodeConsentUri` and then to the confirm dialog for its kind.
/// A fallback for a phone whose camera does not open `publicos://` QRs, and
/// the way to do it when the two people are not together.
Future<void> showPasteRequestDialog(
  BuildContext context, {
  required ConsentKind expect,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PasteRequestDialog(expect: expect, host: context),
  );
}

class _PasteRequestDialog extends StatefulWidget {
  final ConsentKind expect;
  /// The context the confirm dialog opens on, once this one is closed.
  final BuildContext host;
  const _PasteRequestDialog({required this.expect, required this.host});

  @override
  State<_PasteRequestDialog> createState() => _PasteRequestDialogState();
}

class _PasteRequestDialogState extends State<_PasteRequestDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted || text == null || text.isEmpty) return;
    setState(() {
      _controller.text = text.trim();
      _error = null;
    });
  }

  void _continue() {
    final l10n = context.l10n;
    final uri = consentUriFromPaste(_controller.text);
    ConsentPayload? payload;
    if (uri != null) {
      try {
        payload = decodeConsentUri(uri);
      } on FormatException {
        payload = null;
      }
    }
    if (uri == null || payload == null) {
      setState(() => _error = l10n.pasteRequestInvalid);
      return;
    }
    if (payload.kind != widget.expect) {
      setState(() => _error = payload!.kind == ConsentKind.addSession
          ? l10n.pasteRequestIsAddSession
          : l10n.pasteRequestIsNewAccount);
      return;
    }
    final isAdd = payload.kind == ConsentKind.addSession;
    final host = widget.host;
    Navigator.of(context).pop();
    // The desktop has no route for these: the confirm dialog (the client's,
    // ported) opens straight on the screen that opened this one.
    if (!host.mounted) return;
    showDialog<void>(
      context: host,
      barrierDismissible: false,
      builder: (_) => isAdd
          ? AddSessionDialog(payload: uri)
          : NewAccountDialog(payload: uri),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final hasText = _controller.text.trim().isNotEmpty;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            decoration: BoxDecoration(
              color: tokens.surfaceDeep,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                  minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.expect == ConsentKind.addSession
                          ? l10n.pasteRequestTitleAddSession
                          : l10n.pasteRequestTitleNewAccount,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: tokens.starkWhite,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.pasteRequestBody,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: tokens.textDim, fontSize: 12, height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _controller,
                      minLines: 3,
                      maxLines: 5,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: TextStyle(
                        color: tokens.starkWhite,
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                      onChanged: (_) => setState(() => _error = null),
                      decoration: InputDecoration(
                        labelText: l10n.pasteRequestFieldLabel,
                        alignLabelWithHint: true,
                        errorText: _error,
                        errorMaxLines: 3,
                        labelStyle: TextStyle(color: tokens.textDim),
                        filled: true,
                        fillColor: tokens.glassFillHover,
                        border: OutlineInputBorder(
                          borderSide: BorderSide(color: tokens.borderSubtle),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: tokens.borderSubtle),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: tokens.starkWhite),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.starkWhite,
                        side: BorderSide(color: tokens.borderMedium),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _pasteFromClipboard,
                      icon: const Icon(Icons.content_paste_rounded, size: 16),
                      label: Text(
                        l10n.pasteRequestPaste,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, letterSpacing: 2),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: tokens.starkWhite,
                              side: BorderSide(color: tokens.borderMedium),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              l10n.linkDeviceDialogClose,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 2),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: tokens.starkWhite,
                              foregroundColor: tokens.background,
                              disabledBackgroundColor:
                                  tokens.starkWhite.withValues(alpha: 0.3),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: hasText ? _continue : null,
                            child: Text(
                              l10n.pasteRequestContinue,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
