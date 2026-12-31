import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/widgets/sticker_icon.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The composer's sticker gallery, rendered as an inline panel occupying the
/// keyboard's space: one scrolling column of blocks, Recent (the last
/// stickers sent from here), Saved (the user's library), then each added
/// pack ending with a REMOVE PACK button. The tabs along the bottom jump to a
/// block and follow the scroll.
///
/// **Not a bottom sheet.** It's an ordinary child of `MessageInput`'s Column,
/// so it grows the input bar upward exactly the way the attach-options row
/// does, and `chat_screen`'s `SizeChangedLayoutNotifier` re-pins the
/// conversation for free. Nothing is shadowed; messages stay readable above.
/// The host owns the mutual exclusion with the keyboard.
///
/// **Tap** sends immediately (the panel stays open, so a run of stickers lands
/// as one horizontal stack). **Long-press** opens a menu at the finger:
/// add a description, or delete.
///
/// Bytes are fetched per tile, never for the whole library at once — a
/// 200-sticker gallery selected whole would be ~20 MB of `Uint8List` resident.
/// See `SavedStickerMeta` in PublicOS_Core.
class StickerPanel extends StatefulWidget {
  /// Matches the keyboard's height so the swap is visually a no-op.
  final double height;

  /// Send this sticker now.
  final ValueChanged<AttachmentContent> onSend;

  /// Stage this sticker in the compose preview so the user can caption it
  /// before sending. A captioned sticker renders in a bubble, by design.
  final ValueChanged<AttachmentContent> onAddDescription;

  const StickerPanel({
    super.key,
    required this.height,
    required this.onSend,
    required this.onAddDescription,
  });

  @override
  State<StickerPanel> createState() => _StickerPanelState();
}

class _StickerPanelState extends State<StickerPanel> {
  List<SavedStickerMeta>? _stickers;

  /// Packs added from a pack link, each with its stickers (metadata only).
  List<StickerPackRow> _packs = const [];
  final Map<int, List<StickerPackItemMeta>> _packItems = {};
  final Map<int, Future<Uint8List?>> _packBytes = {};

  /// The recent list as references (`s:<id>` saved, `p:<id>` pack item).
  List<String> _recent = const [];

  /// Memoized per-sticker byte fetches. Keyed by row id so a rebuild never
  /// re-hits the database for a tile that already resolved.
  final Map<int, Future<Uint8List?>> _bytes = {};

  final ScrollController _scroll = ScrollController();

  /// One key per block header: `recent`, `saved`, `pack:<id>`.
  final Map<String, GlobalKey> _blockKeys = {};

  /// The block at the top of the view, lit in the tab bar.
  String _current = 'recent';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_trackCurrent);
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final stickers = await PublicOSStickers.listStickers();
    final packs = await PublicOSStickerPacks.listPacks();
    final items = {
      for (final p in packs) p.id: await PublicOSStickerPacks.listItems(p.id),
    };
    final recent = await PublicOSStickers.recentRefs();
    if (!mounted) return;
    setState(() {
      _stickers = stickers;
      _bytes.removeWhere((id, _) => !stickers.any((s) => s.id == id));
      _packs = packs;
      _packItems
        ..clear()
        ..addAll(items);
      _recent = recent;
    });
  }

  GlobalKey _keyFor(String block) =>
      _blockKeys.putIfAbsent(block, () => GlobalKey());

  /// The blocks in order, only those that show.
  List<String> get _blocks => [
        if (_recentItems.isNotEmpty) 'recent',
        'saved',
        for (final p in _packs) 'pack:${p.id}',
      ];

  void _trackCurrent() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final top = box.localToGlobal(Offset.zero).dy;
    var current = _blocks.isEmpty ? 'saved' : _blocks.first;
    for (final b in _blocks) {
      final ctx = _blockKeys[b]?.currentContext;
      final r = ctx?.findRenderObject() as RenderBox?;
      if (r == null || !r.attached) continue;
      if (r.localToGlobal(Offset.zero).dy - top <= 24) current = b;
    }
    if (current != _current) setState(() => _current = current);
  }

  void _jumpTo(String block) {
    final ctx = _blockKeys[block]?.currentContext;
    setState(() => _current = block);
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else if (block == _blocks.first) {
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  void _noteSent(String ref) {
    PublicOSStickers.noteSent(ref).then((_) async {
      final recent = await PublicOSStickers.recentRefs();
      if (mounted) setState(() => _recent = recent);
    });
  }

  /// The recent references resolved to rows still present.
  List<Object> get _recentItems {
    final out = <Object>[];
    for (final ref in _recent) {
      final id = int.tryParse(ref.substring(2));
      if (id == null) continue;
      if (ref.startsWith('s:')) {
        final m = _stickers?.where((s) => s.id == id).firstOrNull;
        if (m != null) out.add(m);
      } else if (ref.startsWith('p:')) {
        for (final list in _packItems.values) {
          final m = list.where((i) => i.id == id).firstOrNull;
          if (m != null) {
            out.add(m);
            break;
          }
        }
      }
    }
    return out;
  }

  Future<Uint8List?> _packBytesFor(StickerPackItemMeta meta) => _packBytes
      .putIfAbsent(meta.id, () => PublicOSStickerPacks.getItemData(meta.id));

  Future<void> _sendPackSticker(StickerPackItemMeta meta) async {
    final attachment = await PublicOSStickerPacks.toAttachment(meta);
    if (attachment == null || !mounted) return;
    widget.onSend(attachment);
    _noteSent('p:${meta.id}');
  }

  Future<void> _confirmRemovePack(StickerPackRow pack) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
        title: Text(l10n.stickerPackRemoveTitle(pack.name)),
        content: Text(l10n.stickerPackRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.l10n.dlgCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.l10n.stickerPackRemoveConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await PublicOSStickerPacks.removePack(pack.id);
    _packBytes.clear();
    _blockKeys.remove('pack:${pack.id}');
    await _load();
  }

  Future<Uint8List?> _bytesFor(SavedStickerMeta meta) =>
      _bytes.putIfAbsent(meta.id, () => PublicOSStickers.getStickerData(meta.id));

  /// Resolve a tile back into a sendable attachment. Null when the row was
  /// deleted underneath us.
  Future<AttachmentContent?> _attachmentFor(SavedStickerMeta meta) =>
      PublicOSStickers.toAttachment(meta);

  Future<void> _handleTap(SavedStickerMeta meta) async {
    final attachment = await _attachmentFor(meta);
    if (attachment == null || !mounted) return;
    widget.onSend(attachment);
    _noteSent('s:${meta.id}');
  }

  Future<void> _handleAddDescription(SavedStickerMeta meta) async {
    final attachment = await _attachmentFor(meta);
    if (attachment == null || !mounted) return;
    widget.onAddDescription(attachment);
  }

  Future<void> _handleDelete(SavedStickerMeta meta) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
        title: Text(l10n.stickerPanelDeleteTitle),
        content: Text(l10n.stickerPanelDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.l10n.dlgCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.l10n.stickerPanelDeleteConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await PublicOSStickers.deleteSticker(meta.id);
    _bytes.remove(meta.id);
    await _load();
  }

  /// Glass menu anchored at the finger — same language as the message
  /// long-press reaction bar, scaled down to two rows.
  void _showTileMenu(SavedStickerMeta meta, Offset globalPosition) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final media = MediaQuery.of(context);
    final screen = media.size;

    const menuWidth = 208.0;
    const rowHeight = 48.0;
    const menuHeight = rowHeight * 2 + 8;
    const edge = 12.0;
    const fingerGap = 12.0;

    // Lift the menu fully above the finger, then clamp into the safe area.
    final top = (globalPosition.dy - menuHeight - fingerGap)
        .clamp(media.padding.top + edge, screen.height - menuHeight - edge);
    final left = (globalPosition.dx - menuWidth / 2)
        .clamp(edge, screen.width - menuWidth - edge);

    showGeneralDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.05),
      barrierDismissible: true,
      barrierLabel: l10n.stickerPanelDismissMenu,
      transitionDuration: const Duration(milliseconds: 120),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (dialogContext, _, __) => Stack(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(dialogContext),
            behavior: HitTestBehavior.opaque,
            child: const SizedBox.expand(),
          ),
          Positioned(
            top: top,
            left: left,
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: menuWidth,
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.borderSubtle, width: 1),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _menuRow(
                      tokens: tokens,
                      icon: Icons.notes_rounded,
                      label: l10n.stickerPanelAddDescription,
                      color: tokens.starkWhite,
                      onTap: () {
                        Navigator.pop(dialogContext);
                        _handleAddDescription(meta);
                      },
                    ),
                    _menuRow(
                      tokens: tokens,
                      icon: Icons.delete_outline_rounded,
                      label: l10n.stickerPanelDelete,
                      color: Colors.red.shade300,
                      onTap: () {
                        Navigator.pop(dialogContext);
                        _handleDelete(meta);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menuRow({
    required GlassTokens tokens,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final stickers = _stickers;
    final l10n = context.l10n;
    final recent = _recentItems;

    Widget body;
    if (stickers == null) {
      body = const Center(
          child: PhigitalLoadingWidget(size: 24, showShadows: false));
    } else if (stickers.isEmpty && _packs.isEmpty && recent.isEmpty) {
      body = _buildEmptyState(tokens);
    } else {
      body = CustomScrollView(
        controller: _scroll,
        slivers: [
          if (recent.isNotEmpty) ...[
            _header(tokens, 'recent', l10n.stickerPanelRecent),
            _grid(recent.length, (i) {
              final m = recent[i];
              return m is SavedStickerMeta
                  ? _StickerTile(
                      key: ValueKey('r${m.id}'),
                      bytes: _bytesFor(m),
                      onTap: () => _handleTap(m),
                      onLongPress: (pos) => _showTileMenu(m, pos),
                    )
                  : _StickerTile(
                      key: ValueKey('rp${(m as StickerPackItemMeta).id}'),
                      bytes: _packBytesFor(m),
                      onTap: () => _sendPackSticker(m),
                      onLongPress: (_) {},
                    );
            }),
          ],
          _header(tokens, 'saved', l10n.stickerPackSavedTab),
          if (stickers.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  l10n.stickerPanelEmptyBody,
                  style: TextStyle(
                      fontSize: 12, height: 1.4, color: tokens.textDim),
                ),
              ),
            )
          else
            _grid(stickers.length, (i) {
              final meta = stickers[i];
              return _StickerTile(
                key: ValueKey(meta.id),
                bytes: _bytesFor(meta),
                onTap: () => _handleTap(meta),
                onLongPress: (pos) => _showTileMenu(meta, pos),
              );
            }),
          for (final pack in _packs) ...[
            _header(tokens, 'pack:${pack.id}', pack.name),
            _grid(_packItems[pack.id]?.length ?? 0, (i) {
              final meta = _packItems[pack.id]![i];
              return _StickerTile(
                key: ValueKey('p${meta.id}'),
                bytes: _packBytesFor(meta),
                onTap: () => _sendPackSticker(meta),
                onLongPress: (_) {},
              );
            }),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: SizedBox(
                  height: 44,
                  child: TextButton.icon(
                    onPressed: () => _confirmRemovePack(pack),
                    icon: Icon(Icons.delete_outline_rounded,
                        size: 18, color: Colors.red.shade300),
                    label: Text(
                      l10n.stickerPackRemoveButton,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: Colors.red.shade300,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      backgroundColor: tokens.surfaceElevated,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ),
            ),
          ],
          // Room so the last block can reach the top and light its tab.
          SliverToBoxAdapter(child: SizedBox(height: widget.height * 0.5)),
        ],
      );
    }

    return SizedBox(
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.background,
          border: Border(top: BorderSide(color: tokens.borderSubtle, width: 1)),
        ),
        child: Column(
          children: [
            Expanded(child: body),
            if (stickers != null && (_packs.isNotEmpty || recent.isNotEmpty))
              _buildTabs(tokens, recent),
          ],
        ),
      ),
    );
  }

  Widget _header(GlassTokens tokens, String block, String title) {
    return SliverToBoxAdapter(
      child: Padding(
        key: _keyFor(block),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Text(
          title.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'SpaceGrotesk',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: tokens.textDim,
          ),
        ),
      ),
    );
  }

  Widget _grid(int count, Widget Function(int) tile) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 1,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => tile(i),
          childCount: count,
        ),
      ),
    );
  }

  /// One tab per block: recent, saved, then each pack (its first sticker).
  /// A tab jumps to its block; the block at the top is lit.
  Widget _buildTabs(GlassTokens tokens, List<Object> recent) {
    Widget tab({
      required String block,
      required Widget child,
      required String tooltip,
    }) {
      final selected = _current == block;
      return Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: () => _jumpTo(block),
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 44,
            height: 36,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: selected ? tokens.borderSubtle : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: child,
          ),
        ),
      );
    }

    return Container(
      height: 44,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.borderSubtle, width: 1)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        children: [
          if (recent.isNotEmpty)
            tab(
              block: 'recent',
              tooltip: context.l10n.stickerPanelRecent,
              child: Center(
                  child: Icon(Icons.history_rounded,
                      size: 20, color: tokens.textDim)),
            ),
          tab(
            block: 'saved',
            tooltip: context.l10n.stickerPackSavedTab,
            child: Center(child: StickerIcon(size: 20, color: tokens.textDim)),
          ),
          for (final pack in _packs)
            tab(
              block: 'pack:${pack.id}',
              tooltip: pack.name,
              child: (_packItems[pack.id]?.isEmpty ?? true)
                  ? const SizedBox.shrink()
                  : FutureBuilder<Uint8List?>(
                      future: _packBytesFor(_packItems[pack.id]!.first),
                      builder: (context, snap) => snap.data == null
                          ? const SizedBox.shrink()
                          : Image.memory(snap.data!,
                              fit: BoxFit.contain, gaplessPlayback: true),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(GlassTokens tokens) {
    // Deliberately explains the acquisition path: on Windows/Web there is no
    // keyboard sticker tray, so receiving one and holding it is the ONLY way
    // to get a first sticker.
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StickerIcon(size: 40, color: tokens.textDim),
            const SizedBox(height: 14),
            Text(
              context.l10n.stickerPanelEmptyTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: tokens.starkWhite,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.stickerPanelEmptyBody,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 12,
                height: 1.4,
                color: tokens.textDim,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One gallery cell. Renders the sticker on transparency (no bubble, no fill) —
/// the alpha is the shape, same as in the conversation.
class _StickerTile extends StatelessWidget {
  final Future<Uint8List?> bytes;
  final VoidCallback onTap;
  final ValueChanged<Offset> onLongPress;

  const _StickerTile({
    super.key,
    required this.bytes,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPressStart: (details) => onLongPress(details.globalPosition),
      behavior: HitTestBehavior.opaque,
      child: FutureBuilder<Uint8List?>(
        future: bytes,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) return const SizedBox.shrink();
          return Image.memory(
            data,
            fit: BoxFit.contain,
            // Animated GIF/WebP stickers animate natively here, exactly as
            // they do in the message list.
            gaplessPlayback: true,
          );
        },
      ),
    );
  }
}
