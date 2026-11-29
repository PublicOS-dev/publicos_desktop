import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/feeds/channel_icon.dart';
import 'package:publicos_desktop/widgets/dashed_add_button.dart';
import 'package:publicos_desktop/widgets/feeds/feed_favicon.dart';
import 'package:publicos_desktop/widgets/glass_contact_icon.dart';
import 'package:publicos_desktop/widgets/selection_pill.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The two payload-less feeds views. The feeds selection model is a single
/// `Object?` that is one of these enum values, a [FeedList], a [Channel], or
/// null (cold start) — see `RssFeedsViewState._selected`. Defined here
/// because the drawer is the lowest-level widget that needs it, and
/// `feeds_view` imports this file already.
/// The non-list selections. hotPosts · hotFeeds · latest are the rows of the
/// EXPLORE section.
enum FeedsView { discover, bookmarks, hotPosts, hotFeeds, latest }

/// The three Explore rows.
const exploreViews = [FeedsView.hotPosts, FeedsView.hotFeeds, FeedsView.latest];

/// An Explore row's icon: the drawer row and the feeds header draw the same
/// one.
IconData exploreIcon(FeedsView v) => switch (v) {
      FeedsView.hotFeeds => Icons.rss_feed_rounded,
      FeedsView.latest => Icons.schedule_rounded,
      _ => Icons.local_fire_department_rounded,
    };

/// The reader's own arrangement of the Feeds drawer, on this device
/// the order of the LISTS rows (hold a row and drag) and
/// the view the tab lands on (Reading settings → Landing). Read fresh each
/// time, never cached: list ids belong to one session.
class FeedsNavPrefs {
  FeedsNavPrefs._();

  /// CSV of list ids, top to bottom.
  static const String kOrderKey = 'feeds_list_order';

  /// `hotPosts` | `hotFeeds` | `latest` | `list:<id>`; empty = never chosen.
  static const String kLandingKey = 'feeds_landing';

  static Future<String?> _read(String key) async {
    try {
      final v = (await PublicOSSettings.getSetting(key))?.value;
      return v == null || v.isEmpty ? null : v;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _write(String key, String value) async {
    try {
      await PublicOSSettings.setSetting(
        key,
        Record.asSettings(key: key, value: value, isSystem: true),
      );
    } catch (_) {}
  }

  static Future<List<int>> listOrder() async {
    final raw = await _read(kOrderKey);
    if (raw == null) return const [];
    return raw.split(',').map(int.tryParse).whereType<int>().toList();
  }

  static Future<void> setListOrder(List<FeedList> lists) =>
      _write(kOrderKey, lists.map((l) => l.id).join(','));

  /// [lists] in the saved [order]; a list the order does not know (made
  /// since) keeps its place after them.
  static List<FeedList> applyOrder(List<FeedList> lists, List<int> order) {
    if (order.isEmpty) return lists;
    final byId = {for (final l in lists) l.id: l};
    final known = order.toSet();
    return [
      for (final id in order)
        if (byId[id] != null) byId[id]!,
      ...lists.where((l) => !known.contains(l.id)),
    ];
  }

  /// The stored landing, raw (see [resolveLanding]).
  static Future<String?> landing() => _read(kLandingKey);

  /// [target] is an Explore [FeedsView], a [FeedList], or null to clear.
  static Future<void> setLanding(Object? target) =>
      _write(kLandingKey, encodeLanding(target) ?? '');

  static String? encodeLanding(Object? target) => switch (target) {
        FeedList l => 'list:${l.id}',
        FeedsView v when exploreViews.contains(v) => v.name,
        _ => null,
      };

  /// Where the tab lands: never chosen = the first list; a chosen list that
  /// no longer exists = Latest posts.
  static Object? resolveLanding(String? raw, List<FeedList> lists) {
    if (raw != null) {
      for (final v in exploreViews) {
        if (v.name == raw) return v;
      }
      if (raw.startsWith('list:')) {
        final id = int.tryParse(raw.substring(5));
        for (final l in lists) {
          if (l.id == id) return l;
        }
        return FeedsView.latest;
      }
    }
    return lists.isNotEmpty ? lists.first : null;
  }
}

/// JSON-feed URL for [channel], or null if we can't synthesize it. Must
/// match the shape used by `RssFeedsViewState._channelJsonUrl` and by
/// `ManageServerPage._channelJsonUrl` so equality on stored router
/// records round-trips.
String? _channelJsonUrl(Channel channel) {
  final addr = PublicOS.myPublicosAddress;
  final server = channel.serverAddress;
  if (addr == null || server == null) return null;
  return '$server/api/$addr/channels/${channel.slug}/json';
}

/// Full-screen left drawer for the feeds tab.
///
/// Takes plain props (lists / channels / selection) instead of a
/// repository, so it drops into a setState-based feeds view without
/// pulling in the repo pattern.
class FeedsNavigationDrawer extends StatelessWidget {
  final List<FeedList> lists;
  final List<Channel> channels;

  /// The current feeds selection — a [FeedList], a [Channel], a [FeedsView]
  /// enum value (discover / bookmarks), or null on cold start. Single source
  /// of truth: each row derives its own highlight by content-checking this
  /// one field, so the modes can't desync.
  final Object? selected;
  final ValueChanged<FeedList> onListSelected;
  final ValueChanged<Channel> onChannelSelected;

  /// The BOOKMARKS section: the session's bookmark lists, the one on screen
  /// (null = all bookmarks), and its three actions.
  final List<BookmarkList> bookmarkLists;
  final int? selectedBookmarkListId;
  final ValueChanged<BookmarkList> onBookmarkListSelected;

  /// The section's first row, "All bookmarks" (the same choice the Bookmarks
  /// view's own sheet offers). Null hides the row.
  final VoidCallback? onAllBookmarksSelected;
  final ValueChanged<BookmarkList>? onEditBookmarkList;
  final VoidCallback? onCreateBookmarkList;

  /// Open the Discover catalogue body. Sits above the LISTS section.
  final VoidCallback onDiscoverSelected;

  /// Open one Explore row (Hot posts · Hot feeds · Latest posts), from the
  /// EXPLORE section above LISTS.
  final ValueChanged<FeedsView> onExploreSelected;
  final VoidCallback onManageLists;
  /// null = no close button (desktop: the drawer is a fixed column, there is
  /// nothing to close).
  final VoidCallback? onClose;
  final ValueChanged<FeedList>? onEditList;

  /// The LISTS rows were dragged into a new order (hold a row, then drag).
  /// With this set, a hold released in place is what opens [onEditList].
  final ValueChanged<List<FeedList>>? onListsReordered;
  final VoidCallback? onCreateChannel;
  final VoidCallback? onSettings;
  final VoidCallback? onManageServer;
  final ValueChanged<Channel>? onManageChannel;

  /// JSON-feed URLs for channels the user has pinned as router tabs.
  /// Drives the Add-as-Tab toggle on each `_ChannelRow`. Updated by the
  /// parent after each mutation completes.
  final Set<String> tabUrls;

  /// Pin the channel as a tab. Returns a Future so the row can show a
  /// busy spinner while the chain write is in flight.
  final Future<void> Function(Channel)? onAddAsTab;

  /// Drop the channel's router-tab record. Returns a Future so the row
  /// can show a busy spinner while the chain write is in flight.
  final Future<void> Function(Channel)? onRemoveFromTab;

  /// Pre-fetched first feed for each `is_single` list — keyed by list id.
  /// Only consulted when `list.isSingle` is true; missing entries fall back
  /// to the multi-feed shape, which is still legible.
  final Map<int, ListFeed> singleFeedByListId;

  /// Resolved Contact lookup keyed by EIP-55 address. Used to render the
  /// `via [contactIcon] displayName` line on single-flagged rows.
  final Map<String, Contact> resolvedContacts;

  const FeedsNavigationDrawer({
    super.key,
    required this.lists,
    required this.channels,
    this.selected,
    required this.onListSelected,
    required this.onChannelSelected,
    this.bookmarkLists = const [],
    this.selectedBookmarkListId,
    required this.onBookmarkListSelected,
    this.onAllBookmarksSelected,
    this.onEditBookmarkList,
    this.onCreateBookmarkList,
    required this.onDiscoverSelected,
    required this.onExploreSelected,
    required this.onManageLists,
    this.onClose,
    this.onEditList,
    this.onListsReordered,
    this.onCreateChannel,
    this.onSettings,
    this.onManageServer,
    this.onManageChannel,
    this.tabUrls = const <String>{},
    this.onAddAsTab,
    this.onRemoveFromTab,
    this.singleFeedByListId = const {},
    this.resolvedContacts = const {},
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    // Local copy so the `is` checks below promote — `selected` is a public
    // field and public fields aren't promotable.
    final sel = selected;
    // What is on screen, as one value: when it changes, every section that
    // does not hold it folds (_FoldSection).
    final selToken = switch (sel) {
      FeedList l => 'list:${l.id}',
      Channel c => 'channel:${c.id}',
      FeedsView.bookmarks => 'bookmarks:$selectedBookmarkListId',
      _ => '$sel',
    };
    // Single "My Channels" section. Feeds first, then forums, preserving
    // server order within each group. Forum channels get a small glyph
    // badge inside the row instead of a separate section. Forum = the
    // owner's `layout`, not who may post.
    final feedChannels = channels.where((c) => !c.isForumLayout).toList();
    final forumChannels = channels.where((c) => c.isForumLayout).toList();
    final sortedChannels = [...feedChannels, ...forumChannels];

    return Material(
      // Transparent (desktop delta): the
      // drawer is mounted inside the feeds pane's floating list panel, whose
      // ShellTones.list fill must show through — a solid tokens.background
      // here would repaint the card content-black and break the tonal ladder.
      // (The client's twin stays solid; it is a real overlay drawer there.)
      color: Colors.transparent,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DrawerHeader(onClose: onClose),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  // Discover hidden for now — re-enable by
                  // uncommenting. The cold-start fallback in feeds_view.dart
                  // can still land on FeedsView.discover when Following is
                  // empty.
                  // _ListRow(
                  //   icon: Icons.explore_rounded,
                  //   iconColor: tokens.connectedAccent,
                  //   label: 'Discover',
                  //   selected: sel == FeedsView.discover,
                  //   onTap: onDiscoverSelected,
                  // ),
                  // const SizedBox(height: 6),
                  _ExploreSection(
                    selected: sel,
                    selToken: selToken,
                    onSelected: onExploreSelected,
                  ),
                  // LISTS and MY CHANNELS fold like EXPLORE and BOOKMARKS.
                  _FoldSection(
                    label: context.l10n.feedsNavigationDrawerSectionLists,
                    holdsSelection: sel is FeedList,
                    selToken: selToken,
                    action: _HeaderIconButton(
                      icon: Icons.tune_rounded,
                      tooltip:
                          context.l10n.feedsNavigationDrawerManageListsTooltip,
                      onTap: onManageLists,
                    ),
                    children: [
                      if (lists.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
                          child: Text(
                            context.l10n.feedsNavigationDrawerNoListsYet,
                            style: TextStyle(
                              color: tokens.textDim,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        )
                      else
                        _ListsSection(
                          lists: lists,
                          selected: sel,
                          singleFeedByListId: singleFeedByListId,
                          resolvedContacts: resolvedContacts,
                          onListSelected: onListSelected,
                          onEditList: onEditList,
                          onReordered: onListsReordered,
                        ),
                    ],
                  ),
                  _FoldSection(
                    label: context.l10n.feedsNavigationDrawerSectionMyChannels,
                    holdsSelection: sel is Channel,
                    selToken: selToken,
                    children: [
                      ...sortedChannels.map(
                        (ch) {
                          final url = _channelJsonUrl(ch);
                          final isInTabs =
                              url != null && tabUrls.contains(url);
                          return _ChannelRow(
                            channel: ch,
                            selected: sel is Channel && sel.id == ch.id,
                            onTap: () => onChannelSelected(ch),
                            onManage: onManageChannel == null
                                ? null
                                : () => onManageChannel!(ch),
                            canToggleTab: url != null,
                            isInTabs: isInTabs,
                            onAddAsTab: onAddAsTab,
                            onRemoveFromTab: onRemoveFromTab,
                          );
                        },
                      ),
                      if (onCreateChannel != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                          child: DashedAddButton(
                            label:
                                context.l10n.feedsNavigationDrawerCreateChannel,
                            onTap: onCreateChannel!,
                          ),
                        ),
                    ],
                  ),
                  _BookmarksSection(
                    lists: bookmarkLists,
                    selectedListId: sel == FeedsView.bookmarks
                        ? selectedBookmarkListId
                        : null,
                    viewing: sel == FeedsView.bookmarks,
                    selToken: selToken,
                    onSelected: onBookmarkListSelected,
                    allSelected: sel == FeedsView.bookmarks &&
                        selectedBookmarkListId == null,
                    onAll: onAllBookmarksSelected,
                    onEdit: onEditBookmarkList,
                    onCreate: onCreateBookmarkList,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Divider(color: tokens.borderSubtle, height: 1),
            ),
            if (onManageServer != null)
              _ListRow(
                icon: Icons.dns_outlined,
                label: context.l10n.feedsNavigationDrawerManageServer,
                onTap: onManageServer!,
              ),
            if (onSettings != null)
              _ListRow(
                icon: Icons.format_size_rounded,
                label: context.l10n.feedsNavigationDrawerReadingSettings,
                onTap: onSettings!,
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  final VoidCallback? onClose;
  const _DrawerHeader({this.onClose});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
      child: Row(
        children: [
          Text(
            context.l10n.feedsNavigationDrawerHeaderTitle,
            style: TextStyle(
              color: tokens.starkWhite,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: 4,
            ),
          ),
          const Spacer(),
          if (onClose != null)
            IconButton(
              icon: Icon(Icons.close_rounded, color: tokens.starkWhite),
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}

/// EXPLORE: a header that folds the three rows away; remembered on the device.
class _ExploreSection extends StatelessWidget {
  final Object? selected;
  final String selToken;
  final ValueChanged<FeedsView> onSelected;

  const _ExploreSection({
    required this.selected,
    required this.selToken,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final rows = [
      (FeedsView.hotPosts, exploreIcon(FeedsView.hotPosts), l10n.exploreHotPosts),
      (FeedsView.hotFeeds, exploreIcon(FeedsView.hotFeeds), l10n.exploreHotFeeds),
      (FeedsView.latest, exploreIcon(FeedsView.latest), l10n.exploreLatestPosts),
    ];
    return _FoldSection(
      label: l10n.feedsNavigationDrawerSectionExplore,
      holdsSelection: exploreViews.contains(selected),
      selToken: selToken,
      children: [
        for (final (view, icon, label) in rows)
          _ListRow(
            icon: icon,
            iconColor: tokens.connectedAccent,
            label: label,
            selected: selected == view,
            onTap: () => onSelected(view),
          ),
      ],
    );
  }
}

/// BOOKMARKS: the bookmark lists, one row each (tap shows the list, hold
/// edits its name and emoji), then the "new list" button. Folds like EXPLORE.
class _BookmarksSection extends StatelessWidget {
  final List<BookmarkList> lists;

  /// The list on screen, when the Bookmarks view is the selection.
  final int? selectedListId;
  final ValueChanged<BookmarkList> onSelected;

  /// The Bookmarks view is on screen (a list of it, or all of them).
  final bool viewing;
  final String selToken;

  /// "All bookmarks": on screen now, and what its row does.
  final bool allSelected;
  final VoidCallback? onAll;
  final ValueChanged<BookmarkList>? onEdit;
  final VoidCallback? onCreate;

  const _BookmarksSection({
    required this.lists,
    required this.selectedListId,
    required this.onSelected,
    this.viewing = false,
    required this.selToken,
    this.allSelected = false,
    this.onAll,
    this.onEdit,
    this.onCreate,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    return _FoldSection(
      label: l10n.feedsNavigationDrawerBookmarks.toUpperCase(),
      holdsSelection: viewing,
      selToken: selToken,
      children: [
        // The same first choice as the Bookmarks view's own sheet.
        if (onAll != null)
          _ListRow(
            icon: Icons.bookmark_rounded,
            iconColor: tokens.starkWhite,
            label: l10n.bookmarkListsAll,
            selected: allSelected,
            onTap: onAll,
          ),
        for (final list in lists)
          _ListRow(
            icon: Icons.bookmark_rounded,
            // White, like the mark on a post: no accent on a bookmark.
            iconColor: tokens.starkWhite,
            emoji: list.icon,
            label: list.name,
            selected: selectedListId == list.id,
            onTap: () => onSelected(list),
            onLongPress: onEdit == null ? null : () => onEdit!(list),
          ),
        if (onCreate != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: DashedAddButton(
              label: l10n.editListSheetTitleNew,
              onTap: onCreate!,
            ),
          ),
      ],
    );
  }
}

/// A drawer section whose header folds its rows away; open or closed is
/// starts folded unless it holds the view on screen.
class _FoldSection extends StatefulWidget {
  final String label;

  /// The view on screen is one of this section's rows. Such a section starts
  /// open; every other one starts folded.
  final bool holdsSelection;

  /// The view on screen, as one value. When it changes, the section goes back
  /// to its rule: open if it holds that view, folded if not.
  final String selToken;

  /// An action of the section, shown left of the fold arrow (LISTS: manage).
  final Widget? action;
  final List<Widget> children;

  const _FoldSection({
    required this.label,
    required this.holdsSelection,
    required this.selToken,
    required this.children,
    this.action,
  });

  @override
  State<_FoldSection> createState() => _FoldSectionState();
}

class _FoldSectionState extends State<_FoldSection> {
  // Every section starts folded, except the one that holds what is on screen.
  // A tap opens or folds it for as long as this drawer lives; nothing is
  // remembered between openings.
  late bool _open = widget.holdsSelection;

  @override
  void didUpdateWidget(covariant _FoldSection old) {
    super.didUpdateWidget(old);
    // Something was selected: the section that holds it is open and every
    // other one folds, whatever was opened by hand.
    if (widget.selToken != old.selToken) _open = widget.holdsSelection;
  }

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: _toggle,
          child: _SectionHeader(
            label: widget.label,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.action != null) widget.action!,
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 4),
                  child: AnimatedRotation(
                    turns: _open ? 0 : -0.25,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.expand_more_rounded,
                        size: 20, color: tokens.textDim),
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// The LISTS rows. Hold a row and drag to reorder; a hold
/// released where it started opens the list's edit sheet, which the hold
/// alone did before. Keeps its own copy of the order so the drop paints at
/// once, whatever the host's rebuild timing.
class _ListsSection extends StatefulWidget {
  final List<FeedList> lists;
  final Object? selected;
  final Map<int, ListFeed> singleFeedByListId;
  final Map<String, Contact> resolvedContacts;
  final ValueChanged<FeedList> onListSelected;
  final ValueChanged<FeedList>? onEditList;
  final ValueChanged<List<FeedList>>? onReordered;

  const _ListsSection({
    required this.lists,
    required this.selected,
    required this.singleFeedByListId,
    required this.resolvedContacts,
    required this.onListSelected,
    this.onEditList,
    this.onReordered,
  });

  @override
  State<_ListsSection> createState() => _ListsSectionState();
}

class _ListsSectionState extends State<_ListsSection> {
  late List<FeedList> _order = List.of(widget.lists);
  int? _dragFrom;

  @override
  void didUpdateWidget(_ListsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _order = List.of(widget.lists);
  }

  Widget _row(FeedList list) {
    final sel = widget.selected;
    // A list row is selected iff the single selection IS this list — no
    // sibling-flag bookkeeping, the model makes "list selected" and
    // "Discover active" mutually exclusive by construction.
    final isSelected = sel is FeedList && sel.id == list.id;
    // The drag owns the hold while reordering is on (two long-press
    // recognizers on one row would fight); see onReorderEnd.
    final onLongPress = widget.onReordered == null && widget.onEditList != null
        ? () => widget.onEditList!(list)
        : null;
    final feed = list.isSingle ? widget.singleFeedByListId[list.id] : null;
    if (feed != null) {
      final foundAt = feed.feedFoundAtAccountAddress != null
          ? widget.resolvedContacts[feed.feedFoundAtAccountAddress!]
          : null;
      return _SingleListRow(
        list: list,
        feed: feed,
        foundAt: foundAt,
        selected: isSelected,
        onTap: () => widget.onListSelected(list),
        onLongPress: onLongPress,
      );
    }
    return _ListRow(
      emoji: list.icon,
      label: list.name,
      selected: isSelected,
      onTap: () => widget.onListSelected(list),
      onLongPress: onLongPress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final canReorder = widget.onReordered != null;
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      buildDefaultDragHandles: false,
      itemCount: _order.length,
      proxyDecorator: (child, _, __) =>
          Material(color: tokens.surfaceElevated, child: child),
      onReorderStart: (i) => _dragFrom = i,
      onReorderEnd: (i) {
        final from = _dragFrom;
        _dragFrom = null;
        // Dropped where it was picked up (the slot above or below itself).
        if (from != null && (i == from || i == from + 1)) {
          widget.onEditList?.call(_order[from]);
        }
      },
      onReorder: (oldIndex, newIndex) {
        if (newIndex > oldIndex) newIndex--;
        if (newIndex == oldIndex) return;
        setState(() => _order.insert(newIndex, _order.removeAt(oldIndex)));
        widget.onReordered?.call(List.of(_order));
      },
      itemBuilder: (context, i) {
        final list = _order[i];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(list.id),
          index: i,
          enabled: canReorder,
          child: _row(list),
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  final Widget? trailing;
  const _SectionHeader({required this.label, this.trailing});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final labelText = Text(
      label,
      style: TextStyle(
        color: tokens.textDim,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 2,
      ),
    );
    if (trailing == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 6),
        child: labelText,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [labelText, trailing!],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 18, color: tokens.starkWhite),
        ),
      ),
    );
  }
}

class _ListRow extends StatelessWidget {
  final IconData? icon;
  final String? emoji;
  final String label;
  final bool selected;
  final Color? iconColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _ListRow({
    required this.label,
    this.icon,
    this.emoji,
    this.selected = false,
    this.iconColor,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return SelectionPill(
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: selected ? tokens.glassFill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                // Same 36 px slot as the feed favicon + ChannelIcon rows, so
                // every title in the drawer starts on one line (was 28 →
                // titles sat 8 px left of the feed/channel rows).
                SizedBox(
                  width: 36,
                  child: Center(
                    child: emoji != null && emoji!.isNotEmpty
                        ? Text(emoji!, style: const TextStyle(fontSize: 18))
                        : Icon(
                            icon ?? Icons.list_alt_rounded,
                            size: 19,
                            color: selected
                                ? tokens.starkWhite
                                : (iconColor ?? tokens.starkWhite),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: tokens.starkWhite,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Drawer row for a single-flagged list — renders as the contained feed
/// (icon from feed metadata, name from feed title) with a stacked
/// `via [contactIcon] displayName` sub-line. Mirrors the post-card via
/// shape so the user reads the same identity grammar across surfaces.
class _SingleListRow extends StatelessWidget {
  final FeedList list;
  final ListFeed feed;
  final Contact? foundAt;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _SingleListRow({
    required this.list,
    required this.feed,
    this.foundAt,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final feedName = (feed.feedTitle != null && feed.feedTitle!.isNotEmpty)
        ? feed.feedTitle!
        : (Uri.tryParse(feed.feedUrl)?.host ?? feed.feedUrl);
    return SelectionPill(
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? tokens.glassFill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                FeedFavicon(feedUrl: feed.feedUrl, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        feedName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.starkWhite,
                          fontSize: 15,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                      if (foundAt != null) ...[
                        const SizedBox(height: 2),
                        _ViaLine(contact: foundAt!),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Inline `via [12px contactIcon] displayName`. Display-only inside the
/// drawer — sits on the row's tap hitspot, so absorbing the tap would
/// steal the gesture meant to open the list/feed. The post-card via-line
/// remains tappable; profile navigation is reachable there.
class _ViaLine extends StatelessWidget {
  final Contact contact;
  const _ViaLine({required this.contact});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          context.l10n.feedsNavigationDrawerVia,
          style: TextStyle(color: tokens.textDim, fontSize: 11),
        ),
        const SizedBox(width: 5),
        GlassContactIcon(contact: contact, size: 12),
        const SizedBox(width: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: Text(
            contact.displayName ?? '—',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens.starkWhite.withValues(alpha: 0.85),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _ChannelRow extends StatefulWidget {
  final Channel channel;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onManage;

  /// True when we have enough info (server address + my address) to
  /// build a JSON URL. False suppresses the tab toggle entirely.
  final bool canToggleTab;

  /// Whether this channel currently has a router-tab record. Comes from
  /// the parent's `_tabUrls` set; drives the toggle icon + tooltip.
  final bool isInTabs;
  final Future<void> Function(Channel)? onAddAsTab;
  final Future<void> Function(Channel)? onRemoveFromTab;

  const _ChannelRow({
    required this.channel,
    this.selected = false,
    this.onTap,
    this.onManage,
    this.canToggleTab = false,
    this.isInTabs = false,
    this.onAddAsTab,
    this.onRemoveFromTab,
  });

  @override
  State<_ChannelRow> createState() => _ChannelRowState();
}

class _ChannelRowState extends State<_ChannelRow> {
  /// Count of `pending` follow requests created in the last 14 days.
  /// Null while loading or when the row isn't a private owned channel
  /// (which is the only case where the badge has any meaning).
  int? _pendingCount;

  /// True while the tab-toggle chain write is in flight. The icon swaps
  /// to a spinner and re-taps are ignored.
  bool _tabBusy = false;

  Future<void> _toggleTab() async {
    if (_tabBusy) return;
    final ch = widget.channel;
    final action = widget.isInTabs ? widget.onRemoveFromTab : widget.onAddAsTab;
    if (action == null) return;
    setState(() => _tabBusy = true);
    try {
      await action(ch);
    } finally {
      if (mounted) setState(() => _tabBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _maybeLoadPending();
  }

  /// Lazy per-row fetch: fires once on mount for private channels the user
  /// owns. N requests on drawer open scales with channel count, fine at
  /// alpha sizes (< 10 channels per user). Reopening the drawer re-fires
  /// (rows re-mount), which doubles as the user-controlled refresh.
  Future<void> _maybeLoadPending() async {
    final ch = widget.channel;
    if (!ch.isPrivate) return;
    final me = PublicOS.myPublicosAddress;
    if (me == null || ch.ownerAddress == null) return;
    if (me.toLowerCase() != ch.ownerAddress!.toLowerCase()) return;

    final since = DateTime.now().subtract(const Duration(days: 14));
    final resp = await PublicOSChannels.listFollowers(
      slug: ch.slug,
      serverAddress: ch.serverAddress,
      statuses: const ['pending'],
      startDate: since,
    );
    if (!mounted) return;
    if (resp.success && resp.data != null) {
      setState(() => _pendingCount = resp.data!.count);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final channel = widget.channel;
    final selected = widget.selected;
    final onTap = widget.onTap;
    final onManage = widget.onManage;
    return SelectionPill(
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? tokens.glassFill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                ChannelIcon(channel: channel),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.starkWhite,
                          fontSize: 14.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                      if (channel.description.isNotEmpty)
                        Text(
                          channel.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: tokens.textDim, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                if (channel.isForumLayout)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, right: 2),
                    child: Icon(
                      Icons.forum_outlined,
                      size: 14,
                      color: tokens.textDim,
                    ),
                  ),
                if (channel.isPrivate)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, right: 2),
                    child: Icon(
                      Icons.lock_rounded,
                      size: 14,
                      color: tokens.textDim,
                    ),
                  ),
                // Pending-requests badge — only renders when the per-row fetch
                // came back with a positive count. Owner-only, private-only,
                // last 14 days. Reopening the drawer re-fetches.
                if ((_pendingCount ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, right: 2),
                    child: _PendingBadge(count: _pendingCount!),
                  ),
                if (widget.canToggleTab &&
                    (widget.onAddAsTab != null ||
                        widget.onRemoveFromTab != null))
                  InkResponse(
                    onTap: _tabBusy ? null : _toggleTab,
                    radius: 18,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: _tabBusy
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                color: tokens.connectedAccent,
                              ),
                            )
                          : Icon(
                              widget.isInTabs
                                  ? Icons.tab_unselected
                                  : Icons.tab_rounded,
                              size: 16,
                              color: widget.isInTabs
                                  ? tokens.fallbackAccent
                                  : tokens.connectedAccent,
                            ),
                    ),
                  ),
                if (onManage != null)
                  InkResponse(
                    onTap: onManage,
                    radius: 18,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.settings_outlined,
                        size: 16,
                        color: tokens.textDim,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact pill rendering a positive count of open follow requests on a
/// private channel row. Tinted with the connected-accent color so it
/// pulls the eye the same way the selected-channel highlight does.
class _PendingBadge extends StatelessWidget {
  final int count;
  const _PendingBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final accent = tokens.connectedAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.5), width: 1),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          color: accent,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          height: 1.2,
        ),
      ),
    );
  }
}

/// "+ Create channel" CTA placed at the end of the MY CHANNELS section.
/// Dashed rounded-rect border so it reads as a placeholder slot for a
/// channel the user hasn't created yet.
