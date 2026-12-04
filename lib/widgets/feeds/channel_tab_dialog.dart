import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Asked once, right after a channel is made: put it on the profile as a tab,
/// so others find it? A channel on no profile is reachable only by its address.
///
/// Built like the inbox-tab dialog (`inbox_tab_dialog.dart`): it shows the tabs
/// the profile already has, then the one being added, dashed, under the name
/// being typed; a name already in use is refused before anything is sent. It
/// owns the write, so a failure keeps the person here with the reason.
///
/// Returns true only when the chain confirmed the tab.
Future<bool?> showChannelTabDialog(
  BuildContext context, {
  required Channel channel,
  required String url,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ChannelTabDialog(channel: channel, url: url),
  );
}

class _ChannelTabDialog extends StatefulWidget {
  final Channel channel;
  final String url;
  const _ChannelTabDialog({required this.channel, required this.url});

  @override
  State<_ChannelTabDialog> createState() => _ChannelTabDialogState();
}

class _ChannelTabDialogState extends State<_ChannelTabDialog> {
  final _controller = TextEditingController();

  /// The names of the tabs this profile already shows (channels, web tabs and
  /// inboxes). Null while the read is in flight.
  List<String>? _existing;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.channel.name.trim();
    _controller.addListener(_onTyped);
    _loadExisting();
  }

  @override
  void dispose() {
    _controller.removeListener(_onTyped);
    _controller.dispose();
    super.dispose();
  }

  void _onTyped() => setState(() => _error = null);

  Future<void> _loadExisting() async {
    final names = <String>[];
    try {
      final key = Record.channelTabKey(widget.channel.slug);
      final records =
          await PublicOSContacts.getRecordsByType(RecordType.router);
      for (final r in records) {
        // A record left by an earlier channel of the same slug is the one
        // this write replaces: not a clash.
        if (r.key == key) continue;
        final n = (r.name ?? '').trim();
        if (n.isNotEmpty) names.add(n);
      }
      final me = PublicOS.myPublicosAddress;
      if (me != null) {
        final dir = await PublicOSXmtp.getAllAccountInboxIds(
            EthereumAddress.fromHex(me));
        if (dir != null) {
          names.addAll(dir.labels.where((l) => l.trim().isNotEmpty));
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _existing = names);
  }

  String get _typed => _controller.text.trim();

  bool get _isDuplicate =>
      _typed.isNotEmpty &&
      (_existing ?? const <String>[])
          .any((n) => n.toLowerCase() == _typed.toLowerCase());

  bool get _canSave =>
      !_saving && _existing != null && _typed.isNotEmpty && !_isDuplicate;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await PublicOSContacts.setRecord(Record.asRouter(
        key: Record.channelTabKey(widget.channel.slug),
        routerSubtype: RouterSubtype.channel,
        value: widget.url,
        name: _typed,
      ));
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _error = context.l10n.inboxTabSaveFailed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    const font = 'SpaceGrotesk';
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: c),
        );

    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DialogWidth.m),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: GlassTheme.glassBox(context)
              .copyWith(color: tokens.surfaceDeep),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.tab_rounded, size: 20, color: tokens.starkWhite),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        l10n.createdChannelTabAskTitle.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: font,
                          color: tokens.starkWhite,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.createdChannelTabAskBody(widget.channel.name),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 12,
                    height: 1.5,
                    color: tokens.textDim,
                  ),
                ),
                const SizedBox(height: 16),
                _preview(tokens),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  enabled: !_saving,
                  maxLength: 40,
                  style: TextStyle(fontFamily: font, color: tokens.starkWhite),
                  decoration: InputDecoration(
                    hintText: l10n.createdChannelTabNameHint,
                    hintStyle:
                        TextStyle(fontFamily: font, color: tokens.textDim),
                    filled: true,
                    fillColor: tokens.glassFill,
                    border: border(tokens.borderSubtle),
                    enabledBorder: border(tokens.borderSubtle),
                    focusedBorder: border(tokens.borderMedium),
                    errorMaxLines: 2,
                    errorText:
                        _isDuplicate ? l10n.inboxTabDuplicate(_typed) : _error,
                  ),
                  onSubmitted: (_) {
                    if (_canSave) _save();
                  },
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.starkWhite,
                          side: BorderSide(color: tokens.borderMedium),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed:
                            _saving ? null : () => Navigator.pop(context, false),
                        child: Text(
                          l10n.chatScreenConsentNo.toUpperCase(),
                          style: const TextStyle(
                            fontFamily: font,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: tokens.starkWhite,
                          foregroundColor: tokens.background,
                          disabledBackgroundColor: tokens.glassFill,
                          disabledForegroundColor: tokens.textDim,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _canSave ? _save : null,
                        child: _saving
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: tokens.background,
                                ),
                              )
                            : Text(
                                l10n.chatScreenConsentYes.toUpperCase(),
                                style: const TextStyle(
                                  fontFamily: font,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1,
                                ),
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
    );
  }

  /// The profile's tabs as they are, then the one this adds, dashed.
  Widget _preview(GlassTokens tokens) {
    final l10n = context.l10n;
    final existing = _existing;
    if (existing == null) {
      return SizedBox(
        height: 52,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: tokens.textDim),
          ),
        ),
      );
    }
    final shown = existing.take(2).toList();
    final hidden = existing.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (shown.isEmpty)
          _row(tokens, label: l10n.createdChannelTabNoneYet, muted: true)
        else
          for (final n in shown) _row(tokens, label: n, glyph: Icons.tab_rounded),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(left: 48, top: 2, bottom: 2),
            child: Text(
              l10n.inboxTabMore(hidden),
              style: TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  fontSize: 12,
                  color: tokens.textDim),
            ),
          ),
        _row(
          tokens,
          label: _typed.isEmpty ? l10n.createdChannelTabNameHint : _typed,
          ghost: true,
          muted: _typed.isEmpty,
        ),
      ],
    );
  }

  Widget _row(
    GlassTokens tokens, {
    required String label,
    IconData? glyph,
    bool ghost = false,
    bool muted = false,
  }) {
    final fg = muted ? tokens.textDim : tokens.starkWhite;
    final clash = ghost && _isDuplicate;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            height: 36,
            child: ghost
                ? CustomPaint(
                    painter: _DashedBoxPainter(
                        color:
                            clash ? tokens.softDanger : tokens.borderMedium),
                    child: Center(
                      child: Icon(Icons.rss_feed_rounded, size: 18, color: fg),
                    ),
                  )
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.glassFill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: glyph == null
                        ? null
                        : Center(child: Icon(glyph, size: 18, color: fg)),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: clash ? tokens.softDanger : fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A dashed rounded square: the tab that does not exist yet.
class _DashedBoxPainter extends CustomPainter {
  final Color color;
  const _DashedBoxPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(10)));
    const dash = 4.0;
    const gap = 3.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBoxPainter old) => old.color != color;
}
