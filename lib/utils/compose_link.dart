/// The compose link: `https://publicos.dev/compose?…` opens the new-post
/// screen filled in, and never posts by itself (the user presses Post).
///
/// Fields (all optional, any order):
///  - `title`, `text`, `summary`, `link` (the post's outside link),
///    `tag` (repeat for several), `lang` (BCP-47)
///  - `hero` and `media`: https URLs of images or videos, repeat for
///    several; heroes are the banner slot, media the carousel under the text
///
/// Media named by URL is fetched when the screen opens and then uploaded to
/// the poster's own storage like a picked file, so the post never points at
/// the site that made the link.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:cross_file/cross_file.dart' show XFile;

import 'package:publicos_desktop/utils/media_picker.dart';

/// What a compose link carries. Built from the link's query by [fromQuery].
class ComposePrefill {
  final String title;
  final String text;
  final String summary;
  final String link;
  final String? language;
  final List<String> tags;
  final List<Uri> heroes;
  final List<Uri> media;

  const ComposePrefill({
    this.title = '',
    this.text = '',
    this.summary = '',
    this.link = '',
    this.language,
    this.tags = const [],
    this.heroes = const [],
    this.media = const [],
  });

  /// Caps so a link cannot make the app fetch without end. The standard
  /// allows 30 heroes and 30 media; a link may name fewer.
  static const int maxUrls = 10;
  static const int maxTags = 20;

  static ComposePrefill fromQuery(Map<String, List<String>> q) {
    String one(String k) => (q[k]?.isNotEmpty ?? false) ? q[k]!.first.trim() : '';
    List<Uri> urls(String k) => (q[k] ?? const <String>[])
        .map((s) => Uri.tryParse(s.trim()))
        .whereType<Uri>()
        .where((u) => u.scheme == 'https' && u.host.isNotEmpty)
        .take(maxUrls)
        .toList();
    final link = one('link');
    final linkUri = Uri.tryParse(link);
    final lang = one('lang');
    return ComposePrefill(
      title: one('title'),
      text: one('text'),
      summary: one('summary'),
      // The outside link: http(s) only, anything else is dropped.
      link: linkUri != null && (linkUri.scheme == 'https' || linkUri.scheme == 'http') ? link : '',
      language: lang.isEmpty ? null : lang,
      tags: (q['tag'] ?? const <String>[])
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .take(maxTags)
          .toList(),
      heroes: urls('hero'),
      media: urls('media'),
    );
  }

  bool get hasMedia => heroes.isNotEmpty || media.isNotEmpty;
}

/// Fetch one image or video named by a compose link, as if it had been
/// picked. Null when it is not https, not an image or video, over [maxMb],
/// or the fetch fails; the caller tells the user once.
Future<PickedMedia?> fetchLinkMedia(Uri url, {double maxMb = 100}) async {
  if (url.scheme != 'https') return null;
  final client = http.Client();
  try {
    final resp = await client
        .send(http.Request('GET', url)..headers['User-Agent'] = 'PublicOS-App/1.0')
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) return null;
    final mime = (resp.headers['content-type'] ?? '').split(';').first.trim().toLowerCase();
    final isVideo = mime.startsWith('video/');
    if (!isVideo && !mime.startsWith('image/')) return null;
    final cap = (maxMb * 1024 * 1024).round();
    if ((resp.contentLength ?? 0) > cap) return null;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in resp.stream.timeout(const Duration(seconds: 60))) {
      builder.add(chunk);
      if (builder.length > cap) return null;
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) return null;
    final last = url.pathSegments.isNotEmpty ? url.pathSegments.last : '';
    // Unique per URL: the composer keys a video's poster cache by file name.
    final base = last.isNotEmpty ? last : (isVideo ? 'video.mp4' : 'image');
    final name = 'link_${url.toString().hashCode.toRadixString(16)}_$base';
    return PickedMedia(
      file: XFile.fromData(bytes, name: name, mimeType: mime),
      bytes: bytes,
      filename: name,
      mimeType: mime,
      isVideo: isVideo,
    );
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}
