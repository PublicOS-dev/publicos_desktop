import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:zero_cached_image/zero_cached_image.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:publicos_desktop/utils/favicon_utils.dart';
import 'package:publicos_desktop/widgets/discover_contact_row.dart';
import 'package:publicos_desktop/widgets/feeds/go_to_feed.dart';
import 'package:publicos_desktop/widgets/feeds/post_card.dart' show PostLayoutMode;
import 'package:publicos_desktop/widgets/messages/chat_post_card.dart';
import 'package:publicos_desktop/utils/post_links.dart';
import 'package:publicos_desktop/utils/deep_links.dart';
import 'package:publicos_core/publicos_core.dart';

/// Metadata extracted from a URL's Open Graph tags
class LinkPreviewData {
  final String url;
  final String? title;
  final String? description;
  final String? imageUrl;
  final String? siteName;
  final String? favicon;

  const LinkPreviewData({
    required this.url,
    this.title,
    this.description,
    this.imageUrl,
    this.siteName,
    this.favicon,
  });

  bool get hasContent => title != null || description != null || imageUrl != null;
}

/// Utility class for fetching and parsing Open Graph metadata
class LinkPreviewUtils {
  static final Map<String, LinkPreviewData> _cache = {};
  static final Map<String, DateTime> _cacheTimestamps = {};
  static const Duration _cacheExpiry = Duration(hours: 1);
  static const Duration _fetchTimeout = Duration(seconds: 10);

  /// URL regex pattern - matches http/https URLs
  static final RegExp urlRegex = RegExp(
    r'https?:\/\/(www\.)?[-a-zA-Z0-9@:%._\+~#=]{1,256}\.[a-zA-Z0-9()]{1,6}\b([-a-zA-Z0-9()@:%_\+.~#?&//=]*)',
    caseSensitive: false,
  );

  /// Extract first URL from text
  static String? extractFirstUrl(String text) {
    final match = urlRegex.firstMatch(text);
    return match?.group(0);
  }

  /// Extract all URLs from text
  static List<String> extractAllUrls(String text) {
    return urlRegex.allMatches(text).map((m) => m.group(0)!).toList();
  }

  /// Fetch Open Graph metadata for a URL
  static Future<LinkPreviewData> fetchPreview(String url) async {
    // Check cache first
    if (_cache.containsKey(url) && _cacheTimestamps.containsKey(url)) {
      final cachedTime = _cacheTimestamps[url]!;
      if (DateTime.now().difference(cachedTime) < _cacheExpiry) {
        return _cache[url]!;
      }
    }

    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'User-Agent': 'Mozilla/5.0 (compatible; PublicOS/1.0; +https://publicos.app)',
          'Accept': 'text/html,application/xhtml+xml',
        },
      ).timeout(_fetchTimeout);

      if (response.statusCode != 200) {
        return LinkPreviewData(url: url);
      }

      final html = response.body;
      final preview = _parseHtml(html, url);

      // Cache the result
      _cache[url] = preview;
      _cacheTimestamps[url] = DateTime.now();

      return preview;
    } catch (e) {
      // Return basic data if fetch fails, check cache for stale data
      if (_cache.containsKey(url)) {
        return _cache[url]!;
      }
      return LinkPreviewData(url: url);
    }
  }

  /// Parse HTML and extract Open Graph metadata
  static LinkPreviewData _parseHtml(String html, String url) {
    // Extract OG tags first (preferred)
    String? ogTitle = _extractMetaContent(html, 'property=["\']og:title["\']');
    String? ogDescription = _extractMetaContent(html, 'property=["\']og:description["\']');
    String? ogImage = _extractMetaContent(html, 'property=["\']og:image["\']');
    String? ogSiteName = _extractMetaContent(html, 'property=["\']og:site_name["\']');

    // Fallback to Twitter Card tags
    ogTitle ??= _extractMetaContent(html, 'name=["\']twitter:title["\']');
    ogDescription ??= _extractMetaContent(html, 'name=["\']twitter:description["\']');
    ogImage ??= _extractMetaContent(html, 'name=["\']twitter:image["\']');

    // Fallback to standard meta tags
    ogDescription ??= _extractMetaContent(html, 'name=["\']description["\']');

    // Fallback to <title> tag
    ogTitle ??= _extractTitle(html);

    // Get favicon
    final favicon = FaviconUtils.getFaviconUrl(url);

    // Extract site name from URL if not provided
    ogSiteName ??= _extractDomain(url);

    // Make image URL absolute if relative
    if (ogImage != null && !ogImage.startsWith('http')) {
      final uri = Uri.parse(url);
      if (ogImage.startsWith('//')) {
        ogImage = '${uri.scheme}:$ogImage';
      } else if (ogImage.startsWith('/')) {
        ogImage = '${uri.scheme}://${uri.host}$ogImage';
      } else {
        ogImage = '${uri.scheme}://${uri.host}/$ogImage';
      }
    }

    return LinkPreviewData(
      url: url,
      title: _cleanText(ogTitle),
      description: _cleanText(ogDescription),
      imageUrl: ogImage,
      siteName: _cleanText(ogSiteName),
      favicon: favicon,
    );
  }

  /// Extract meta tag content using pattern for the attribute
  static String? _extractMetaContent(String html, String attributePattern) {
    // Try content after the property/name attribute
    final regex1 = RegExp(
      '<meta[^>]+$attributePattern[^>]+content=["\']([^"\']+)["\']',
      caseSensitive: false,
    );
    var match = regex1.firstMatch(html);
    if (match != null) return match.group(1);

    // Try content before the property/name attribute
    final regex2 = RegExp(
      '<meta[^>]+content=["\']([^"\']+)["\'][^>]+$attributePattern',
      caseSensitive: false,
    );
    match = regex2.firstMatch(html);
    if (match != null) return match.group(1);

    return null;
  }

  /// Extract <title> tag content
  static String? _extractTitle(String html) {
    final regex = RegExp(r'<title[^>]*>([^<]+)</title>', caseSensitive: false);
    final match = regex.firstMatch(html);
    return match?.group(1)?.trim();
  }

  /// Extract domain from URL
  static String? _extractDomain(String url) {
    try {
      final uri = Uri.parse(url);
      var host = uri.host;
      // Remove www. prefix
      if (host.startsWith('www.')) {
        host = host.substring(4);
      }
      return host;
    } catch (e) {
      return null;
    }
  }

  /// Clean text - decode HTML entities and trim
  static String? _cleanText(String? text) {
    if (text == null || text.isEmpty) return null;

    // Decode common HTML entities
    text = text
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&#34;', '"')
        .replaceAll('&#x22;', '"');

    // Handle numeric entities
    text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      try {
        return String.fromCharCode(int.parse(match.group(1)!));
      } catch (e) {
        return '';
      }
    });

    // Handle hex entities
    text = text.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (match) {
      try {
        return String.fromCharCode(int.parse(match.group(1)!, radix: 16));
      } catch (e) {
        return '';
      }
    });

    return text.trim();
  }

  /// Clear cache
  static void clearCache() {
    _cache.clear();
    _cacheTimestamps.clear();
  }
}

/// Widget that displays a link preview card
class LinkPreviewWidget extends StatefulWidget {
  final String url;
  final Color? accentColor;

  /// The card's corners. The message passes the bubble's own top corners for
  /// our card (it sits on top) and its bottom corners for a web preview (it
  /// sits under the link), so card and bubble read as one object.
  final BorderRadius borderRadius;

  /// Told whether a card is on screen (true) or nothing is (still loading
  /// with no placeholder, or nothing to show): the message rounds its text
  /// part as a whole bubble until a card joins it.
  final ValueChanged<bool>? onShown;

  const LinkPreviewWidget({
    super.key,
    required this.url,
    this.accentColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.onShown,
  });

  /// True when [url] draws one of our cards. The message puts our card above
  /// the link, like a picture over its caption; a web preview stays below.
  static bool isOwnCard(String url) =>
      _LinkPreviewWidgetState._postLinkOf(url) != null ||
      _LinkPreviewWidgetState._ownProfile.hasMatch(url);

  /// True when [url] is a link of ours that opens a post: the message shows
  /// "x shared a post:" over the card and hides the link.
  static bool isPostLink(String url) =>
      _LinkPreviewWidgetState._postLinkOf(url) != null;

  /// True when [url] is a bare profile link of ours (what the attach row's
  /// Contact option sends): the message shows "x shared a contact:" over the
  /// card and hides the link. A tab or app link keeps its link.
  static bool isContactLink(String url) => _bareProfile.hasMatch(url);

  static final RegExp _bareProfile = RegExp(
      r'^https://publicos\.dev/publicosAddress/0x[0-9a-fA-F]{40}/?$');

  @override
  State<LinkPreviewWidget> createState() => _LinkPreviewWidgetState();
}

class _LinkPreviewWidgetState extends State<LinkPreviewWidget> {
  Future<LinkPreviewData>? _previewFuture;

  @override
  void initState() {
    super.initState();
    _previewFuture = LinkPreviewUtils.fetchPreview(widget.url);
  }

  @override
  void didUpdateWidget(LinkPreviewWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _previewFuture = LinkPreviewUtils.fetchPreview(widget.url);
    }
  }

  Future<void> _openUrl() async {
    // A link of ours (profile, tab, app, post) opens in the app, the way an
    // inbound link does; anything else goes to the browser.
    if (isPublicOsLink(widget.url)) {
      DeepLinks.handle(widget.url);
      return;
    }
    final uri = Uri.parse(widget.url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// A profile, tab or app link of ours (`publicos.dev/publicosAddress/<account>…`):
  /// the account, else null.
  static final RegExp _ownProfile = RegExp(
      r'^https://publicos\.dev/publicosAddress/(0x[0-9a-fA-F]{40})(?:[/?#]|$)');

  /// Contacts read for a card, by account, so a scrolled chat does not read
  /// the chain again. Kept for the life of the app.
  static final Map<String, Future<Contact?>> _cardContacts = {};

  static Future<Contact?> _contactFor(String account) =>
      _cardContacts.putIfAbsent(account.toLowerCase(), () async {
        final address = EthereumAddress.fromHex(account);
        final saved = await PublicOSContacts.getContact(address);
        if (saved != null) return saved;
        try {
          return await PublicOSContacts.fetchContact(address);
        } catch (_) {
          _cardContacts.remove(account.toLowerCase());
          return null;
        }
      });

  /// A link of ours that opens a post (`/post?url=` or a tab link with
  /// `?post=`), else null. Checked before [_ownProfile], which a tab link
  /// with a post also matches.
  static DeepLink? _postLinkOf(String url) {
    final link = parse(url);
    return link?.post == null ? null : link;
  }

  /// Posts read for a card, with the reader's feed settings, keyed by the
  /// link, so a scrolled chat does not read the server again. A failed read
  /// is forgotten so the next build asks again.
  static final Map<String,
          Future<({Post post, PostLayoutMode layout, double title, double desc})?>>
      _cardPosts = {};

  static Future<({Post post, PostLayoutMode layout, double title, double desc})?>
      _postFor(String permalink, String? tabLink) =>
          _cardPosts.putIfAbsent('$permalink|${tabLink ?? ''}', () async {
            try {
              final post = await fetchPostFromUrl(permalink);
              if (post == null) throw StateError('no post');
              // Stamped as the list that shared it shows it: the account
              // and tab it was found on, and the feed's name.
              final title = await feedTitleFor(permalink, tabLink);
              final stamped = withFeedLink(post, tabLink)
                  .copyWith(feedTitle: title ?? post.feedTitle);
              final prefs = await readerPostSettings();
              return (
                post: stamped,
                layout: prefs.layout,
                title: prefs.title,
                desc: prefs.desc,
              );
            } catch (_) {
              _cardPosts.remove('$permalink|${tabLink ?? ''}');
              return null;
            }
          });

  /// The box shown while a post card loads, so the bubble does not jump.
  static const double _postCardHeight = ChatPostCard.textHeight;

  /// What was last told to [LinkPreviewWidget.onShown].
  bool? _shown;

  void _reportShown() {
    if (widget.onShown == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final shown = (context.size?.height ?? 0) > 0.5;
      if (shown == _shown) return;
      _shown = shown;
      widget.onShown!(shown);
    });
  }

  @override
  Widget build(BuildContext context) {
    _reportShown();
    // A card that arrives (or goes) after the first frame changes this
    // widget's size; that is when the message hears of it.
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _reportShown();
        return true;
      },
      child: SizeChangedLayoutNotifier(child: _buildCard(context)),
    );
  }

  Widget _buildCard(BuildContext context) {
    final postLink = _postLinkOf(widget.url);
    if (postLink != null) return _buildPostCard(postLink);
    final own = _ownProfile.firstMatch(widget.url);
    if (own != null) return _buildContactCard(own.group(1)!);
    return FutureBuilder<LinkPreviewData>(
      future: _previewFuture,
      builder: (context, snapshot) {
        // Loading, error, or no content - show nothing (URL is already clickable in message)
        // Only expand when we have actual content to display
        if (snapshot.connectionState == ConnectionState.waiting ||
            snapshot.hasError ||
            !snapshot.hasData ||
            !snapshot.data!.hasContent) {
          return const SizedBox.shrink();
        }

        final preview = snapshot.data!;
        return _buildPreviewCard(preview);
      },
    );
  }

  /// Our own profile link: the contacts list's row (banner, contact icon,
  /// name, the mini link icons), in a rounded frame. A tap opens the link the
  /// way any link of ours opens; the mini icons open their own links. Until
  /// the account is read, or when it cannot be, the web preview is shown.
  Widget _buildContactCard(String account) {
    return FutureBuilder<Contact?>(
      future: _contactFor(account),
      builder: (context, snapshot) {
        final contact = snapshot.data;
        if (contact == null) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox.shrink();
          }
          return FutureBuilder<LinkPreviewData>(
            future: _previewFuture,
            builder: (context, s) => s.hasData && s.data!.hasContent
                ? _buildPreviewCard(s.data!)
                : const SizedBox.shrink(),
          );
        }
        return ClipRRect(
            borderRadius: widget.borderRadius,
            child: DiscoverContactRow(
              contact: contact,
              onTap: _openUrl,
              iconSize: 44,
              // The phone's card, exactly: banner at 0.4 over the phone's page
              // colour. Desktop's own page is darker (0x030303) and would make
              // the same card read darker than on the phone.
              bannerOpacity: 0.4,
              bannerBackdrop: Theme.of(context).brightness == Brightness.dark
                  ? const Color.fromARGB(255, 22, 22, 22)
                  : const Color(0xFFF5F6F8),
            ),
        );
      },
    );
  }

  /// A post link of ours: the post as the chat's copy of the feed's card draws
  /// it (`ChatPostCard`, the reader's layout and text sizes) over the page
  /// colour. A tab link names the account and
  /// tab it was found on, so the header reads as it did in the list.
  Widget _buildPostCard(DeepLink link) {
    final tabLink =
        link.kind == DeepLinkKind.publicosAddress && link.key != null
            ? 'https://publicos.dev/publicosAddress/${link.identifier}/tab/${link.key}'
            : null;
    final backdrop = Theme.of(context).brightness == Brightness.dark
                ? const Color.fromARGB(255, 22, 22, 22)
                : const Color(0xFFF5F6F8);
    return FutureBuilder(
      future: _postFor(link.post!, tabLink),
      builder: (context, snapshot) {
        final read = snapshot.data;
        if (read == null) {
          // Waiting: the box, so the bubble does not jump. Failed: nothing,
          // the link stays.
          if (snapshot.connectionState != ConnectionState.waiting) {
            return const SizedBox.shrink();
          }
          return SizedBox(
            height: _postCardHeight,
            child: ClipRRect(
              borderRadius: widget.borderRadius,
              child: ColoredBox(color: backdrop),
            ),
          );
        }
        // The chat's copy of the feed's card: as tall as its header and
        // hero media (else ChatPostCard.textHeight), the rest scrolls inside.
        return ClipRRect(
          borderRadius: widget.borderRadius,
          child: ColoredBox(
            color: backdrop,
            child: ChatPostCard(
              post: read.post,
              theme: Theme.of(context),
              // Always wide in a chat, whatever the reader picked for feeds.
              layoutMode: PostLayoutMode.wide,
              titleTextSize: read.title,
              descriptionTextSize: read.desc,
              showFeedContext: tabLink != null,
            ),
          ),
        );
      },
    );
  }

  Widget _buildPreviewCard(LinkPreviewData preview) {
    return GestureDetector(
      onTap: _openUrl,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: widget.borderRadius,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image (if available)
            if (preview.imageUrl != null) _buildImage(preview.imageUrl!),

            // Content section
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Site info row (favicon + site name)
                  if (preview.siteName != null || preview.favicon != null)
                    _buildSiteInfo(preview),

                  // Title
                  if (preview.title != null) ...[
                    if (preview.siteName != null) const SizedBox(height: 6),
                    Text(
                      preview.title!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],

                  // Description
                  if (preview.description != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview.description!,
                      style: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 13,
                        height: 1.4,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImage(String imageUrl) {
    return _LinkPreviewImage(imageUrl: imageUrl);
  }

  Widget _buildSiteInfo(LinkPreviewData preview) {
    return Row(
      children: [
        // Favicon
        if (preview.favicon != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: ZeroCachedImage(
              imageUrl: preview.favicon!,
              width: 16,
              height: 16,
              fit: BoxFit.cover,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              errorWidget: (context, url, error) => Icon(
                Icons.language,
                size: 16,
                color: Colors.grey[500],
              ),
            ),
          ),
        if (preview.favicon != null && preview.siteName != null)
          const SizedBox(width: 6),
        // Site name
        if (preview.siteName != null)
          Expanded(
            child: Text(
              preview.siteName!,
              style: TextStyle(
                color: Colors.grey[500],
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  String _truncateUrl(String url) {
    // Remove protocol and www
    var display = url.replaceFirst(RegExp(r'^https?://'), '');
    display = display.replaceFirst(RegExp(r'^www\.'), '');
    if (display.length > 40) {
      display = '${display.substring(0, 40)}...';
    }
    return display;
  }
}

/// Stateful widget that handles image loading - only shows when loaded successfully
class _LinkPreviewImage extends StatefulWidget {
  final String imageUrl;

  const _LinkPreviewImage({required this.imageUrl});

  @override
  State<_LinkPreviewImage> createState() => _LinkPreviewImageState();
}

class _LinkPreviewImageState extends State<_LinkPreviewImage> {
  bool _imageLoaded = false;
  bool _hasError = false;
  ImageProvider? _imageProvider;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    try {
      final provider = ZeroCachedImageProvider(widget.imageUrl);
      // Pre-cache the image
      await precacheImage(provider, context, onError: (exception, stackTrace) {
        if (mounted) {
          setState(() {
            _hasError = true;
          });
        }
      });

      if (mounted && !_hasError) {
        setState(() {
          _imageProvider = provider;
          _imageLoaded = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Show nothing until image is loaded (or if error)
    if (!_imageLoaded || _hasError || _imageProvider == null) {
      return const SizedBox.shrink();
    }

    // Image loaded successfully - show it
    return Image(
      image: _imageProvider!,
      width: double.infinity,
      height: 160,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
    );
  }
}
