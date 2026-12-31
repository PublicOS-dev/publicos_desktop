import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show
        GestureBinding,
        PointerDeviceKind,
        PointerScaleEvent,
        PointerScrollEvent,
        PointerSignalEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_desktop/widgets/messages/image_edit.dart';
import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/tappable_media.dart';

/// One staged file, as the editor gets it.
class ImageEditorItem {
  /// The file before any edit, and what was done to it so far.
  final Uint8List original;
  final String mimeType;
  final ImageEdit edit;

  /// What the composer shows now: [original] with [edit] drawn into it.
  final Uint8List shown;
  final String filename;
  final bool isVideo;
  final String heroTag;

  const ImageEditorItem({
    required this.original,
    required this.mimeType,
    this.edit = const ImageEdit(),
    required this.shown,
    required this.filename,
    this.isVideo = false,
    required this.heroTag,
  });
}

/// A picture that changed: [bytes] is the new file. Back at no edits, [bytes]
/// is the original itself.
class ImageEditorResult {
  final Uint8List bytes;
  final String mimeType;
  final ImageEdit edit;
  const ImageEditorResult(this.bytes, this.mimeType, this.edit);
}

enum _Tool { none, crop, draw, text }

/// The staged pictures, full screen, one per page: crop, turn, draw, write,
/// with the composer's own text field and Send under them.
///
/// Leaving keeps the edits; undo and Reset take them back. A tool that is on
/// owns the drag, so pages turn only while none is. Two fingers (or the wheel)
/// zoom under any tool but crop; zoomed in, one finger moves the picture.
///
/// Twin in both apps: only the imports differ.
class ImageEditorPage extends StatefulWidget {
  final List<ImageEditorItem> items;
  final int initialIndex;

  /// The composer's own controller: what is written here is written there.
  final TextEditingController caption;

  /// Gets the pictures that changed, by index, before the page closes.
  final Future<void> Function(Map<int, ImageEditorResult>) onApply;

  /// Runs after the page closed through Send.
  final VoidCallback onSend;

  /// A computer: Enter sends, and arrows turn the pages.
  final bool desktop;

  const ImageEditorPage({
    super.key,
    required this.items,
    this.initialIndex = 0,
    required this.caption,
    required this.onApply,
    required this.onSend,
    this.desktop = false,
  });

  static Route<void> route(ImageEditorPage page) => PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => page,
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      );

  @override
  State<ImageEditorPage> createState() => _ImageEditorPageState();
}

class _ImageEditorPageState extends State<ImageEditorPage> {
  static const List<Color> _colors = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFFF453A),
    Color(0xFFFF9F0A),
    Color(0xFFFFD60A),
    Color(0xFF32D74B),
    Color(0xFF0A84FF),
    Color(0xFFBF5AF2),
  ];

  /// Pen widths on screen.
  static const List<double> _pens = [4, 9, 18];

  late int _index = widget.initialIndex;
  late final PageController _pages = PageController(initialPage: _index);
  late final List<ImageEdit> _edits = [for (final i in widget.items) i.edit];
  late final List<List<ImageEdit>> _undo = [for (final _ in widget.items) []];

  /// Null until the page has read its picture.
  late final List<bool?> _editable = [
    for (final i in widget.items) i.isVideo ? false : null,
  ];

  _Tool _tool = _Tool.none;
  Color _color = _colors[2];
  int _pen = 1;
  bool _plate = false;
  int? _selected; // the text box in hand, on the page in view
  bool _saving = false;
  bool _zoomed = false; // the page in view: its drag moves it, not the pages

  // Writing a text box: a field over the picture. [_typingNew] is a new
  // one, [_typingIndex] the one being changed.
  bool _typing = false;
  int? _typingIndex;
  ImageTextBox? _typingNew;
  final TextEditingController _typed = TextEditingController();
  final FocusNode _typedFocus = FocusNode();
  final FocusNode _captionFocus = FocusNode();
  final FocusNode _pageFocus = FocusNode();

  ImageEdit get _edit => _edits[_index];
  bool get _canEdit => _editable[_index] == true && !_saving;

  @override
  void dispose() {
    _pages.dispose();
    _typed.dispose();
    _typedFocus.dispose();
    _captionFocus.dispose();
    _pageFocus.dispose();
    super.dispose();
  }

  // ---- edits -----------------------------------------------------------

  /// Remember the page as it is, before a change.
  void _checkpoint() => _undo[_index].add(_edit);

  void _set(ImageEdit e) => setState(() => _edits[_index] = e);

  void _change(ImageEdit e) {
    _checkpoint();
    _set(e);
  }

  void _undoOne() {
    if (_undo[_index].isEmpty) return;
    setState(() {
      _edits[_index] = _undo[_index].removeLast();
      _selected = null;
    });
  }

  void _pickTool(_Tool t) {
    if (!_canEdit) return;
    _captionFocus.unfocus();
    setState(() {
      _tool = t;
      _selected = null;
    });
  }

  void _pickColor(Color c) {
    setState(() => _color = c);
    _restyleSelected();
  }

  void _togglePlate() {
    setState(() => _plate = !_plate);
    _restyleSelected();
  }

  void _restyleSelected() {
    final i = _selected;
    if (_typing || i == null) return;
    _change(_edit.withText(
        i, _edit.texts[i].copyWith(color: _color, plate: _plate)));
  }

  void _select(int? i) {
    setState(() {
      _selected = i;
      if (i != null) {
        _tool = _Tool.text;
        _color = _edit.texts[i].color;
        _plate = _edit.texts[i].plate;
      }
    });
  }

  void _write({int? index, ImageTextBox? fresh}) {
    _typed.text = index == null ? '' : _edit.texts[index].text;
    _typed.selection = TextSelection.collapsed(offset: _typed.text.length);
    setState(() {
      _typing = true;
      _typingIndex = index;
      _typingNew = fresh;
    });
    _typedFocus.requestFocus();
  }

  void _endWriting() {
    if (!_typing) return;
    final text = _typed.text.trim();
    final i = _typingIndex;
    final fresh = _typingNew;
    _typedFocus.unfocus();
    setState(() {
      _typing = false;
      _typingIndex = null;
      _typingNew = null;
    });
    if (i != null) {
      if (text.isEmpty) {
        _removeText(i);
      } else {
        _change(_edit.withText(
            i,
            _edit.texts[i]
                .copyWith(text: text, color: _color, plate: _plate)));
      }
    } else if (fresh != null && text.isNotEmpty) {
      _change(_edit.withTexts([
        ..._edit.texts,
        fresh.copyWith(text: text, color: _color, plate: _plate),
      ]));
      setState(() => _selected = _edit.texts.length - 1);
    }
  }

  void _removeText(int i) {
    _change(_edit.withTexts([..._edit.texts]..removeAt(i)));
    setState(() => _selected = null);
  }

  // ---- leaving ---------------------------------------------------------

  Future<void> _leave({bool send = false}) async {
    if (_saving) return;
    _endWriting();
    _captionFocus.unfocus();
    setState(() {
      _tool = _Tool.none;
      _selected = null;
      _saving = true;
    });
    final changed = <int, ImageEditorResult>{};
    var failed = false;
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final edit = _edits[i];
      if (identical(edit, item.edit)) continue;
      if (edit.isEmpty) {
        if (item.edit.isEmpty) continue;
        changed[i] = ImageEditorResult(item.original, item.mimeType, edit);
        continue;
      }
      try {
        final out = await renderImageEdit(item.original, item.mimeType, edit);
        if (out == null) throw StateError('picture could not be read');
        changed[i] = ImageEditorResult(out.bytes, out.mimeType, edit);
      } catch (e) {
        debugPrint('[image-editor] page $i failed: $e');
        failed = true;
      }
    }
    if (!mounted) return;
    if (failed) {
      // Stay: sending now would send the picture without its edits.
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.imageEditorFailed)));
      return;
    }
    if (changed.isNotEmpty) await widget.onApply(changed);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (send) widget.onSend();
  }

  /// Back, Escape: one step out at a time.
  void _back() {
    if (_typing) {
      _endWriting();
    } else if (_tool != _Tool.none) {
      _pickNone();
    } else {
      _leave();
    }
  }

  void _pickNone() => setState(() {
        _tool = _Tool.none;
        _selected = null;
      });

  void _turnPage(int by) {
    final to = _index + by;
    if (_tool != _Tool.none || _saving) return;
    if (to < 0 || to >= widget.items.length) return;
    _pages.animateToPage(to,
        duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _back();
      return KeyEventResult.handled;
    }
    if (widget.desktop &&
        _captionFocus.hasFocus &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !widget.caption.value.composing.isValid) {
      _leave(send: true);
      return KeyEventResult.handled;
    }
    // The rest is for the picture, not for a field being written in.
    if (_captionFocus.hasFocus || _typing) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _turnPage(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _turnPage(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyZ &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed)) {
      _undoOne();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace) &&
        _selected != null) {
      _removeText(_selected!);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- screen ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // Dark whatever the app's theme, like the viewer.
    return Theme(
      data: Theme.of(context).copyWith(extensions: const [GlassTokens.dark]),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Focus(
          focusNode: _pageFocus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Scaffold(
            backgroundColor: Colors.black.withValues(alpha: 0.96),
            body: SafeArea(
              child: Column(
                children: [
                  _topRow(),
                  Expanded(child: _stage()),
                  SizedBox(height: 56, child: _toolRow()),
                  _captionRow(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topRow() {
    final many = widget.items.length > 1;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 4),
          IconButton(
            color: Colors.white,
            icon: const Icon(Icons.arrow_back),
            tooltip: context.l10n.mediaOverlayBack,
            onPressed: _saving ? null : () => _leave(),
          ),
          Expanded(
            child: many
                ? Text(
                    '${_index + 1} / ${widget.items.length}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          IconButton(
            color: Colors.white,
            disabledColor: Colors.white24,
            icon: const Icon(Icons.undo_rounded),
            tooltip: context.l10n.imageEditorUndo,
            onPressed: _saving || _typing || _undo[_index].isEmpty
                ? null
                : _undoOne,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _stage() {
    final many = widget.items.length > 1;
    return Stack(
      children: [
        Positioned.fill(
          child: ScrollConfiguration(
            // A mouse drags the pages too.
            behavior: ScrollConfiguration.of(context).copyWith(
              scrollbars: false,
              dragDevices: PointerDeviceKind.values.toSet(),
            ),
            child: PageView.builder(
              controller: _pages,
              physics: _tool == _Tool.none && !_saving && !_zoomed && many
                  ? const PageScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              itemCount: widget.items.length,
              onPageChanged: (i) => setState(() {
                _index = i;
                _selected = null;
                _zoomed = false;
              }),
              itemBuilder: (_, i) => _page(i),
            ),
          ),
        ),
        if (widget.desktop && many && _tool == _Tool.none) ...[
          if (_index > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: _arrow(Icons.chevron_left_rounded, -1),
            ),
          if (_index < widget.items.length - 1)
            Align(
              alignment: Alignment.centerRight,
              child: _arrow(Icons.chevron_right_rounded, 1),
            ),
        ],
        if (_typing) Positioned.fill(child: _writing()),
        if (_saving)
          const Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: PhigitalLoadingWidget(size: 32, showShadows: false),
              ),
            ),
          ),
      ],
    );
  }

  Widget _arrow(IconData icon, int by) => Padding(
        padding: const EdgeInsets.all(12),
        child: IconButton(
          style: IconButton.styleFrom(
              backgroundColor: Colors.black54, foregroundColor: Colors.white),
          icon: Icon(icon),
          onPressed: () => _turnPage(by),
        ),
      );

  Widget _page(int i) {
    final item = widget.items[i];
    final current = i == _index;
    if (item.isVideo) {
      return HeroMode(
        enabled: current,
        child: current
            ? TappableMedia(
                videoBytes: item.shown,
                filename: item.filename,
                heroTag: item.heroTag,
                fit: BoxFit.contain,
                showExpandButton: false,
              )
            : const SizedBox.expand(),
      );
    }
    return HeroMode(
      enabled: current,
      child: Hero(
        tag: item.heroTag,
        child: _EditStage(
          key: ValueKey(i),
          item: item,
          edit: _edits[i],
          tool: current ? _tool : _Tool.none,
          selected: current ? _selected : null,
          hidden: current && _typing ? _typingIndex : null,
          color: _color,
          penWidth: _pens[_pen],
          onReady: (ok) => setState(() => _editable[i] = ok),
          onCheckpoint: _checkpoint,
          onEdit: _set,
          onStroke: (s) => _change(_edit.withStroke(s)),
          onSelect: _select,
          onWrite: _write,
          onRemoveText: _removeText,
          onTapIdle: _captionFocus.unfocus,
          onZoomed: (z) {
            if (current && z != _zoomed) setState(() => _zoomed = z);
          },
        ),
      ),
    );
  }

  Widget _writing() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _endWriting,
        child: Container(
          color: Colors.black54,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: ImageTextBox.maxWidth),
            padding: ImageTextBox.padding,
            decoration: BoxDecoration(
              color: _plate ? _color : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: IntrinsicWidth(
              child: TextField(
                controller: _typed,
                focusNode: _typedFocus,
                maxLines: null,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                cursorColor: ImageTextBox.styleFor(_color, _plate).color,
                style: ImageTextBox.styleFor(_color, _plate),
                decoration: InputDecoration.collapsed(
                  hintText: context.l10n.imageEditorTextHint,
                  hintStyle: ImageTextBox.styleFor(_color, _plate).copyWith(
                    color: ImageTextBox.styleFor(_color, _plate)
                        .color!
                        .withValues(alpha: 0.5),
                    shadows: const [],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _toolRow() {
    final l10n = context.l10n;
    switch (_tool) {
      case _Tool.none:
        if (_editable[_index] == false && !widget.items[_index].isVideo) {
          return Center(
            child: Text(
              l10n.imageEditorCantEdit,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  fontSize: 12,
                  color: Colors.white60),
            ),
          );
        }
        if (widget.items[_index].isVideo) return const SizedBox.shrink();
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _toolButton(Icons.crop_rounded, l10n.imageEditorCrop,
                () => _pickTool(_Tool.crop)),
            _toolButton(
                Icons.rotate_90_degrees_cw_outlined, l10n.imageEditorRotate, _turn),
            _toolButton(Icons.brush_outlined, l10n.imageEditorDraw,
                () => _pickTool(_Tool.draw)),
            _toolButton(Icons.title_rounded, l10n.imageEditorText,
                () => _pickTool(_Tool.text)),
          ],
        );
      case _Tool.crop:
        return Row(
          children: [
            const SizedBox(width: 8),
            TextButton(
              onPressed: _edit.crop == null
                  ? null
                  : () => _change(_edit.withCrop(null)),
              style: _textButton,
              child: Text(l10n.imageEditorReset),
            ),
            Expanded(
              child: Center(
                child: _toolButton(Icons.rotate_90_degrees_cw_outlined,
                    l10n.imageEditorRotate, _turn),
              ),
            ),
            _done(),
          ],
        );
      case _Tool.draw:
        return Row(
          children: [
            const SizedBox(width: 8),
            _roundButton(
              tooltip: l10n.imageEditorPenSize,
              onTap: () => setState(() => _pen = (_pen + 1) % _pens.length),
              child: Container(
                width: _pens[_pen],
                height: _pens[_pen],
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
              ),
            ),
            Expanded(child: _swatches()),
            _done(),
          ],
        );
      case _Tool.text:
        return Row(
          children: [
            const SizedBox(width: 8),
            _roundButton(
              tooltip: l10n.imageEditorTextPlate,
              onTap: _togglePlate,
              child: Icon(
                _plate
                    ? Icons.font_download_rounded
                    : Icons.font_download_outlined,
                size: 22,
                color: Colors.white,
              ),
            ),
            Expanded(child: _swatches()),
            _done(),
          ],
        );
    }
  }

  void _turn() {
    if (_canEdit) _change(_edit.withTurns(_edit.turns + 1));
  }

  static final ButtonStyle _textButton = TextButton.styleFrom(
    foregroundColor: Colors.white,
    disabledForegroundColor: Colors.white24,
    textStyle: const TextStyle(
        fontFamily: 'SpaceGrotesk', fontSize: 14, fontWeight: FontWeight.w700),
  );

  /// Ends the writing first, then the tool.
  Widget _done() => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: TextButton(
          onPressed: _typing ? _endWriting : _pickNone,
          style: _textButton,
          child: Text(context.l10n.imageEditorDone),
        ),
      );

  Widget _toolButton(IconData icon, String label, VoidCallback onTap) {
    final color = _canEdit ? Colors.white : Colors.white24;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _canEdit ? onTap : null,
      child: SizedBox(
        width: 76,
        height: 52,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontFamily: 'SpaceGrotesk',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color),
            ),
          ],
        ),
      ),
    );
  }

  Widget _roundButton({
    required String tooltip,
    required VoidCallback onTap,
    required Widget child,
  }) =>
      Tooltip(
        message: tooltip,
        child: InkResponse(
          radius: 22,
          onTap: onTap,
          child: SizedBox(width: 40, height: 40, child: Center(child: child)),
        ),
      );

  Widget _swatches() => Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in _colors)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _pickColor(c),
                  child: SizedBox(
                    width: 28, // eight fit a 360 px phone
                    height: 40,
                    child: Center(
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c == _color ? Colors.white : Colors.white30,
                            width: c == _color ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

  /// The composer's field and Send, as they are under the chat.
  Widget _captionRow() {
    const tokens = GlassTokens.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Material(
              color: tokens.glassFillHover,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: TextField(
                controller: widget.caption,
                focusNode: _captionFocus,
                enabled: !_saving && !_typing,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                cursorColor: tokens.connectedAccent,
                decoration: InputDecoration(
                  hintText: context.l10n.messageInputHintAddDescription,
                  filled: false,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintStyle: TextStyle(
                      fontFamily: 'SpaceGrotesk',
                      color: tokens.textDim,
                      fontSize: 14),
                ),
                style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    color: tokens.starkWhite,
                    fontSize: 14),
              ),
            ),
          ),
          InkResponse(
            radius: 22,
            onTap: _saving ? null : () => _leave(send: true),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 9, 12),
              child: Icon(Icons.send_rounded,
                  size: 20,
                  color: _saving ? tokens.textDim : tokens.connectedAccent),
            ),
          ),
        ],
      ),
    );
  }
}

/// One picture and what the hand does on it.
class _EditStage extends StatefulWidget {
  final ImageEditorItem item;
  final ImageEdit edit;
  final _Tool tool;
  final int? selected;

  /// The text being written again: the field shows it, so the picture does not.
  final int? hidden;
  final Color color;
  final double penWidth;
  final ValueChanged<bool> onReady;
  final VoidCallback onCheckpoint;
  final ValueChanged<ImageEdit> onEdit;
  final ValueChanged<ImageStroke> onStroke;
  final ValueChanged<int?> onSelect;
  final void Function({int? index, ImageTextBox? fresh}) onWrite;
  final ValueChanged<int> onRemoveText;
  final VoidCallback onTapIdle;
  final ValueChanged<bool> onZoomed;

  const _EditStage({
    super.key,
    required this.item,
    required this.edit,
    required this.tool,
    required this.selected,
    required this.hidden,
    required this.color,
    required this.penWidth,
    required this.onReady,
    required this.onCheckpoint,
    required this.onEdit,
    required this.onStroke,
    required this.onSelect,
    required this.onWrite,
    required this.onRemoveText,
    required this.onTapIdle,
    required this.onZoomed,
  });

  @override
  State<_EditStage> createState() => _EditStageState();
}

class _EditStageState extends State<_EditStage> {
  static const double _inset = 16; // so the crop's corners can be reached
  static const double _reach = 28; // how near a finger has to land
  static const double _minCrop = 48;
  static const double _tapSlop = 10;

  ui.Image? _image;
  bool _read = false;
  late ImageEditView _view;

  // The drag under way. Raw pointers, not gesture recognizers: those wait for
  // 36 px before they start, which eats the first part of every line.
  final Map<int, Offset> _down = {};
  Offset _start = Offset.zero;
  bool _moved = false;
  bool _checked = false; // this drag already has its undo step
  List<Offset>? _line;
  final ValueNotifier<int> _lineTick = ValueNotifier(0);
  _Grab? _grab;

  static const double _maxZoom = 6;
  double _zoom = 1;
  Offset _pan = Offset.zero;

  // Two fingers zooming: how it was when the second one landed.
  ({double zoom, Offset pan, Offset focal, double span})? _pinch;

  /// Keep the picture over the box: no gap opens at a side it can cover.
  Offset _keepIn(Offset pan, double zoom) {
    final v = _view.visible;
    final odd = _view.turns.isOdd;
    final s = _view.fit * zoom;
    final x = math.max(
        0.0, ((odd ? v.height : v.width) * s - _view.box.width) / 2);
    final y = math.max(
        0.0, ((odd ? v.width : v.height) * s - _view.box.height) / 2);
    return Offset(pan.dx.clamp(-x, x), pan.dy.clamp(-y, y));
  }

  /// Zoom so that what was under [from] (at [zoom0], [pan0]) is under [to].
  void _zoomTo(double zoom, Offset from, Offset to,
      {double? zoom0, Offset? pan0}) {
    final z = zoom.clamp(1.0, _maxZoom);
    final c = _view.box.center(Offset.zero);
    final pan = to - c - (from - c - (pan0 ?? _pan)) * (z / (zoom0 ?? _zoom));
    setState(() {
      _pan = _keepIn(pan, z);
      _zoom = z;
    });
    widget.onZoomed(z > 1.01);
  }

  void _startPinch(Offset focal, double span) =>
      _pinch = (zoom: _zoom, pan: _pan, focal: focal, span: math.max(1, span));

  void _doPinch(Offset focal, double span) {
    final p = _pinch!;
    _zoomTo(p.zoom * span / p.span, p.focal, focal,
        zoom0: p.zoom, pan0: p.pan);
  }

  void _onSignal(PointerSignalEvent e) {
    final double by;
    if (e is PointerScrollEvent && e.scrollDelta.dy != 0) {
      by = math.exp(-e.scrollDelta.dy / 400);
    } else if (e is PointerScaleEvent) {
      by = e.scale;
    } else {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
        e, (_) => _zoomTo(_zoom * by, e.localPosition, e.localPosition));
  }

  @override
  void initState() {
    super.initState();
    decodeForEdit(widget.item.original).then((image) {
      if (!mounted) {
        image?.dispose();
        return;
      }
      setState(() {
        _image = image;
        _read = true;
      });
      widget.onReady(image != null);
    });
  }

  @override
  void didUpdateWidget(covariant _EditStage old) {
    super.didUpdateWidget(old);
    if (old.tool != widget.tool) {
      _line = null;
      _grab = null;
      _pinch = null;
    }
    // Another shape, or the whole picture for the crop's frame: from the start.
    if (_zoom != 1 &&
        ((old.tool != widget.tool && widget.tool == _Tool.crop) ||
            old.edit.turns != widget.edit.turns ||
            old.edit.crop != widget.edit.crop)) {
      _zoom = 1;
      _pan = Offset.zero;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onZoomed(_zoom > 1.01);
      });
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    _lineTick.dispose();
    super.dispose();
  }

  Rect get _full => Rect.fromLTWH(
      0, 0, _image!.width.toDouble(), _image!.height.toDouble());

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      // Being read, or it can't be edited (it moves): shown as it is.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTapIdle,
        child: Padding(
          padding: const EdgeInsets.all(_inset),
          child: SizedBox.expand(
            child: Image.memory(
              widget.item.shown,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _read
                  ? const Icon(Icons.broken_image,
                      size: 48, color: Colors.white38)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(_inset),
      child: LayoutBuilder(builder: (context, box) {
        // The keyboard can leave next to nothing; the view needs some size.
        final size = Size(
            math.max(1, box.maxWidth), math.max(1, box.maxHeight));
        final cropping = widget.tool == _Tool.crop;
        _view = ImageEditView(
          visible: cropping ? _full : (widget.edit.crop ?? _full),
          turns: widget.edit.turns,
          box: size,
          zoom: _zoom,
          pan: _pan,
        );
        // The box changes under a zoomed picture when the keyboard comes up.
        final kept = _keepIn(_pan, _zoom);
        if (kept != _pan) {
          _pan = kept;
          _view = ImageEditView(
            visible: _view.visible,
            turns: _view.turns,
            box: size,
            zoom: _zoom,
            pan: _pan,
          );
        }
        final picture = RepaintBoundary(
          child: CustomPaint(
            size: size,
            painter: _StagePainter(
              image: image,
              edit: widget.hidden == null
                  ? widget.edit
                  : widget.edit.withTexts(
                      [...widget.edit.texts]..removeAt(widget.hidden!)),
              view: _view,
            ),
            foregroundPainter: _HandsPainter(
              view: _view,
              crop: cropping ? (widget.edit.crop ?? _full) : null,
              text: widget.selected != null && widget.hidden == null
                  ? widget.edit.texts[widget.selected!]
                  : null,
              line: () => _line,
              color: widget.color,
              width: widget.penWidth,
              tick: _lineTick,
            ),
          ),
        );
        if (widget.tool == _Tool.none) {
          // At the fit, one finger sideways is the pages': their drag starts
          // sooner than this one.
          return Listener(
            onPointerSignal: _onSignal,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                widget.onTapIdle();
                final i = _textAt(d.localPosition);
                if (i != null) widget.onSelect(i);
              },
              onDoubleTapDown: (d) => _start = d.localPosition,
              onDoubleTap: () => _zoomTo(_zoom > 1.01 ? 1 : 2.5, _start, _start),
              onScaleStart: (d) => _startPinch(d.localFocalPoint, 1),
              onScaleUpdate: (d) => _doPinch(d.localFocalPoint, d.scale),
              onScaleEnd: (_) => _pinch = null,
              child: picture,
            ),
          );
        }
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          onPointerSignal: cropping ? null : _onSignal,
          child: picture,
        );
      }),
    );
  }

  int? _textAt(Offset at) {
    final p = _view.toImage(at);
    for (var i = widget.edit.texts.length - 1; i >= 0; i--) {
      if (widget.edit.texts[i].contains(p, slack: 8 / _view.scale)) return i;
    }
    return null;
  }

  void _onDown(PointerDownEvent e) {
    _down[e.pointer] = e.localPosition;
    if (_down.length == 2) return _onSecond(e);
    if (_down.length > 1) return;
    _start = e.localPosition;
    _moved = false;
    _checked = false;
    _grab = null;
    switch (widget.tool) {
      case _Tool.none:
        break;
      case _Tool.draw:
        _line = [_view.toImage(e.localPosition)];
        _lineTick.value++;
      case _Tool.crop:
        _grab = _grabCrop(e.localPosition);
      case _Tool.text:
        _grab = _grabText(e.localPosition);
    }
  }

  /// A second finger on a text box in hand sizes and turns it; anywhere else
  /// it zooms, and the line the first one began is dropped.
  void _onSecond(PointerDownEvent e) {
    final g = _grab;
    if (widget.tool == _Tool.crop) return;
    if (g == null || g.text == null) {
      _line = null;
      _lineTick.value++;
      _moved = true; // never a tap
      final [a, b] = _down.values.toList();
      _startPinch((a + b) / 2, (a - b).distance);
      return;
    }
    if (g.index != widget.selected) widget.onSelect(g.index);
    final first = _down.entries.firstWhere((x) => x.key != e.pointer);
    _grab = _Grab.turn(
      index: g.index!,
      text: widget.edit.texts[g.index!],
      anchor: first.value,
      from: e.localPosition,
      anchorPointer: first.key,
    );
    _moved = true; // never a tap
  }

  void _onMove(PointerMoveEvent e) {
    if (!_down.containsKey(e.pointer)) return;
    _down[e.pointer] = e.localPosition;
    final at = e.localPosition;
    if (_pinch != null) {
      if (_down.length < 2) return; // the finger left over does nothing more
      final two = _down.values.take(2).toList();
      _doPinch((two[0] + two[1]) / 2, (two[0] - two[1]).distance);
      return;
    }
    if (_line != null) {
      if (_down.keys.first != e.pointer) return;
      final p = _view.toImage(at);
      if ((p - _line!.last).distance * _view.scale < 2) return;
      _line!.add(p);
      _lineTick.value++;
      return;
    }
    if (!_moved && (at - _start).distance < _tapSlop) return;
    _moved = true;
    final g = _grab;
    if (g == null) {
      if (widget.tool == _Tool.text && _zoom > 1 && _down.length == 1) {
        setState(() => _pan = _keepIn(_pan + e.localDelta, _zoom));
      }
      return;
    }
    if (g.kind != _GrabKind.turn && _down.keys.first != e.pointer) return;
    if (!_checked) {
      _checked = true;
      widget.onCheckpoint();
    }
    switch (g.kind) {
      case _GrabKind.crop:
        final r = _dragCrop(g, at - _start);
        widget.onEdit(widget.edit.withCrop(r));
      case _GrabKind.move:
        if (g.index != widget.selected) widget.onSelect(g.index);
        widget.onEdit(widget.edit.withText(
          g.index!,
          g.text!.copyWith(
              center: _clampToView(
                  _view.toImage(_view.toScreen(g.text!.center) + at - _start))),
        ));
      case _GrabKind.turn:
        // One finger on the handle turns around the box's middle; two fingers
        // turn around each other.
        final anchor = g.anchorPointer == null
            ? g.anchor!
            : (_down[g.anchorPointer] ?? g.anchor!);
        final Offset tip;
        if (g.anchorPointer == null) {
          tip = at;
        } else {
          tip = _down.entries
              .firstWhere((x) => x.key != g.anchorPointer,
                  orElse: () => MapEntry(-1, g.from!))
              .value;
        }
        final v0 = g.from! - g.anchor!;
        final v = tip - anchor;
        if (v0.distance < 1 || v.distance < 1) return;
        // Up to ten times a new text's size, down to one written at full zoom.
        final scale = (g.text!.scale * v.distance / v0.distance)
            .clamp(0.15 / _view.fit, 10 / _view.fit);
        var angle = g.text!.angle + v.direction - v0.direction;
        // Straight, when it is nearly straight.
        final quarter = (angle / (math.pi / 2)).roundToDouble() * (math.pi / 2);
        if ((angle - quarter).abs() < 0.08) angle = quarter;
        widget.onEdit(widget.edit.withText(
            g.index!, g.text!.copyWith(scale: scale, angle: angle)));
    }
  }

  void _onUp(PointerUpEvent e) {
    final first = _down.isNotEmpty && _down.keys.first == e.pointer;
    _down.remove(e.pointer);
    if (_pinch != null) {
      if (_down.isEmpty) _pinch = null;
      return;
    }
    final line = _line;
    if (line != null) {
      if (!first) return;
      _line = null;
      widget.onStroke(
          ImageStroke(line, widget.color, widget.penWidth / _view.scale));
      return;
    }
    if (_down.isNotEmpty) {
      _grab = null; // one finger of two is up: the other does nothing more
      return;
    }
    final g = _grab;
    _grab = null;
    if (_moved) {
      if (g?.kind == _GrabKind.crop) _settleCrop();
      return;
    }
    if (widget.tool == _Tool.text) _tapText(e.localPosition, g);
  }

  void _onCancel(PointerCancelEvent e) {
    _down.remove(e.pointer);
    if (_down.isEmpty) _pinch = null;
    _line = null;
    _grab = null;
    _lineTick.value++;
  }

  void _tapText(Offset at, _Grab? g) {
    final sel = widget.selected;
    if (sel != null) {
      final corner =
          _view.toScreen(widget.edit.texts[sel].cornerAt(const Offset(-1, -1)));
      if ((at - corner).distance < _reach) {
        widget.onRemoveText(sel);
        return;
      }
    }
    final i = _textAt(at);
    if (i == null) {
      if (sel != null) {
        widget.onSelect(null);
        return;
      }
      widget.onWrite(
        fresh: ImageTextBox(
          text: '',
          center: _clampToView(_view.toImage(at)),
          scale: 1 / _view.scale,
          // Upright as the picture is turned now.
          angle: -widget.edit.turns * math.pi / 2,
          color: widget.color,
        ),
      );
    } else if (i == sel) {
      widget.onWrite(index: i);
    } else {
      widget.onSelect(i);
    }
  }

  Offset _clampToView(Offset p) {
    final v = _view.visible;
    return Offset(
        p.dx.clamp(v.left, v.right), p.dy.clamp(v.top, v.bottom));
  }

  _Grab? _grabText(Offset at) {
    final sel = widget.selected;
    if (sel != null && sel < widget.edit.texts.length) {
      final t = widget.edit.texts[sel];
      final handle = _view.toScreen(t.cornerAt(const Offset(1, 1)));
      if ((at - handle).distance < _reach) {
        return _Grab.turn(
            index: sel, text: t, anchor: _view.toScreen(t.center), from: at);
      }
    }
    final i = _textAt(at);
    return i == null ? null : _Grab.move(i, widget.edit.texts[i]);
  }

  _Grab? _grabCrop(Offset at) {
    final r = _view.rectToScreen(widget.edit.crop ?? _full);
    if (!r.inflate(_reach).contains(at)) return null;
    // On a small frame the nearer side wins, so both can be reached.
    final reachX = math.min(_reach, r.width / 3);
    final reachY = math.min(_reach, r.height / 3);
    return _Grab.crop(
      r,
      left: at.dx < r.left + reachX,
      right: at.dx > r.right - reachX,
      top: at.dy < r.top + reachY,
      bottom: at.dy > r.bottom - reachY,
    );
  }

  Rect _dragCrop(_Grab g, Offset by) {
    final all = _view.rectToScreen(_full);
    final r = g.rect!;
    if (!g.left && !g.right && !g.top && !g.bottom) {
      final dx = by.dx.clamp(all.left - r.left, all.right - r.right);
      final dy = by.dy.clamp(all.top - r.top, all.bottom - r.bottom);
      return _view.rectToImage(r.translate(dx, dy)).intersect(_full);
    }
    final minW = math.min(_minCrop, all.width);
    final minH = math.min(_minCrop, all.height);
    double side(double v, double lo, double hi) => v.clamp(lo, math.max(lo, hi));
    return _view
        .rectToImage(Rect.fromLTRB(
          g.left ? side(r.left + by.dx, all.left, r.right - minW) : r.left,
          g.top ? side(r.top + by.dy, all.top, r.bottom - minH) : r.top,
          g.right
              ? math.min(all.right, math.max(r.right + by.dx, r.left + minW))
              : r.right,
          g.bottom
              ? math.min(all.bottom, math.max(r.bottom + by.dy, r.top + minH))
              : r.bottom,
        ))
        .intersect(_full);
  }

  /// A frame back at the picture's edges is no crop at all.
  void _settleCrop() {
    final c = widget.edit.crop;
    if (c == null) return;
    final slack = 1 / _view.scale;
    if ((c.left - _full.left).abs() < slack &&
        (c.top - _full.top).abs() < slack &&
        (c.right - _full.right).abs() < slack &&
        (c.bottom - _full.bottom).abs() < slack) {
      widget.onEdit(widget.edit.withCrop(null));
    }
  }
}

enum _GrabKind { crop, move, turn }

/// What the finger took hold of, as it was at that moment.
class _Grab {
  final _GrabKind kind;
  final int? index;
  final ImageTextBox? text;
  final Offset? anchor;
  final Offset? from;
  final int? anchorPointer;
  final Rect? rect;
  final bool left, right, top, bottom;

  const _Grab.move(int this.index, ImageTextBox this.text)
      : kind = _GrabKind.move,
        anchor = null,
        from = null,
        anchorPointer = null,
        rect = null,
        left = false,
        right = false,
        top = false,
        bottom = false;

  const _Grab.turn({
    required int this.index,
    required ImageTextBox this.text,
    required Offset this.anchor,
    required Offset this.from,
    this.anchorPointer,
  })  : kind = _GrabKind.turn,
        rect = null,
        left = false,
        right = false,
        top = false,
        bottom = false;

  const _Grab.crop(
    Rect this.rect, {
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
  })  : kind = _GrabKind.crop,
        index = null,
        text = null,
        anchor = null,
        from = null,
        anchorPointer = null;
}

/// Where the stage may paint: its box and the empty rim around it.
Rect _room(Size size) =>
    (Offset.zero & size).inflate(_EditStageState._inset);

class _StagePainter extends CustomPainter {
  final ui.Image image;
  final ImageEdit edit;
  final ImageEditView view;
  const _StagePainter(
      {required this.image, required this.edit, required this.view});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(_room(size));
    paintImageEdit(canvas, image, edit, view);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      !identical(old.image, image) ||
      !identical(old.edit, edit) ||
      old.view.visible != view.visible ||
      old.view.turns != view.turns ||
      old.view.zoom != view.zoom ||
      old.view.pan != view.pan ||
      old.view.box != view.box;
}

/// What is only for the hand and never in the file: the crop's frame, the
/// frame of the text in hand, and the line while it is being drawn.
class _HandsPainter extends CustomPainter {
  final ImageEditView view;
  final Rect? crop;
  final ImageTextBox? text;
  final List<Offset>? Function() line;
  final Color color;
  final double width;

  _HandsPainter({
    required this.view,
    required this.crop,
    required this.text,
    required this.line,
    required this.color,
    required this.width,
    required Listenable tick,
  }) : super(repaint: tick);

  static final Paint _thin = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(_room(size));
    final points = line();
    if (points != null) {
      canvas.save();
      canvas.clipRect(view.rectToScreen(view.visible));
      view.apply(canvas);
      ImageStroke(points, color, width / view.scale).paint(canvas);
      canvas.restore();
    }
    if (crop != null) _paintCrop(canvas, view.rectToScreen(crop!));
    if (text != null) _paintText(canvas, text!);
    canvas.restore();
  }

  void _paintCrop(Canvas canvas, Rect r) {
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(view.rectToScreen(view.visible))
        ..addRect(r),
      Paint()..color = const Color(0x99000000),
    );
    final grid = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = r.left + r.width * i / 3;
      final y = r.top + r.height * i / 3;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), grid);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), grid);
    }
    canvas.drawRect(r, _thin);
    final bold = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    const arm = 18.0;
    for (final (c, dx, dy) in [
      (r.topLeft, arm, arm),
      (r.topRight, -arm, arm),
      (r.bottomLeft, arm, -arm),
      (r.bottomRight, -arm, -arm),
    ]) {
      canvas.drawLine(c, c.translate(dx, 0), bold);
      canvas.drawLine(c, c.translate(0, dy), bold);
    }
  }

  void _paintText(Canvas canvas, ImageTextBox t) {
    final corners = [
      for (final c in const [
        Offset(-1, -1),
        Offset(1, -1),
        Offset(1, 1),
        Offset(-1, 1),
      ])
        view.toScreen(t.cornerAt(c)),
    ];
    canvas.drawPath(Path()..addPolygon(corners, true), _thin);
    _knob(canvas, corners[0], Icons.close_rounded);
    _knob(canvas, corners[2], Icons.sync_rounded);
  }

  void _knob(Canvas canvas, Offset at, IconData icon) {
    canvas.drawCircle(at, 12, Paint()..color = Colors.white);
    final p = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: 16,
          color: Colors.black,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
    p.dispose();
  }

  @override
  bool shouldRepaint(_HandsPainter old) => true;
}
