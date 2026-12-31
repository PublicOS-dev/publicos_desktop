// Bookmark lists: the one sheet behind "save this post to lists" and "choose /
// manage my bookmark lists".
//
// A bookmark is one stored post; a bookmark list is a named place it is saved
// to (name + emoji, managed like a reading list). A post can be in several
// lists and stops being bookmarked when it leaves its last one. Core owns the
// rules: `PublicOSFeedLists` § bookmark lists.
//
// Two modes, one widget:
//  - save   ([showSaveToBookmarkListsSheet]): a check per list, Done returns
//    the chosen set.
//  - browse ([showBookmarkListsSheet]): tap a list to view it ("All
//    bookmarks" first), with edit and delete on every row.
// "New list" and the edit pencil open the same name + emoji sheet the reading
// lists use ([showEditBookmarkListSheet]).

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/feeds/edit_list_sheet.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The session's bookmark lists, default first. The default list is made on
/// first use, named in the app's language.
Future<List<BookmarkList>> loadBookmarkLists(BuildContext context) {
  PublicOSFeedLists.defaultBookmarkListName =
      context.l10n.bookmarkListsDefaultName;
  return PublicOSFeedLists.getBookmarkLists();
}

/// What the browse sheet returns: the list to view, or [list] null for "All
/// bookmarks".
class BookmarkListChoice {
  final BookmarkList? list;
  const BookmarkListChoice(this.list);
}

/// Save mode. Returns the lists the post should be in (empty = remove the
/// bookmark), or null when the sheet was dismissed.
Future<Set<int>?> showSaveToBookmarkListsSheet(
  BuildContext context, {
  required Set<int> current,
}) {
  // DESKTOP DELTA: a glass dialog where the client opens a bottom sheet.
  return showDialog<Set<int>?>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _dialog(_BookmarkListsSheet(saveMode: true, checked: current)),
  );
}

Widget _dialog(Widget child) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DialogWidth.m),
        child: child,
      ),
    );

/// Browse mode. Returns the chosen list, or null when the sheet was dismissed
/// (lists may still have been renamed or deleted: reload after it closes).
Future<BookmarkListChoice?> showBookmarkListsSheet(
  BuildContext context, {
  int? selectedListId,
}) {
  return showDialog<BookmarkListChoice?>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _dialog(_BookmarkListsSheet(
        saveMode: false, checked: const {}, selectedListId: selectedListId)),
  );
}

class _BookmarkListsSheet extends StatefulWidget {
  final bool saveMode;
  final Set<int> checked;
  final int? selectedListId;
  const _BookmarkListsSheet({
    required this.saveMode,
    required this.checked,
    this.selectedListId,
  });

  @override
  State<_BookmarkListsSheet> createState() => _BookmarkListsSheetState();
}

class _BookmarkListsSheetState extends State<_BookmarkListsSheet> {
  List<BookmarkList> _lists = [];
  Map<int, int> _counts = {};
  late Set<int> _checked = {...widget.checked};
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final lists = await loadBookmarkLists(context);
    final counts = await PublicOSFeedLists.getBookmarkListCounts();
    if (!mounted) return;
    setState(() {
      _lists = lists;
      _counts = counts;
      _checked = _checked.where((id) => lists.any((l) => l.id == id)).toSet();
      _loading = false;
    });
  }

  Future<void> _newList() async {
    final created = await showEditBookmarkListSheet(context);
    if (created == null || !mounted) return;
    // A list made while saving a post is meant for that post.
    if (widget.saveMode) _checked.add(created.id);
    await _load();
  }

  Future<void> _edit(BookmarkList list) async {
    final saved = await showEditBookmarkListSheet(context, existing: list);
    if (saved != null && mounted) await _load();
  }

  Future<void> _delete(BookmarkList list) async {
    final l10n = context.l10n;
    final tokens = GlassTokens.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surfaceDeep,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.borderSubtle),
        ),
        title: Text(l10n.bookmarkListsDeleteTitle(list.name),
            style: TextStyle(color: tokens.starkWhite, fontSize: 16)),
        content: Text(l10n.bookmarkListsDeleteBody,
            style: TextStyle(color: tokens.textDim, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.dlgCancel,
                style: TextStyle(color: tokens.textDim)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.postCardDelete,
                style: TextStyle(color: tokens.softDanger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await PublicOSFeedLists.deleteBookmarkList(list.id);
    if (mounted) await _load();
  }

  void _tapRow(BookmarkList list) {
    if (widget.saveMode) {
      setState(() {
        if (!_checked.remove(list.id)) _checked.add(list.id);
      });
    } else {
      Navigator.pop(context, BookmarkListChoice(list));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final maxHeight = MediaQuery.of(context).size.height * 0.7;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: tokens.surfaceDeep,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.borderSubtle, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.saveMode
                          ? l10n.bookmarkListsTitleSave
                          : l10n.bookmarkListsTitleBrowse,
                      style: TextStyle(
                        color: tokens.starkWhite,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: tokens.starkWhite),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(28),
                child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 4),
                  children: [
                    if (!widget.saveMode)
                      _Row(
                        leading: Icon(Icons.bookmark_rounded,
                            size: 20, color: tokens.starkWhite),
                        name: l10n.bookmarkListsAll,
                        selected: widget.selectedListId == null,
                        onTap: () => Navigator.pop(
                            context, const BookmarkListChoice(null)),
                      ),
                    for (final list in _lists)
                      _Row(
                        leading: Text(
                            (list.icon == null || list.icon!.isEmpty)
                                ? '\u{1F516}'
                                : list.icon!,
                            style: const TextStyle(fontSize: 20)),
                        name: list.name,
                        count: _counts[list.id] ?? 0,
                        selected: !widget.saveMode &&
                            widget.selectedListId == list.id,
                        checked:
                            widget.saveMode ? _checked.contains(list.id) : null,
                        onTap: () => _tapRow(list),
                        onEdit: () => _edit(list),
                        onDelete: (!widget.saveMode && _lists.length > 1)
                            ? () => _delete(list)
                            : null,
                      ),
                    _Row(
                      leading: Icon(Icons.add_rounded,
                          size: 22, color: tokens.textDim),
                      name: l10n.editListSheetTitleNew,
                      dim: true,
                      onTap: _newList,
                    ),
                  ],
                ),
              ),
            if (widget.saveMode && !_loading)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Material(
                  color: tokens.surfaceElevated,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: tokens.borderMedium, width: 1),
                  ),
                  child: InkWell(
                    onTap: () => Navigator.pop(context, _checked),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Center(
                        child: Text(
                          _checked.isEmpty
                              ? l10n.bookmarkListsRemove
                              : l10n.bookmarkListsDone,
                          style: TextStyle(
                            color: _checked.isEmpty
                                ? tokens.softDanger
                                : tokens.starkWhite,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else
              const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final Widget leading;
  final String name;
  final int? count;
  final bool selected;
  final bool dim;

  /// Save mode only: whether the post is in this list.
  final bool? checked;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _Row({
    required this.leading,
    required this.name,
    required this.onTap,
    this.count,
    this.selected = false,
    this.dim = false,
    this.checked,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Material(
      color: selected ? tokens.surfaceElevated : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
          child: Row(
            children: [
              SizedBox(width: 28, child: Center(child: leading)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: dim ? tokens.textDim : tokens.starkWhite,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (count != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text('$count',
                      style: TextStyle(color: tokens.textDim, fontSize: 13)),
                ),
              if (onEdit != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_outlined,
                      size: 18, color: tokens.textDim),
                  onPressed: onEdit,
                ),
              if (onDelete != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded,
                      size: 18, color: tokens.textDim),
                  onPressed: onDelete,
                ),
              if (checked != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 10, 0),
                  child: Icon(
                    checked!
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: checked! ? tokens.connectedAccent : tokens.textDim,
                  ),
                ),
              if (onEdit == null && checked == null)
                const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}
