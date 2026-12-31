import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import '../l10n/l10n_ext.dart';
import '../router.dart' show appNavigatorKey;
import '../router_helpers.dart';
import '../widgets/messages/chat_tabs.dart' show openedChatLinks;
import '../widgets/messages/group_words.dart' show groupContact;
import 'post_links.dart';
import 'compose_link.dart';
import '../screens/compose_from_link_page.dart';
import '../screens/add_sticker_pack_page.dart';

/// Inbound deep links on Windows — the Dart half.
///
/// The native half is `windows/runner/deep_link.{h,cpp}`: Windows activates the
/// app with a URL (`windows.appUriHandler` for `https://publicos.dev/…`,
/// `windows.protocol` for `publicos://…`), and a *second* launch forwards its
/// URL to the running instance instead of starting a second process.
///
/// **Channel name is `com.publicos/deeplink` on purpose** — the same name and
/// the same two method names publicos_client already uses on Android
/// (`getInitialLink` pull on cold start, `onDeepLink` push on warm start). One
/// contract across platforms, so the mobile wiring reads as the twin of this.
///
/// Parsing lives in Core ([parse]); only DISPATCH is here, because where a link
/// lands is per-app: the client pushes a GoRouter route, desktop swaps a pane
/// through the [AppNav] shim.
abstract final class DeepLinks {
  static const MethodChannel _channel = MethodChannel('com.publicos/deeplink');

  /// A link that arrived before anything could act on it.
  ///
  /// Load-bearing: Windows can activate us at a moment when the shell does not
  /// exist yet — cold start (Flutter boots long before `AppShell` mounts) or
  /// while the account picker is up and nobody is signed in. [AppNav]'s
  /// callbacks are null then and a dispatch is a silent no-op, so the URL would
  /// simply evaporate. Held here instead and replayed by [flushPending].
  static String? _pending;

  static bool _started = false;

  /// Wire up the channel and consume the cold-start URL. Call once from
  /// `main()`, before `runApp`.
  static Future<void> start() async {
    if (_started) return;
    _started = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink') {
        final url = call.arguments;
        if (url is String && url.isNotEmpty) {
          handle(url);
        }
      }
      return null;
    });

    // Cold start: the runner stashed the activation URL before building the
    // engine. Pull rather than wait for a push — the native side has it before
    // Dart exists, so there is nobody to push to yet.
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.isNotEmpty) {
        _pending = initial;
      }
    } on MissingPluginException {
      // Non-Windows, or a runner without the channel. Not an error.
    } catch (e) {
      Log.w('DeepLinks', 'getInitialLink failed: $e');
    }
  }

  /// Replay whatever arrived too early. Called by `AppShell` right after it
  /// registers its [AppNav] callbacks — that is the first instant a dispatch
  /// can actually land somewhere.
  static void flushPending() {
    final url = _pending;
    if (url == null) return;
    _pending = null;
    handle(url);
  }

  /// Tell the user a link did not resolve.
  ///
  /// A deep link that fails silently is indistinguishable from one that never
  /// arrived — the app just sits on a profile and the person assumes nothing
  /// happened. Every dead end below therefore reports.
  ///
  /// Reuses the strings the client's own browser already shows for the same
  /// failures, in both languages — a parallel set of "not found" copy would
  /// drift from it the first time either was reworded.
  /// [pick] receives the context so the string is resolved at show time —
  /// these are localized, and the caller has no context of its own.
  static void _report(String Function(BuildContext) pick) {
    final context = appNavigatorKey.currentContext;
    if (context == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(SnackBar(content: Text(pick(context))));
  }

  /// Route [url], or stash it if the shell is not ready.
  static void handle(String url) {
    final chat = ChatLink.find(url);
    if (chat != null) {
      if (AppNav.onOpenChat == null) {
        _pending = url;
        return;
      }
      _openChat(chat);
      return;
    }
    final link = parse(url);
    if (link == null) {
      // Two different situations, and conflating them would be wrong.
      //
      // Addressed to us but malformed (`/publicosAddress/notanaddress`) is a
      // BROKEN LINK and the user should hear about it. A publicos.dev path we
      // deliberately do not claim (the marketing site) is not an
      // error at all and must stay silent.
      if (isAddressedToPublicOs(url)) {
        Log.w('DeepLinks', 'malformed PublicOS link: $url');
        _report((c) => c.l10n.browserContactNotFound);
      } else {
        Log.d('DeepLinks', 'ignoring non-PublicOS link: $url');
      }
      return;
    }
    if (AppNav.onOpenContact == null) {
      Log.d('DeepLinks', 'shell not ready, holding $url');
      _pending = url;
      return;
    }
    _dispatch(link);
  }

  /// A chat room's link goes in; a group's opens the chat for its people, and
  /// its door for others.
  static Future<void> _openChat(ChatLink link) async {
    openedChatLinks[link.chat] = link;
    Map<String, dynamic>? look;
    try {
      if (link.room) {
        look = (await PublicOSRooms.add(RoomAddress(link.chat, link.owner))).lookMap;
      } else {
        look = (await PublicOSGroups.get(link.chat))?.look;
      }
    } catch (e) {
      Log.w('DeepLinks', 'the chat of a link could not be opened: $e');
      if (link.room) return _report((c) => c.l10n.roomNotReached);
    }
    final context = appNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    AppNav.onOpenChat?.call(
        groupContact(link.chat, look, unnamed: link.room ? context.l10n.roomUnnamed : context.l10n.groupUnnamed), link.chat);
  }

  /// Opens [url] here when it is a chat's link. False: not one.
  static bool opensChat(String url) {
    if (ChatLink.find(url) == null) return false;
    handle(url);
    return true;
  }

  static Future<void> _dispatch(DeepLink link) async {
    final context = appNavigatorKey.currentContext;
    if (context == null) {
      Log.w('DeepLinks', 'no navigator context; holding ${link.identifier}');
      return;
    }

    // A shared post, in either shape (`/post?url=`, or a tab link carrying
    // `?post=`), opens the post, never the tab.
    if (link.post != null) {
      if (!await openSharedPost(link)) {
        _report((c) => c.l10n.notificationsScreenPostUnavailable);
      }
      return;
    }

    switch (link.kind) {
      case DeepLinkKind.post:
        return; // always carries a post: handled above

      case DeepLinkKind.compose:
        await _openCompose(link);
        return;

      case DeepLinkKind.addStickers:
        // A sticker pack, shown in a dialog over whatever is open.
        await showDialog<void>(
          context: context,
          builder: (_) => Dialog(
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
              width: 460,
              height: 620,
              child: AddStickerPackPage(url: link.identifier),
            ),
          ),
        );
        return;

      case DeepLinkKind.inboxId:
      case DeepLinkKind.conversationTopic:
        // Nothing opens by inbox id or by conversation topic.
        Log.d('DeepLinks', 'ignoring ${link.kind.name} link');
        return;

      case DeepLinkKind.publicosAddress:
        await _dispatchAddress(context, link);
        return;
    }
  }

  /// A compose link: the new-post screen, filled in, as a flow page in the
  /// Feeds pane's reading column (the Feeds button's door). Nothing posts
  /// until the user presses Post.
  static Future<void> _openCompose(DeepLink link) async {
    if (AppNav.onOpenFlow == null) {
      AppNav.onShowFeeds?.call();
      for (var i = 0; i < 30 && AppNav.onOpenFlow == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    }
    final open = AppNav.onOpenFlow;
    if (open == null) {
      Log.w('DeepLinks', 'compose link: Feeds not mounted');
      return;
    }
    Log.d('DeepLinks', 'compose link: ${link.query.keys.join(',')}');
    open(ComposeFromLinkPage(prefill: ComposePrefill.fromQuery(link.query)));
  }

  /// The parameters the link being opened carries for the website its tab
  /// or app shows (`…/app/<name>?table=1234`). Held here between the dispatch
  /// and the Browser's landing, which takes them with [takeLinkParams]: the
  /// Browser is mounted several widgets away, by the shell.
  static Map<String, String> _linkParams = const {};

  /// The waiting link parameters, handed over once.
  static Map<String, String> takeLinkParams() {
    final params = _linkParams;
    _linkParams = const {};
    return params;
  }

  /// The text a `chat` link carries for the chat's box (`?message=`), and the
  /// inbox it is for. Parked like [_linkParams]; the Browser takes it once,
  /// when it lands on that inbox's chat, with [takeMessageDraft].
  static String? _messageDraft;
  static String? _messageInbox;

  /// The waiting message for the chat at [inboxId], handed over once. Null
  /// when there is none, or it was meant for another inbox.
  static String? takeMessageDraft(String? inboxId) {
    final draft = _messageDraft;
    if (draft == null ||
        inboxId == null ||
        _messageInbox?.toLowerCase() != inboxId.toLowerCase()) {
      return null;
    }
    _messageDraft = null;
    _messageInbox = null;
    return draft;
  }

  static Future<void> _dispatchAddress(context, DeepLink link) async {
    final address = EthereumAddress.fromHex(link.identifier);
    // Set for every link, so a link without any clears what an earlier one
    // left when its tab was not found.
    _linkParams = link.params;
    _messageDraft = null;
    _messageInbox = null;

    switch (link.type) {
      // `/chat[/:label]`: the one chat with the account (a label names
      // nothing any more).
      case DeepLinkTarget.chat:
        final inboxId = link.identifier.toLowerCase();
        final message = link.message;
        if (message != null && message.isNotEmpty) {
          _messageDraft = message;
          _messageInbox = inboxId;
        }
        await AppNav.toChat(context, link.identifier, inboxId);
        return;

      // `/app/:name` — the URL carries only the app's NAME, never the
      // AppBookmark, and `AppNav.toApp` refuses a null one. So resolve it from
      // the registry first, the way the client's browser does.
      case DeepLinkTarget.app:
        final name = link.key;
        if (name == null || name.isEmpty) break;
        final apps = await PublicOSAppRegistry.getAllAccountApps(address);
        AppBookmark? match;
        for (final app in apps ?? const <AppBookmark>[]) {
          if (app.appName == name) {
            match = app;
            break;
          }
        }
        if (match == null) {
          Log.w('DeepLinks', 'no app "$name" on ${link.identifier}');
          _report((c) => c.l10n.browserAppNotFound);
          break;
        }
        await AppNav.toApp(context, link.identifier, appName: name, app: match);
        return;

      // `/tab/:key` — a custom tab, feed or web. The key is the ROUTER
      // RECORD'S key, and the Browser matches on it across both kinds.
      //
      // No existence check here on purpose: the records arrive with the
      // Contact, so the Browser already has the full list and matches against
      // it. Pre-checking would mean a second fetch to answer a question the
      // landing code answers anyway — and an unmatched key is not an error,
      // it lands on the profile (the record may have expired or been deleted
      // since the link was shared).
      case DeepLinkTarget.tab:
        final tabKey = link.key;
        if (tabKey == null || tabKey.isEmpty) break;
        await AppNav.toTab(context, link.identifier, tabKey);
        return;

      // profile / settings / management / unknown-or-absent type: the profile
      // is the correct landing for all of them today. Desktop reaches settings
      // and management through the Browser's own tab strip, not a route.
      case DeepLinkTarget.profile:
      case DeepLinkTarget.settings:
      case DeepLinkTarget.management:
      // a chat's link never gets here: [handle] opened it
      case DeepLinkTarget.room:
      case DeepLinkTarget.group:
      case null:
        break;
    }

    await AppNav.toProfile(context, link.identifier);
  }
}
