import 'package:zero_mentions/zero_mentions.dart' show mentionToken;

/// Default character budget of the "trim long posts" reading setting: a post
/// whose summary + body is longer shows this much on its card, and a bold
/// "Tap to read more". Stored as an int under `rss_feeds_trim_chars`.
const int kPostTrimMaxChars = 440;

/// The budget a stored `rss_feeds_trim_chars` means: never set (or unreadable)
/// = the default, `0` = off, else the reader's own length.
int postTrimFrom(String? stored) {
  final parsed = stored == null ? null : int.tryParse(stored);
  if (parsed == null) return kPostTrimMaxChars;
  return parsed > 0 ? parsed : 0;
}

/// What a card shows of a post's [summary] and [body] under [maxChars] for
/// both together, and whether anything was left out. The summary goes first;
/// the body gets what is left. Null or 0 = everything.
({String summary, String body, bool trimmed}) trimPostText({
  required String summary,
  required String body,
  required int? maxChars,
}) {
  final whole = (summary: summary, body: body, trimmed: false);
  if (maxChars == null || maxChars <= 0) return whole;
  if (summary.length + body.length <= maxChars) return whole;
  if (summary.length > maxChars) {
    final cut = _safeCut(summary, maxChars);
    // One web address longer than the budget: nothing to show but the whole.
    if (cut <= 0) return whole;
    return (
      summary: '${summary.substring(0, cut).trimRight()}…',
      body: '',
      trimmed: true,
    );
  }
  final cut = _safeCut(body, maxChars - summary.length);
  final keep = cut > 0 ? body.substring(0, cut).trimRight() : '';
  if (keep.isEmpty && summary.isEmpty) return whole;
  return (
    summary: summary,
    body: keep.isEmpty ? '' : '$keep…',
    trimmed: true,
  );
}

final RegExp _webAddress = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// Where to cut [text] at or before [cut]: never inside a `@[0xAddr]` mention
/// (half of one would show as raw hex), a web address (half of one is a link
/// to the wrong place) or an emoji's two halves; and between words when a
/// space is near.
int _safeCut(String text, int cut) {
  if (cut <= 0) return 0;
  if (cut >= text.length) return text.length;
  for (final pattern in [mentionToken, _webAddress]) {
    for (final m in pattern.allMatches(text)) {
      if (m.start >= cut) break;
      if (m.end > cut) return m.start;
    }
  }
  final space = text.lastIndexOf(RegExp(r'\s'), cut);
  if (space > 0 && cut - space <= 24) return space;
  final unit = text.codeUnitAt(cut);
  return unit >= 0xDC00 && unit <= 0xDFFF ? cut - 1 : cut;
}
