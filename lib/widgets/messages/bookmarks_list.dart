import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/messages/date_separator.dart';
import 'package:publicos_desktop/widgets/messages/message_widget.dart';
import 'package:publicos_desktop/widgets/shimmer_box.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The bookmarked messages of one chat as bubbles, newest first. A tap goes to
/// the message in the chat. Twin: the same file in the other app.
class BookmarksList extends StatefulWidget {
  final Set<String> ids;
  final bool isGroup;
  final Animation<double> shimmer;
  final void Function(String id) onOpen;
  const BookmarksList({super.key, required this.ids, required this.isGroup, required this.shimmer, required this.onOpen});

  @override
  State<BookmarksList> createState() => _BookmarksListState();
}

class _BookmarksListState extends State<BookmarksList> with AutomaticKeepAliveClientMixin {
  /// A long one is cut: the whole of it is in the chat.
  static const int _maxChars = 280;

  List<Message>? _messages;
  final Map<String, Contact> _people = {};
  final Map<String, double> _videoShapes = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final found = <Message>[];
    for (final id in widget.ids.toList()) {
      try {
        final m = await PublicOSMessages.messageById(id);
        // one whose chat was deleted, or that was taken out of its room
        if (m != null && !PublicOSMessages.isDeleted(m)) found.add(m);
      } catch (e) {
        debugPrint('[bookmarks] $id could not be read: $e');
      }
    }
    found.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    for (final id in {for (final m in found) m.senderInboxId}) {
      if (id == null || id == PublicOSMessages.me) continue;
      try {
        final c = await PublicOSContacts.searchContacts(id);
        if (c != null) _people[id] = c;
      } catch (_) {}
    }
    await preparePictures(found.take(8));
    if (mounted) setState(() => _messages = found);
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tokens = GlassTokens.of(context);
    final list = _messages;
    if (list == null) {
      return ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        children: [
          for (final (mine, width) in const [(false, 210.0), (true, 170.0), (false, 150.0)])
            Align(
              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ShimmerBox(
                    progress: widget.shimmer, width: width, height: 40, radius: 12, base: tokens.glassFill, highlight: tokens.borderMedium),
              ),
            ),
        ],
      );
    }
    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            context.l10n.conversationSettingsSheetNoBookmarks,
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: 'SpaceGrotesk', color: tokens.textDim, fontSize: 13, height: 1.4),
          ),
        ),
      );
    }
    return HeroMode(
      enabled: false, // the same pictures are in the chat behind
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final m = list[i];
          final day = m.timestamp;
          return Column(
            key: ValueKey(m.idXmtp),
            children: [
              if (i == 0 || !_sameDay(list[i - 1].timestamp, day))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: DateSeparator(date: DateTime(day.year, day.month, day.day)),
                ),
              Semantics(
                button: true,
                child: Stack(
                  children: [
                    ExcludeFocus(
                      child: AbsorbPointer(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: MessageWidget(
                            message: m,
                            myInboxId: PublicOSMessages.me ?? '',
                            senderContact: _people[m.senderInboxId],
                            isGroupChat: widget.isGroup,
                            contactLookup: (id) => _people[id],
                            videoAspectCache: _videoShapes,
                            trimMaxChars: _maxChars,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(borderRadius: BorderRadius.circular(12), onTap: () => widget.onOpen(m.idXmtp!)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
