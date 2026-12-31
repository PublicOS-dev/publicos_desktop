import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/glass_contact_icon.dart';

import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Where a pack link lands (`https://publicos.dev/addstickers?url=<pack file>`):
/// reads the pack file, downloads the stickers (each checked against its
/// hash), checks the signature against the chain, shows all of it, and adds
/// the pack when the user says so. Nothing is kept until ADD.
class AddStickerPackPage extends StatefulWidget {
  final String url;

  const AddStickerPackPage({super.key, required this.url});

  @override
  State<AddStickerPackPage> createState() => _AddStickerPackPageState();
}

class _AddStickerPackPageState extends State<AddStickerPackPage> {
  StickerPackDownload? _pack;

  /// The signer's account, for the avatar on the signature line.
  Contact? _signer;
  bool _already = false;
  bool _adding = false;
  bool _added = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final url = Uri.parse(widget.url);
      final results = await Future.wait<Object>([
        PublicOSStickerPacks.fetchPack(url),
        PublicOSStickerPacks.hasPack(url),
      ]);
      if (!mounted) return;
      setState(() {
        _pack = results[0] as StickerPackDownload;
        _already = results[1] as bool;
      });
      debugPrint('[stickers] ${widget.url}: ${_pack!.signature.state.name} '
          '${_pack!.signature.reason}');
      _loadSigner(_pack!.signature.account);
    } catch (e) {
      debugPrint('[stickers] pack ${widget.url}: $e');
      if (!mounted) return;
      setState(() => _error = e is FormatException ? e.message : '$e');
    }
  }

  Future<void> _loadSigner(String? account) async {
    if (account == null) return;
    final address = EthereumAddress.fromHex(account);
    try {
      final contact = await PublicOSContacts.getContact(address) ??
          await PublicOSContacts.fetchContact(address);
      if (mounted) setState(() => _signer = contact);
    } catch (e) {
      debugPrint('[stickers] signer contact: $e');
    }
  }

  Future<void> _add() async {
    final pack = _pack;
    if (pack == null || _adding) return;
    setState(() => _adding = true);
    try {
      await PublicOSStickerPacks.addPack(pack);
      if (!mounted) return;
      setState(() {
        _adding = false;
        _added = true;
      });
    } catch (e) {
      debugPrint('[stickers] add failed: $e');
      if (!mounted) return;
      setState(() {
        _adding = false;
        _error = '$e';
      });
    }
  }

  /// The signature line: who signed, or the warning.
  Widget _signatureLine(StickerPackSignature sig, GlassTokens tokens) {
    final l10n = context.l10n;
    final who = sig.org != null
        ? l10n.stickerPackSignedFor(sig.accountName, sig.orgName)
        : l10n.stickerPackSignedBy(sig.accountName);
    final (IconData icon, Color color, String text) = switch (sig.state) {
      StickerPackSignatureState.valid => (
          sig.isCitizen ? Icons.verified_rounded : Icons.check_circle_outline,
          sig.isCitizen ? tokens.connectedAccent : tokens.starkWhite,
          who,
        ),
      StickerPackSignatureState.oldKey => (
          Icons.history_rounded,
          tokens.textDim,
          '$who · ${l10n.stickerPackOldKey}',
        ),
      StickerPackSignatureState.unsigned => (
          Icons.warning_amber_rounded,
          tokens.softDanger,
          l10n.stickerPackUnsigned,
        ),
      StickerPackSignatureState.invalid => (
          Icons.gpp_bad_outlined,
          tokens.softDanger,
          l10n.stickerPackBadSignature,
        ),
      StickerPackSignatureState.unchecked => (
          Icons.cloud_off_rounded,
          tokens.textDim,
          l10n.stickerPackUnchecked,
        ),
    };
    final good = (sig.state == StickerPackSignatureState.valid ||
            sig.state == StickerPackSignatureState.oldKey) &&
        sig.account != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Row(
        crossAxisAlignment:
            good ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          // A good signature shows who signed, as a small avatar that opens
          // that profile.
          if (good)
            GlassContactIcon(
              contact: _signer,
              address: EthereumAddress.fromHex(sig.account!).eip55With0x,
              size: 26,
              opensProfile: true,
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 16, color: color),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.35, color: color),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final pack = _pack;

    Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            l10n.stickerPackCantOpen,
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textDim, fontSize: 14, height: 1.4),
          ),
        ),
      );
    } else if (pack == null) {
      body = const Center(
          child: PhigitalLoadingWidget(size: 28, showShadows: false));
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 2),
            child: Text(
              pack.manifest.name,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: tokens.starkWhite,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              l10n.stickerPackFromLine(pack.manifest.host, pack.files.length),
              style: TextStyle(fontSize: 13, color: tokens.textDim),
            ),
          ),
          _signatureLine(pack.signature, tokens),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: pack.files.length,
              itemBuilder: (context, i) => Image.memory(
                pack.files[i],
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: SizedBox(
              height: 48,
              child: TextButton(
                onPressed: (_added || _adding) ? null : _add,
                style: TextButton.styleFrom(
                  backgroundColor: tokens.surfaceElevated,
                  disabledBackgroundColor: tokens.surfaceElevated,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _adding
                    ? const PhigitalLoadingWidget(size: 20, showShadows: false)
                    : Text(
                        _added
                            ? l10n.stickerPackAdded
                            : (_already
                                ? l10n.stickerPackUpdate
                                : l10n.stickerPackAdd),
                        style: TextStyle(
                          fontFamily: 'SpaceGrotesk',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: _added ? tokens.textDim : tokens.starkWhite,
                        ),
                      ),
              ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: tokens.starkWhite),
        title: Text(
          l10n.stickerPackTitle,
          style: TextStyle(
            fontFamily: 'SpaceGrotesk',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: tokens.starkWhite,
          ),
        ),
      ),
      body: body,
    );
  }
}
