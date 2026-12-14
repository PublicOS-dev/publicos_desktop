import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:zero_cached_image/zero_cached_image.dart';

import 'package:publicos_desktop/widgets/feeds/channel_icon.dart';
import 'package:publicos_desktop/widgets/feeds/go_to_feed.dart' show verifiedFeedTab;
import 'package:publicos_desktop/widgets/feeds/mention_text.dart';
import 'package:publicos_desktop/widgets/feeds/post_card.dart'
    show PostLayoutMode;
import 'package:publicos_desktop/widgets/feeds/post_detail_page.dart';
import 'package:publicos_desktop/widgets/feeds/mature_hidden_stub.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/utils/mature_accounts.dart';
import 'package:publicos_desktop/widgets/phigital_bottom_sheet.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';

/// The originals behind `quote` pointers (PublicOS Feed v1 § Quotes and
/// reposts): read once per address from the original's own server, checked
/// against the pointer's hash by Core, and shared by every card that points
/// at the same post. A failed read is forgotten so the next card asks again.
class QuotedPosts {
  static final Map<String, Future<Post?>> _reads = {};

  static String _key(PostPointer p) => '${p.url}#${p.hash ?? ''}';

  /// How long one read of the original may take.
  static const _tryTimeout = Duration(seconds: 8);

  /// One read of the original; null on any failure, a timeout included.
  static Future<Post?> _try(PostPointer pointer) => PublicOSChannels
      .getQuotedPost(pointer)
      .timeout(_tryTimeout)
      .then((r) => r.success ? r.data : null)
      .catchError((_) => null);

  /// The original, or null when it is gone, gated, or not the post that was
  /// quoted. Every "no" reads the same to the reader: not available.
  /// One try with a timeout, then ONE retry; the card shows the same
  /// "not available" either way.
  static Future<Post?> read(PostPointer pointer) {
    final key = _key(pointer);
    return _reads[key] ??= () async {
      final post = await _try(pointer) ?? await _try(pointer);
      if (post == null) {
        _reads.remove(key);
        return null;
      }
      return _fresh[key] = await _stamp(post, pointer);
    }()
        .catchError((_) {
      _reads.remove(key);
      return null;
    });
  }

  /// The originals already read from their server in this run.
  static final Map<String, Post> _fresh = {};

  /// The original as a card shows it: first the copy kept on this device
  /// from an earlier run, if there is one, then the one read from its
  /// server ([read]). An original already read in this run comes alone.
  /// The kept copy says nothing of where it was found: that is checked
  /// with the fresh one.
  static Stream<Post?> watch(PostPointer pointer) async* {
    final ready = _fresh[_key(pointer)];
    if (ready != null) {
      yield ready;
      return;
    }
    final fresh = read(pointer);
    final kept = await PublicOSChannels.getCachedQuotedPost(pointer);
    if (kept != null) yield kept.copyWith(clearFeedFoundAt: true);
    yield await fresh;
  }

  /// The found-at the pointer's share link claims, checked the way an opened
  /// share link is: the profile's tab must still list the post's channel.
  /// It holds: the post carries the profile, the tab key and the tab's name.
  /// It does not, or the pointer is a bare address: the post carries none.
  static Future<Post> _stamp(Post post, PostPointer pointer) async {
    final at = pointer.foundAt;
    if (at == null) return post.copyWith(clearFeedFoundAt: true);
    final tab = await verifiedFeedTab(at.address, at.key, pointer.postUrl);
    if (tab == null) return post.copyWith(clearFeedFoundAt: true);
    final name = (tab.metadata['name'] as String?)?.trim();
    return post.copyWith(
      feedFoundAtAccountAddress: at.address,
      feedRecordKey: at.key,
      feedTitle: name == null || name.isEmpty ? null : name,
    );
  }

  static final Map<String, Future<Contact?>> _people = {};

  /// The account behind [address], from the saved contacts or the chain.
  static Future<Contact?> person(String address) =>
      _people[address] ??= () async {
        try {
          var c = await PublicOSContacts.searchContacts(address);
          if (c == null) {
            c = await PublicOSContacts.resolveByIdentifier(address);
            if (c != null) await PublicOSContacts.saveContact(c);
          }
          return c;
        } catch (_) {
          return null;
        }
      }();

  static String shortAddress(String a) =>
      a.length > 12 ? '${a.substring(0, 6)}…${a.substring(a.length - 4)}' : a;
}

/// A quoted post, drawn as a small post at the bottom of the post that quotes
/// it, in the place and width attachment media takes: its author, its hero
/// media shrunk to a square, the first lines of its text. A tap opens it.
/// When the original cannot be shown the same box carries one line instead.
class QuotedPostCard extends StatefulWidget {
  final PostPointer pointer;
  final double descriptionTextSize;
  final PostLayoutMode layoutMode;

  /// False where a tap must not leave the screen (the composer).
  final bool interactive;

  const QuotedPostCard({
    super.key,
    required this.pointer,
    this.descriptionTextSize = 14,
    this.layoutMode = PostLayoutMode.compact,
    this.interactive = true,
  });

  @override
  State<QuotedPostCard> createState() => _QuotedPostCardState();
}

class _QuotedPostCardState extends State<QuotedPostCard> {
  static const double _avatar = 22;
  static const double _thumb = 56;

  late Stream<Post?> _post = QuotedPosts.watch(widget.pointer);

  @override
  void didUpdateWidget(QuotedPostCard old) {
    super.didUpdateWidget(old);
    if (old.pointer.url != widget.pointer.url ||
        old.pointer.hash != widget.pointer.hash) {
      _post = QuotedPosts.watch(widget.pointer);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return StreamBuilder<Post?>(
      stream: _post,
      builder: (context, snap) {
        final post = snap.data;
        final waiting =
            post == null && snap.connectionState != ConnectionState.done;
        final Widget child;
        if (waiting) {
          child = SizedBox(
            height: _avatar + 8 + _thumb,
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 1.6, color: tokens.textDim),
              ),
            ),
          );
        } else if (post == null) {
          child = Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              context.l10n.quoteNotAvailable,
              style: TextStyle(
                color: tokens.textDim,
                fontSize: widget.descriptionTextSize,
                fontStyle: FontStyle.italic,
              ),
            ),
          );
        } else {
          // A quote of a mature account's post shows the stub until the
          // viewer accepts that account; nothing while the account is being
          // looked up (utils/mature_accounts.dart).
          final author = post.postAuthorAddress;
          child = author == null || author.isEmpty
              ? _body(context, post, tokens)
              : FutureBuilder<Contact?>(
                  future: QuotedPosts.person(author),
                  builder: (context, who) {
                    if (who.connectionState != ConnectionState.done) {
                      return const SizedBox(height: _avatar);
                    }
                    return ListenableBuilder(
                      listenable: matureVisibility,
                      builder: (context, _) => matureHidden(who.data)
                          ? MatureHiddenStub(
                              contact: who.data!,
                              padding: EdgeInsets.zero,
                            )
                          : _body(context, post, tokens),
                    );
                  },
                );
        }
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: post == null || !widget.interactive
                ? null
                : () => Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => PostDetailPage(
                          post: post,
                          descriptionTextSize: widget.descriptionTextSize,
                          layoutMode: widget.layoutMode,
                        ),
                      ),
                    ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tokens.borderMedium, width: 1),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, Post post, GlassTokens tokens) {
    final hero = post.heroMedia.isEmpty ? null : post.heroMedia.first;
    // The square: the first hero item, else the first attached picture.
    final attached = post.carouselImages;
    final still = hero == null
        ? (attached.isEmpty ? null : attached.first)
        : (hero.thumbnailUrl ??
            (hero.mimeType.startsWith('video') ? null : hero.url));
    final isVideo = hero != null && hero.mimeType.startsWith('video');
    final more = (hero != null ? post.heroMedia.length : attached.length) - 1;
    final hasSquare = hero != null || still != null;
    final title = post.title.trim();
    final text = (post.contentText ?? post.summary ?? '').trim();
    final size = widget.descriptionTextSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _QuotedAuthor(post: post, avatar: _avatar),
        if (hasSquare || title.isNotEmpty || text.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasSquare) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: _thumb,
                    height: _thumb,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: tokens.surfaceElevated),
                        if (still != null)
                          ZeroCachedImage(
                            imageUrl: still,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => const SizedBox.shrink(),
                            errorWidget: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        if (isVideo)
                          Center(
                            child: Icon(Icons.play_arrow_rounded,
                                size: 26, color: tokens.starkWhite),
                          ),
                        if (more > 0)
                          Align(
                            alignment: Alignment.bottomRight,
                            child: Container(
                              margin: const EdgeInsets.all(3),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '+$more',
                                textScaler: TextScaler.noScaling,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (title.isNotEmpty)
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.starkWhite,
                          fontSize: size,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                    if (text.isNotEmpty)
                      MentionText(
                        text,
                        maxLines: title.isEmpty ? 4 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.starkWhite.withValues(alpha: 0.86),
                          fontSize: size - 1,
                          height: 1.3,
                        ),
                      ),
                    // A quote of a quote: the inner one is a line, never a
                    // second card (spec § Quotes and reposts, one level).
                    if (post.quote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          context.l10n.quoteInnerTapToSee,
                          style: TextStyle(
                              color: tokens.textDim, fontSize: size - 2),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The small author line of a quoted post: icon and name.
class _QuotedAuthor extends StatelessWidget {
  final Post post;
  final double avatar;
  const _QuotedAuthor({required this.post, required this.avatar});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final address = post.postAuthorAddress;
    final style = TextStyle(
      color: tokens.starkWhite,
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1.2,
    );
    if (address == null || address.isEmpty) {
      final name = post.authorName?.trim();
      return Text(name == null || name.isEmpty ? '—' : name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    return FutureBuilder<Contact?>(
      future: QuotedPosts.person(address),
      builder: (context, snap) {
        final c = snap.data;
        final name = (c != null && c.displayName.isNotEmpty)
            ? c.displayName
            : QuotedPosts.shortAddress(address);
        return Row(
          children: [
            c != null
                ? GlassContactIcon(contact: c, size: avatar)
                : GlassContactIcon(address: address, size: avatar),
            const SizedBox(width: 6),
            Expanded(
              child: Text(name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
          ],
        );
      },
    );
  }
}

/// "[mini icon] name reposted": the row above a reposted post. It has no
/// menu of its own; a tap opens the reposter's profile.
class RepostLine extends StatelessWidget {
  final String? address;
  final Contact? contact;
  final String fallbackName;
  final VoidCallback? onTap;

  const RepostLine({
    super.key,
    required this.address,
    required this.contact,
    required this.fallbackName,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final c = contact;
    final name = (c != null && c.displayName.isNotEmpty)
        ? c.displayName
        : fallbackName;
    final a = address;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.repeat_rounded, size: 15, color: tokens.textDim),
          const SizedBox(width: 6),
          if (c != null)
            GlassContactIcon(contact: c, size: 18)
          else if (a != null && a.isNotEmpty)
            GlassContactIcon(address: a, size: 18),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              context.l10n.postCardReposted(name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tokens.textDim,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Repost [name]'s post to which feed?": the reader's own feeds, one tap
/// reposts to the picked one. Returns true when the repost landed.
Future<bool> showRepostSheet(
  BuildContext context, {
  required Post post,
  required String authorName,
}) async {
  final pointer = PostPointer.of(post);
  if (pointer == null) return false;
  final done = await showPhigitalBottomSheet<bool>(
    context: context,
    // The body paints its own glass (styling guide, bottom sheet pattern B).
    wrapInChrome: false,
    builder: (_, __) => _RepostSheet(pointer: pointer, authorName: authorName),
  );
  return done ?? false;
}

class _RepostSheet extends StatefulWidget {
  final PostPointer pointer;
  final String authorName;
  const _RepostSheet({required this.pointer, required this.authorName});

  @override
  State<_RepostSheet> createState() => _RepostSheetState();
}

class _RepostSheetState extends State<_RepostSheet> {
  List<Channel>? _channels;
  bool? _allowed;
  int? _sendingTo;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final check = PublicOSChannels.quoteCheck(widget.pointer, 'repost');
    final mine = PublicOSChannels.getChannelsFromAllServers();
    final allowed = await check;
    final r = await mine;
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _channels = r.data?.channels ?? const [];
    });
  }

  Future<void> _repost(Channel c) async {
    if (_sendingTo != null) return;
    setState(() {
      _sendingTo = c.id;
      _error = null;
    });
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      final r = await PublicOSChannels.createPost(
        slug: c.slug,
        ownerAddress: c.ownerAddress,
        serverAddress: c.serverAddress,
        quote: widget.pointer,
      );
      if (!mounted) return;
      if (r.success) {
        messenger.showSnackBar(
            SnackBar(content: Text(l10n.repostDone(c.name))));
        nav.pop(true);
        return;
      }
      setState(() {
        _sendingTo = null;
        _error = r.error?['message'] as String? ?? l10n.repostNotAllowed;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sendingTo = null;
        _error = localizedError(l10n, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final channels = _channels;
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceDeep,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: tokens.borderSubtle, width: 1),
      ),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 12),
              decoration: BoxDecoration(
                color: tokens.borderMedium,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tokens.glassFill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tokens.borderSubtle, width: 1),
                ),
                child: Icon(Icons.repeat_rounded,
                    size: 20, color: tokens.starkWhite),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.repostSheetTitle(widget.authorName),
                  style: TextStyle(
                    color: tokens.starkWhite,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, color: tokens.textDim),
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (channels == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: tokens.textDim),
                ),
              ),
            )
          else if (_allowed == false)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(l10n.repostNotAllowed,
                  style: TextStyle(color: tokens.textDim, fontSize: 14)),
            )
          else if (channels.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(l10n.repostNoFeeds,
                  style: TextStyle(color: tokens.textDim, fontSize: 14)),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: channels.length,
                itemBuilder: (context, i) {
                  final c = channels[i];
                  final busy = _sendingTo == c.id;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _sendingTo == null ? () => _repost(c) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 8, horizontal: 4),
                      child: Row(
                        children: [
                          ChannelIcon(channel: c, size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tokens.starkWhite,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (busy)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: tokens.textDim),
                            )
                          else
                            Icon(Icons.repeat_rounded,
                                size: 20, color: tokens.textDim),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!,
                style: TextStyle(color: tokens.softDanger, fontSize: 13)),
          ],
        ],
      ),
    );
  }
}
