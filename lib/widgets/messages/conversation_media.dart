import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/router.dart';
import 'package:publicos_desktop/utils/media_mime.dart';
import 'package:publicos_desktop/widgets/media_overlay.dart';
import 'package:publicos_desktop/screens/chat_screen.dart';

/// The pictures and clips of one conversation, and the one way into the
/// focused screen that walks them: a tap on a picture in the chat and a tap
/// on a tile of the chat settings' Media tab both land here.

/// One picture or clip, by name only. The bytes are read when its page is
/// looked at ([load]): from the message itself when they came inline, else
/// from the attachment cache.
class ConversationMediaEntry {
  /// The message's id as the bubbles spell it (network id, else row id).
  final String messageId;

  /// The network id alone: what a bookmark is kept under. Null = a message
  /// that has none yet, which cannot be bookmarked.
  final String? networkId;

  /// What tells this file apart inside its message: its filename, or its
  /// digest when it is one of a gallery. The hero tags are built from it.
  final String heroKey;
  final String filename;
  final bool isVideo;
  final DateTime timestamp;
  final String senderId;
  final String? caption;
  final Uint8List? inlineBytes;
  final String? digest;

  const ConversationMediaEntry({
    required this.messageId,
    required this.networkId,
    required this.heroKey,
    required this.filename,
    required this.isVideo,
    required this.timestamp,
    required this.senderId,
    this.caption,
    this.inlineBytes,
    this.digest,
  });

  Future<Uint8List?> load() async {
    if (inlineBytes != null) return inlineBytes;
    final d = digest;
    if (d == null) return null;
    final cached = await PublicOSAttachmentCache.getCachedAttachment(d);
    return (cached == null || cached.data.isEmpty) ? null : cached.data;
  }
}

String? _caption(String? s) => (s == null || s.trim().isEmpty) ? null : s;

/// Every image and video of the conversation that is on this device, oldest
/// first. A remote file counts only when it is already in the attachment
/// cache (asked by name, no bytes read). Stickers and documents are not media.
Future<List<ConversationMediaEntry>> loadConversationMedia(String topic) async {
  final messages =
      await PublicOSConversations.getLocalMessagesByTopic(topic, null, false);
  final out = <ConversationMediaEntry>[];
  // Remote files wait for one cache question at the end.
  final remote = <ConversationMediaEntry>[];

  for (final msg in messages) {
    final value = msg.content.value;
    final msgId = (msg.idXmtp ?? msg.id).toString();
    final sender = msg.senderInboxId ?? msg.senderAddress;

    void addRemote(RemoteAttachmentContent rc, {required bool inGallery, String? caption}) {
      final isImage = isImageFilename(rc.filename);
      final isVideo = isVideoFilename(rc.filename);
      if (!isImage && !isVideo) return;
      remote.add(ConversationMediaEntry(
        messageId: msgId,
        networkId: msg.idXmtp,
        heroKey: inGallery ? rc.contentDigest : rc.filename,
        filename: rc.filename,
        isVideo: isVideo && !isImage,
        timestamp: msg.timestamp,
        senderId: sender,
        caption: _caption(caption ?? rc.description),
        digest: rc.contentDigest,
      ));
    }

    if (msg.content.type == MessageType.attachment) {
      AttachmentContent? ac;
      if (value is AttachmentContent) {
        ac = value;
      } else if (value is Map<String, dynamic>) {
        try {
          ac = AttachmentContent.fromJson(value);
        } catch (_) {}
      }
      if (ac == null || ac.data.isEmpty || ac.isSticker) continue;
      final isImage = isImageMime(ac.mimeType) || isImageFilename(ac.filename);
      final isVideo = isVideoMime(ac.mimeType) || isVideoFilename(ac.filename);
      if (!isImage && !isVideo) continue;
      out.add(ConversationMediaEntry(
        messageId: msgId,
        networkId: msg.idXmtp,
        heroKey: ac.filename,
        filename: ac.filename,
        isVideo: isVideo && !isImage,
        timestamp: msg.timestamp,
        senderId: sender,
        caption: _caption(ac.description),
        inlineBytes: ac.data,
      ));
    } else if (msg.content.type == MessageType.remoteAttachment) {
      RemoteAttachmentContent? rc;
      if (value is RemoteAttachmentContent) {
        rc = value;
      } else if (value is Map<String, dynamic>) {
        try {
          rc = RemoteAttachmentContent.fromJson(value);
        } catch (_) {}
      }
      if (rc != null) addRemote(rc, inGallery: false);
    } else if (msg.content.type == MessageType.multiRemoteAttachment &&
        value is MultiRemoteAttachmentContent) {
      for (final rc in value.attachments) {
        addRemote(rc, inGallery: true, caption: value.description);
      }
    }
  }

  if (remote.isNotEmpty) {
    final have = await PublicOSAttachmentCache.cachedDigests(
        remote.map((e) => e.digest!));
    out.addAll(remote.where((e) => have.contains(e.digest)));
  }
  // Stable: the files of one gallery keep their order.
  final indexed = out.asMap().entries.toList()
    ..sort((a, b) {
      final c = a.value.timestamp.compareTo(b.value.timestamp);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [for (final e in indexed) e.value];
}

final Map<String, Contact?> _senders = {};

Future<Contact?> _senderOf(String id) async {
  final me = PublicOSMessages.me;
  if (me != null && id.toLowerCase() == me.toLowerCase()) {
    return AppStateNotifier.currentMyContact;
  }
  if (_senders.containsKey(id)) return _senders[id];
  Contact? c;
  try {
    c = await PublicOSContacts.searchContacts(id);
  } catch (_) {}
  if (c != null) _senders[id] = c;
  return c;
}

/// The top row's sender: icon, name, and when it was sent. White on the
/// overlay's black, whatever the app's theme.
Widget _senderRow(Contact? contact, String senderId, DateTime at, String locale) {
  final name = contact?.displayName ??
      (senderId.length > 12
          ? '${senderId.substring(0, 6)}...${senderId.substring(senderId.length - 4)}'
          : senderId);
  return Row(
    children: [
      GlassContactIcon(contact: contact, size: 32),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
            Text(
              DateFormat('d MMM, HH:mm', locale).format(at.toLocal()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: Colors.white60,
                fontSize: 12,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Open the focused screen on the conversation's media, at the file
/// [heroKey] of message [messageId]. [heroPrefix] is how the opening surface
/// spells its hero tags (`<prefix><messageId>_<heroKey>`), so the page the
/// user closes on flies back to its own tile when that tile is on screen.
/// [bytes]: the tapped file, already in hand. [bookmarkIds] is the chat's
/// own Set (mutated in place; [onBookmarksChanged] stores it); without it the
/// bookmark button is not drawn.
///
/// False = the file is not in the list (or the list could not be read):
/// nothing was opened, and the caller opens the lone file as it did before.
Future<bool> openConversationMedia(
  BuildContext context, {
  required String topic,
  required String messageId,
  required String heroKey,
  required String heroPrefix,
  Uint8List? bytes,
  Set<String>? bookmarkIds,
  VoidCallback? onBookmarksChanged,
  void Function(ConversationMediaEntry entry)? onShowInConversation,

  /// DESKTOP DELTA: the chat this opens over. The screen covers that chat's
  /// area only, not the window. Null = found from [context] (a bubble); a
  /// caller outside the chat (its settings dialog) passes it.
  BuildContext? area,
}) async {
  final List<ConversationMediaEntry> entries;
  try {
    entries = await loadConversationMedia(topic);
  } catch (e) {
    print('Conversation media: could not list $topic: $e');
    return false;
  }
  final index = entries
      .indexWhere((e) => e.messageId == messageId && e.heroKey == heroKey);
  if (index < 0 || !context.mounted) return false;

  final contacts = <String, Contact?>{};
  for (final id in {for (final e in entries) e.senderId}) {
    contacts[id] = await _senderOf(id);
  }
  if (!context.mounted) return false;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final navigator = Navigator.of(context);
  final chatArea = area ??
      context.findAncestorStateOfType<State<SimpleChatScreen>>()?.context;

  String tagOf(ConversationMediaEntry e) =>
      '$heroPrefix${e.messageId}_${e.heroKey}';

  final items = <ChatMediaItem>[
    for (var i = 0; i < entries.length; i++)
      () {
        final e = entries[i];
        final id = e.networkId;
        final canMark = bookmarkIds != null && id != null;
        return ChatMediaItem(
          heroTag: tagOf(e),
          filename: e.filename,
          isVideo: e.isVideo,
          bytes: i == index ? (bytes ?? e.inlineBytes) : e.inlineBytes,
          load: e.load,
          header: _senderRow(contacts[e.senderId], e.senderId, e.timestamp, locale),
          caption: e.caption,
          isBookmarked: canMark ? () => bookmarkIds.contains(id) : null,
          onToggleBookmark: canMark
              ? () {
                  if (!bookmarkIds.remove(id)) bookmarkIds.add(id);
                  onBookmarksChanged?.call();
                }
              : null,
          onShowInConversation: onShowInConversation == null
              ? null
              : () {
                  navigator.pop();
                  onShowInConversation(e);
                },
        );
      }(),
  ];

  navigator.push(
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.transparent,
      // A click outside the chat's area closes it.
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (ctx, _, __) => _OverChat(
        area: chatArea,
        child: MediaOverlay(
        chat: items,
        initialIndex: index,
        heroTag: items[index].heroTag,
        onClose: () => Navigator.pop(ctx),
      ),
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
  return true;
}

/// DESKTOP DELTA: holds [child] over the chat's own rectangle, and follows it
/// when the window is resized. With no chat to measure, the whole window.
class _OverChat extends StatefulWidget {
  final BuildContext? area;
  final Widget child;
  const _OverChat({required this.area, required this.child});

  @override
  State<_OverChat> createState() => _OverChatState();
}

class _OverChatState extends State<_OverChat> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // The chat is laid out again first; read its new place after that.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  Rect? _rect() {
    final a = widget.area;
    if (a == null || !a.mounted) return null;
    final box = a.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final rect = _rect();
    if (rect == null) return widget.child;
    return Stack(
      children: [
        Positioned.fromRect(
          rect: rect,
          child: ClipRect(child: widget.child),
        ),
      ],
    );
  }
}
