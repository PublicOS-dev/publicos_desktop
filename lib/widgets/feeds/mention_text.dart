import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zero_mentions/zero_mentions.dart';

import 'package:publicos_desktop/router_helpers.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Resolves mention addresses to current display names — local-first, chain
/// on miss, **never persisted** (the mention_system hard rule: no ghost
/// contact rows; `fetchContact` is display-only and only self-persists).
///
/// One instance per view (page/list) so every unique address resolves once
/// and the cache dies with the view — names re-read fresh on next open, no
/// TTL bookkeeping. Widgets listen and restyle when names land.
class MentionResolver extends ChangeNotifier {
  MentionResolver({Map<String, Contact> seed = const {}}) {
    for (final e in seed.entries) {
      if (e.value.displayName.isNotEmpty) {
        _names[e.key.toLowerCase()] = e.value.displayName;
      }
    }
  }

  final Map<String, String> _names = {}; // lower 0x… → display name
  final Set<String> _inFlight = {};
  final Set<String> _failed = {}; // don't re-hammer the chain this view
  bool _storedLoaded = false;
  bool _disposed = false;

  /// Resolved name, or null (unknown / still resolving / failed → caller
  /// falls back to a truncated address).
  String? nameOf(String address) => _names[address.toLowerCase()];

  /// Kick off resolution for any of [addresses] not yet known. Fire-and-
  /// forget: listeners are notified as names land, render never blocks.
  void ensure(Iterable<String> addresses) {
    final missing = <String>[];
    for (final a in addresses) {
      final k = a.toLowerCase();
      if (_names.containsKey(k) || _inFlight.contains(k) || _failed.contains(k)) {
        continue;
      }
      _inFlight.add(k);
      missing.add(a);
    }
    if (missing.isNotEmpty) _resolve(missing);
  }

  Future<void> _resolve(List<String> addresses) async {
    // L1 — one local-DB read per view, shared by every request.
    if (!_storedLoaded) {
      _storedLoaded = true;
      try {
        final stored = await PublicOSContacts.getStoredContacts();
        for (final c in stored) {
          final addr = c.publicosAddress?.eip55With0x;
          if (addr != null && c.displayName.isNotEmpty) {
            _names.putIfAbsent(addr.toLowerCase(), () => c.displayName);
          }
        }
      } catch (_) {}
    }
    var landed = false;
    for (final address in addresses) {
      final k = address.toLowerCase();
      if (_names.containsKey(k)) {
        _inFlight.remove(k);
        landed = true;
        continue;
      }
      // L2 — chain read, display-only. Deliberately NOT saved: mention
      // resolution must never create a contact row.
      try {
        final contact =
            await PublicOSContacts.fetchContact(EthereumAddress.fromHex(address));
        if (contact.displayName.isNotEmpty) {
          _names[k] = contact.displayName;
          landed = true;
        } else {
          _failed.add(k);
        }
      } catch (_) {
        _failed.add(k);
      }
      _inFlight.remove(k);
    }
    if (landed && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Drop-in replacement for a plain `Text` over wire content that may carry
/// `@[0xAddr]` tokens: parses, resolves via [resolver], renders mentions as
/// styled tappable `@displayname` spans (truncated address while unresolved),
/// tap → profile. Plain text renders unchanged — including the token-free
/// common case.
class MentionText extends StatefulWidget {
  const MentionText(
    this.text, {
    super.key,
    this.resolver,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.linkify = false,
  });

  /// Post text: web addresses (`http://`, `https://`) in the
  /// text become taps that open them. The text itself is unchanged.
  final bool linkify;

  /// Wire-form text (raw `@[0xAddr]` tokens allowed).
  final String text;

  /// Shared per-view resolver; when null the widget owns a private one
  /// (fine for isolated sites — feed cards resolve lazily per card).
  final MentionResolver? resolver;

  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Bio and text cards align their text; posts leave it null.
  final TextAlign? textAlign;

  @override
  State<MentionText> createState() => _MentionTextState();
}

class _MentionTextState extends State<MentionText> {
  MentionResolver? _ownResolver;
  final List<TapGestureRecognizer> _recognizers = [];

  MentionResolver get _resolver =>
      widget.resolver ?? (_ownResolver ??= MentionResolver());

  @override
  void initState() {
    super.initState();
    _resolver.addListener(_onResolved);
  }

  @override
  void didUpdateWidget(MentionText old) {
    super.didUpdateWidget(old);
    if (old.resolver != widget.resolver) {
      (old.resolver ?? _ownResolver)?.removeListener(_onResolved);
      _resolver.addListener(_onResolved);
    }
  }

  void _onResolved() {
    if (mounted) setState(() {});
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    (widget.resolver ?? _ownResolver)?.removeListener(_onResolved);
    _ownResolver?.dispose();
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final segments = parseMentions(widget.text);
    final hasLinks = widget.linkify && _webAddress.hasMatch(widget.text);
    // Fast path: no tokens → plain Text, zero overhead.
    if (!hasLinks && segments.length == 1 && segments.single is TextSegment) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
        textAlign: widget.textAlign,
      );
    }

    final tokens = GlassTokens.of(context);
    final mentionStyle = (widget.style ?? const TextStyle()).copyWith(
      color: tokens.connectedAccent,
      fontWeight: FontWeight.w600,
    );

    _resolver.ensure(
        segments.whereType<MentionRef>().map((segment) => segment.address));

    _disposeRecognizers();
    final linkStyle = mentionStyle.copyWith(
      fontWeight: widget.style?.fontWeight,
      decoration: TextDecoration.underline,
      decorationColor: tokens.connectedAccent,
    );
    final spans = <InlineSpan>[
      for (final seg in segments)
        ...switch (seg) {
          TextSegment(:final text) => hasLinks
              ? _linkSpans(text, linkStyle)
              : [TextSpan(text: text)],
          MentionRef() => [_mentionSpan(seg, mentionStyle)],
        },
    ];
    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textAlign: widget.textAlign,
    );
  }

  /// Web addresses in post text. Punctuation that ends a sentence is left
  /// out of the address (`see https://x.dev.` opens `https://x.dev`).
  static final RegExp _webAddress =
      RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

  List<InlineSpan> _linkSpans(String text, TextStyle linkStyle) {
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in _webAddress.allMatches(text)) {
      var url = m.group(0)!;
      while (url.isNotEmpty &&
          ('.,;:!?\'"]'.contains(url[url.length - 1]) ||
              (url.endsWith(')') && !url.contains('(')))) {
        url = url.substring(0, url.length - 1);
      }
      if (m.start > at) out.add(TextSpan(text: text.substring(at, m.start)));
      final r = TapGestureRecognizer()..onTap = () => _openWebAddress(url);
      _recognizers.add(r);
      out.add(TextSpan(text: url, style: linkStyle, recognizer: r));
      at = m.start + url.length;
    }
    if (at < text.length) out.add(TextSpan(text: text.substring(at)));
    return out;
  }

  /// Same as the card's link button: opens in the browser.
  Future<void> _openWebAddress(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    } catch (_) {}
  }

  InlineSpan _mentionSpan(MentionRef seg, TextStyle mentionStyle) {
    final address = seg.address;
    return TextSpan(
      text: '@${_resolver.nameOf(address) ?? truncatedAddress(address)}',
      style: mentionStyle,
      recognizer: _recognizer(address),
    );
  }

  TapGestureRecognizer _recognizer(String address) {
    final r = TapGestureRecognizer()
      ..onTap = () => AppNav.toProfile(context, address);
    _recognizers.add(r);
    return r;
  }
}

/// A card's text, sized to the box it is given.
///
/// A card's text used to take its size from the card's width alone, so
/// anything longer than a few words ended in an ellipsis. Here the text
/// starts at [style]'s size, the largest, and steps down through [steps]
/// until the whole text fits; it never goes under [minFontSize], and only
/// a text that does not fit even there is cut with an ellipsis. Fixed steps,
/// not any size, so cards side by side land on the same few sizes.
///
/// What is measured is what is shown: a mention counts as its name
/// (`@assistant`), not as its 44-character token, and the size is picked
/// again when a name arrives.
class FittedMentionText extends StatefulWidget {
  const FittedMentionText(
    this.text, {
    super.key,
    required this.style,
    required this.minFontSize,
    this.textAlign,
    this.alignment = Alignment.center,
  });

  final String text;
  final TextStyle style;
  final double minFontSize;
  final TextAlign? textAlign;
  final Alignment alignment;

  static const List<double> steps = [1.0, 0.85, 0.72, 0.6];

  @override
  State<FittedMentionText> createState() => _FittedMentionTextState();
}

class _FittedMentionTextState extends State<FittedMentionText> {
  final MentionResolver _resolver = MentionResolver();

  @override
  void initState() {
    super.initState();
    _resolver.addListener(_onResolved);
  }

  void _onResolved() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _resolver.removeListener(_onResolved);
    _resolver.dispose();
    super.dispose();
  }

  /// The text as it is painted: each mention as its name, or as the short
  /// address while the name is not known yet.
  String _shown() {
    final out = StringBuffer();
    for (final seg in parseMentions(widget.text)) {
      switch (seg) {
        case TextSegment(:final text):
          out.write(text);
        case MentionRef(:final address):
          out.write('@${_resolver.nameOf(address) ?? truncatedAddress(address)}');
      }
    }
    return out.toString();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final double largest = widget.style.fontSize ?? 14;
      final double smallest =
          widget.minFontSize < largest ? widget.minFontSize : largest;
      double chosen = largest;
      if (c.maxWidth.isFinite && c.maxHeight.isFinite) {
        chosen = smallest; // what stays when nothing fits: cut at the floor
        final shown = _shown();
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        for (final step in FittedMentionText.steps) {
          final double size =
              largest * step < smallest ? smallest : largest * step;
          final painter = TextPainter(
            text: TextSpan(
                text: shown, style: widget.style.copyWith(fontSize: size)),
            textAlign: widget.textAlign ?? TextAlign.start,
            textDirection: direction,
            textScaler: scaler,
          )..layout(maxWidth: c.maxWidth);
          final fits = painter.height <= c.maxHeight;
          painter.dispose();
          if (fits) {
            chosen = size;
            break;
          }
        }
      }
      final int lines = c.maxHeight.isFinite
          ? (c.maxHeight / (chosen * 1.25)).floor().clamp(1, 1000)
          : 3;
      return Align(
        alignment: widget.alignment,
        child: MentionText(
          widget.text,
          resolver: _resolver,
          style: widget.style.copyWith(fontSize: chosen),
          textAlign: widget.textAlign,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
        ),
      );
    });
  }
}
