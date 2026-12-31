import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:publicos_desktop/widgets/bounce_toggle_icon.dart';
import 'package:publicos_desktop/widgets/escape_to_close.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/theme_provider.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';
import 'package:publicos_desktop/widgets/fullscreen_overlay.dart';
import 'package:publicos_desktop/widgets/publicos_bytes_video.dart';
import 'package:publicos_desktop/widgets/publicos_video.dart';
import 'package:publicos_desktop/widgets/video_controls_pill.dart';
import 'package:publicos_desktop/widgets/video_url_thumbnail.dart';
import 'package:publicos_desktop/utils/media_mime.dart';
import 'package:zero_cached_image/zero_cached_image.dart';
import 'package:video_player/video_player.dart';
import 'package:zero_cached_video/zero_cached_video.dart';

/// Full-screen media viewer. Dispatches on URL extension or explicit `kind`
/// override: image branch zooms and drags (`_ImageBranch`);
/// video branch uses `PublicOSVideo` with `autoLoadThresholdMb: infinity`
/// (the user already opted in by tapping). Save action (gallery) works for
/// both kinds via `gal`.
enum MediaKind { image, video }

/// One entry of a post's media gallery: the URL the carousel tile shows and
/// the hero tag that tile carries, so the overlay page flies to and from it.
/// Image vs video is decided by the URL extension, like the tile itself.
class MediaGalleryItem {
  final String url;
  final String heroTag;
  const MediaGalleryItem({required this.url, required this.heroTag});
  bool get isVideo => isVideoUrl(url);
}

/// One picture or clip of a conversation, for the overlay's chat mode
/// ([MediaOverlay.chat]). The bytes come on demand ([load]), so a long
/// conversation costs one page of memory, not all of it.
class ChatMediaItem {
  final String heroTag;
  final String filename;
  final bool isVideo;

  /// Already in hand (the item the user tapped): shown at once, so the tile
  /// flies into the picture and not into a loader.
  final Uint8List? bytes;
  final Future<Uint8List?> Function() load;

  /// The sender's icon, name and time, for the top row. Data only.
  final Widget header;

  /// The attachment's description, shown at the bottom. Null = none.
  final String? caption;

  /// The message's bookmark. Null = this message cannot be bookmarked.
  final bool Function()? isBookmarked;
  final VoidCallback? onToggleBookmark;

  /// Closes the overlay and shows the message in its chat. Null = no button.
  final VoidCallback? onShowInConversation;

  const ChatMediaItem({
    required this.heroTag,
    required this.filename,
    required this.isVideo,
    required this.load,
    required this.header,
    this.bytes,
    this.caption,
    this.isBookmarked,
    this.onToggleBookmark,
    this.onShowInConversation,
  });
}

/// What travels with a video from one surface to the next (the playback
/// moment and the current settings, loop or not, muted or not): read off the
/// live player as the user leaves,
/// applied to the next player's start. The inline tile hands one to the
/// focused media screen and to the focused post; the focused media screen
/// hands one back when it closes.
class VideoHandoff {
  final Duration position;
  final bool muted;
  final bool looping;
  const VideoHandoff({
    required this.position,
    required this.muted,
    required this.looping,
  });

  /// The player's state now; null until it is initialized (or once it is
  /// disposed). A clip that ran to the end hands over zero, so the next
  /// player restarts it.
  static VideoHandoff? of(VideoPlayerController c) {
    try {
      final v = c.value;
      if (!v.isInitialized) return null;
      return VideoHandoff(
        position: v.isCompleted ? Duration.zero : v.position,
        muted: v.volume == 0,
        looping: v.isLooping,
      );
    } catch (_) {
      return null;
    }
  }
}

/// What one overlay page shows. Built from the single-item constructor
/// (chat, avatars, a lone tile) or from a [MediaGalleryItem] list.
class _OverlayItem {
  final String? imageUrl;
  final Uint8List? imageData;
  final String? videoUrl;
  final Uint8List? videoBytes;
  final String? filename;
  final String heroTag;
  final ChatMediaItem? chat;
  const _OverlayItem({
    this.imageUrl,
    this.imageData,
    this.videoUrl,
    this.videoBytes,
    this.filename,
    this.chat,
    required this.heroTag,
  });
  MediaKind get kind => ((chat?.isVideo ?? false) || videoUrl != null || videoBytes != null)
      ? MediaKind.video
      : MediaKind.image;
}

class MediaOverlay extends StatefulWidget {
  final String? imageUrl;
  final Uint8List? imageData;
  final String? videoUrl;
  final Uint8List? videoBytes;
  final String? filename;
  final String heroTag;
  final VoidCallback onClose;

  /// A post's whole media list: the overlay pages through it from [initialIndex],
  /// with navigation dots at the bottom, one hero tag per page, and a video
  /// player mounted only on the page being looked at. Null = one item.
  final List<MediaGalleryItem>? gallery;
  final int initialIndex;

  /// The expand handoff (position, mute and loop travel). The video this
  /// overlay opens on starts as
  /// [handoff] says (position, muted, looping), and when the overlay closes
  /// [onVideoHandoff] receives that same video's state, so the inline player
  /// picks it up from there. Null = the player's defaults, report nothing.
  final VideoHandoff? handoff;
  final ValueChanged<VideoHandoff>? onVideoHandoff;

  /// The post's header row, data only (contact icon, display name; fixed, no
  /// '...' or other buttons). Sits under
  /// the back row, above the media, on every page. Null = no row.
  final Widget? header;

  /// A conversation's pictures and clips, oldest first (the newest is the
  /// last page, at the right end): the overlay pages through them from
  /// [initialIndex], each with its sender in the top row, its description at
  /// the bottom, and bookmark / save beside the sender. No dots, no arrows.
  final List<ChatMediaItem>? chat;

  const MediaOverlay({
    super.key,
    this.imageUrl,
    this.imageData,
    this.videoUrl,
    this.videoBytes,
    this.filename,
    this.gallery,
    this.initialIndex = 0,
    this.handoff,
    this.onVideoHandoff,
    this.header,
    this.chat,
    required this.heroTag,
    required this.onClose,
  }) : assert(
         (imageUrl != null ? 1 : 0) +
                 (imageData != null ? 1 : 0) +
                 (videoUrl != null ? 1 : 0) +
                 (videoBytes != null ? 1 : 0) +
                 (gallery != null ? 1 : 0) +
                  (chat != null ? 1 : 0) ==
             1,
         'Provide exactly one of imageUrl, imageData, videoUrl, videoBytes, or gallery.',
       );

  MediaKind get kind => (videoUrl != null || videoBytes != null)
      ? MediaKind.video
      : MediaKind.image;

  @override
  State<MediaOverlay> createState() => _MediaOverlayState();
}

class _MediaOverlayState extends State<MediaOverlay> {
  bool _isSaving = false;
  late final List<_OverlayItem> _items;
  late int _index;
  late final PageController _pages;
  // A zoomed image owns the horizontal drag; the pager yields until it is
  // back at 1:1 (otherwise every pan of a zoomed photo turns the page).
  bool _zoomed = false;

  // The live player of the page on screen: the controls row draws its pill,
  // and when the overlay pops the inline tile resumes where it is (only if
  // it is the page the overlay opened on). Cleared when the page turns; the
  // next page's player reports itself from its own build.
  VideoPlayerController? _video;
  int? _videoIndex;
  bool _controlsDirty = false;

  /// The fixed column (top to bottom: back row, media content, navigation
  /// dots, controls): every page's controls land
  /// on the same line, the dots row is kept even when there is one item, so
  /// the media area is the same size on every page.
  static const double _backRow = 48;
  static const double _dotsRow = 20;
  static const double _dotsGap = 12;
  static const double _controlsRow = 52;
  static const double _bottomPad = 12;

  _OverlayItem get _item => _items[_index];

  // Chat mode: the description has a fixed box on the screen's bottom edge
  // (three lines, kept even when a file has none) and the media stops just
  // above it, so every page's media box is the same size and nothing jumps
  // from one file to the next.
  // Desktop keeps the controls row's space too, as its other pages do.
  static const double _captionBox = 66;
  double _chatInset(EdgeInsets pad) =>
      _captionBox + _bottomPad + pad.bottom + _controlsRow;

  @override
  void initState() {
    super.initState();
    final g = widget.gallery;
    final chat = widget.chat;
    if (chat != null && chat.isNotEmpty) {
      _items = [
        for (final c in chat) _OverlayItem(chat: c, heroTag: c.heroTag),
      ];
      _index = widget.initialIndex.clamp(0, _items.length - 1);
    } else if (g != null && g.isNotEmpty) {
      _items = [
        for (final e in g)
          e.isVideo
              ? _OverlayItem(videoUrl: e.url, heroTag: e.heroTag)
              : _OverlayItem(imageUrl: e.url, heroTag: e.heroTag),
      ];
      _index = widget.initialIndex.clamp(0, _items.length - 1);
    } else {
      _items = [
        _OverlayItem(
          imageUrl: widget.imageUrl,
          imageData: widget.imageData,
          videoUrl: widget.videoUrl,
          videoBytes: widget.videoBytes,
          filename: widget.filename,
          heroTag: widget.heroTag,
        ),
      ];
      _index = 0;
    }
    _pages = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _dismiss() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.pop(context);
  }

  /// Called from the player's build with its controller; the controls row
  /// rebuilds on the next frame (a setState inside a build is not allowed).
  void _adopt(VideoPlayerController c, int i) {
    if (identical(_video, c) && _videoIndex == i) return;
    _video = c;
    _videoIndex = i;
    if (_controlsDirty) return;
    _controlsDirty = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controlsDirty = false;
      if (mounted) setState(() {});
    });
  }

  /// Runs inside the pop, whichever exit took it (back button, backdrop tap,
  /// system back or Escape), before the inline tile below remounts.
  void _reportPosition() {
    final report = widget.onVideoHandoff;
    final c = _video;
    if (report == null || c == null || _videoIndex != widget.initialIndex) {
      return;
    }
    final h = VideoHandoff.of(c);
    if (h != null) report(h);
  }

  /// **DESKTOP DELTA — save-to-gallery becomes save-to-disk.**
  ///
  /// The client saves with `gal`, which has **no Windows implementation**
  /// (Android/iOS/macOS only) — and never will, because Windows has no photo
  /// gallery to save into. There is nothing to port, only a platform-correct
  /// equivalent to choose. So instead of dropping the save button, desktop
  /// opens a **native
  /// save dialog** (`file_picker`, already a dependency) and writes the bytes
  /// where the user points.
  ///
  /// Two consequences, both improvements rather than compromises:
  ///  - **No permission dance.** `Gal.hasAccess()` / `requestAccess()` are gone;
  ///    on Windows the save dialog IS the permission grant.
  ///  - **Cancelling is not an error.** The dialog returns null, and we return
  ///    silently instead of showing a failure snackbar.
  // A chat page holds no bytes of its own: they are read for the save, and
  // the save branches below read [_saveSrc] (the page itself otherwise).
  _OverlayItem? _resolved;
  _OverlayItem get _saveSrc => _resolved ?? _item;

  Future<_OverlayItem?> _resolveChat() async {
    final c = _item.chat;
    if (c == null) return null;
    final bytes = c.bytes ?? await c.load();
    if (bytes == null) throw Exception('Failed to load media');
    return c.isVideo
        ? _OverlayItem(
            videoBytes: bytes, filename: c.filename, heroTag: c.heroTag)
        : _OverlayItem(
            imageData: bytes, filename: c.filename, heroTag: c.heroTag);
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final l10n = context.l10n;
    setState(() => _isSaving = true);

    try {
      _resolved = await _resolveChat();
      final saved = switch (_saveSrc.kind) {
        MediaKind.image => await _saveImage(),
        MediaKind.video => await _saveVideo(),
      };
      if (!saved) return; // user dismissed the save dialog

      _snack(
        _saveSrc.kind == MediaKind.video
            ? l10n.mediaOverlayVideoSaved
            : l10n.mediaOverlayImageSaved,
      );
    } catch (e) {
      _snack(localizedError(l10n, e, fallback: l10n.mediaOverlaySaveFailed));
    } finally {
      _resolved = null;
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Returns false when the user cancels the save dialog.
  Future<bool> _saveImage() async {
    Uint8List bytes;
    String filename;
    if (_saveSrc.imageData != null) {
      bytes = _saveSrc.imageData!;
      filename = 'publicos_${DateTime.now().millisecondsSinceEpoch}.png';
    } else {
      final response = await http.get(Uri.parse(_saveSrc.imageUrl!));
      if (response.statusCode != 200) {
        throw Exception('Failed to download image');
      }
      bytes = response.bodyBytes;
      final ext = _filenameExt(_saveSrc.imageUrl!) ?? 'png';
      filename = 'publicos_${DateTime.now().millisecondsSinceEpoch}.$ext';
    }
    return _writeWithDialog(bytes: bytes, suggestedName: filename);
  }

  /// Returns false when the user cancels the save dialog.
  Future<bool> _saveVideo() async {
    // Bytes branch: PublicOSBytesVideo already wrote the bytes to a temp file
    // keyed by sha256 -- but we don't have its path here, so use the bytes.
    if (_saveSrc.videoBytes != null) {
      final ext = (_saveSrc.filename != null && _saveSrc.filename!.contains('.'))
          ? _saveSrc.filename!.substring(_saveSrc.filename!.lastIndexOf('.'))
          : '.mp4';
      return _writeWithDialog(
        bytes: _saveSrc.videoBytes!,
        suggestedName: 'publicos_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
    }
    // Resolve to a local file path. The cache will serve a hit instantly (the
    // user already played the video to reach this overlay). On miss it
    // downloads -- slow but expected once-per-video.
    final path = await ZeroVideoCacheManager.instance.getFilePath(
      _saveSrc.videoUrl!,
    );
    final src = File(path);
    final ext = _filenameExt(_saveSrc.videoUrl!) ?? 'mp4';
    return _writeWithDialog(
      bytes: await src.readAsBytes(),
      suggestedName: 'publicos_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
  }

  /// Native save dialog -> write. False = user cancelled.
  Future<bool> _writeWithDialog({
    required Uint8List bytes,
    required String suggestedName,
  }) async {
    final ext = suggestedName.contains('.')
        ? suggestedName.split('.').last.toLowerCase()
        : null;
    final path = (await FilePicker.saveFile(
      dialogTitle: 'Save media',
      fileName: suggestedName,
      bytes: bytes,
    ))?.toFilePath();
    if (path == null) return false;
    return true;
  }

  String? _filenameExt(String url) {
    try {
      final last = Uri.parse(url).pathSegments.last;
      final dot = last.lastIndexOf('.');
      if (dot == -1 || dot == last.length - 1) return null;
      return last.substring(dot + 1).toLowerCase();
    } catch (_) {
      return null;
    }
  }

  /// One page: the hero of that tile around its branch. A video page that is
  /// not the one being looked at shows its poster frame and mounts no player
  /// (one decoder in the overlay, however many clips the post has).
  ///
  /// Only the page being looked at may fly. The phone's back gesture is a
  /// sideways swipe: its first moves drag the pager, the neighbour gets built,
  /// and it would fly back to its own tile together with this one.
  Widget _page(int i, {required bool current}) =>
      HeroMode(enabled: current, child: _pageBody(i, current: current));

  /// A picture zooms, or a second finger landed on it: the pager yields. If
  /// the first finger had begun to turn the page, the page goes back.
  void _setZoomed(bool z) {
    if (z == _zoomed) return;
    setState(() => _zoomed = z);
    if (!z || !_pages.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients || _pages.page == _index) return;
      _pages.animateToPage(_index,
          duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
    });
  }

  Widget _pageBody(int i, {required bool current}) {
    final item = _items[i];
    final chat = item.chat;
    if (chat != null) {
      final page = _ChatPage(
        key: ValueKey(item.heroTag),
        item: chat,
        current: current,
        onController: (c) => _adopt(c, i),
        onZoomChanged: _setZoomed,
      );
      return chat.isVideo
          ? Center(child: Hero(tag: item.heroTag, child: page))
          : page;
    }
    final Widget branch;
    if (item.kind == MediaKind.video) {
      if (item.videoBytes != null) {
        branch = _BytesVideoBranch(
          videoBytes: item.videoBytes!,
          filename: item.filename,
          onController: (c) => _adopt(c, i),
        );
      } else if (current) {
        branch = _VideoBranch(
          videoUrl: item.videoUrl!,
          handoff: i == widget.initialIndex ? widget.handoff : null,
          onController: (c) => _adopt(c, i),
        );
      } else {
        branch = VideoUrlThumbnail(
          videoUrl: item.videoUrl!,
          fit: BoxFit.contain,
        );
      }
    } else {
      return _ImageBranch(
        key: ValueKey(item.heroTag),
        imageUrl: item.imageUrl,
        imageData: item.imageData,
        heroTag: item.heroTag,
        onZoomChanged: _items.length > 1 ? _setZoomed : null,
        onTapOutside: _items.length > 1 ? null : _dismiss,
      );
    }
    return Center(
      child: Hero(tag: item.heroTag, child: branch),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    // DESKTOP DELTA: Escape closes the focused media, through
    // the same `_dismiss` as the back arrow (so the position goes back).
    return EscapeToClose(
      onEscape: _dismiss,
      child: PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _reportPosition();
      },
      child: FullscreenOverlay(
        dismissible: true,
        opacity: 0.96,
        child: Stack(
          children: [
            // Tap outside the media dismisses. Bottom-most Stack
            // child, so anything hittable above it wins — the image's
            // InteractiveViewer (opaque within the fitted image bounds), the
            // video texture (tap = play/pause), the controls pill, the buttons.
            // Only the empty backdrop / letterbox reaches this.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _dismiss,
              ),
            ),
            Positioned.fill(
              child: Column(
                children: [
                  SizedBox(height: pad.top),
                  SizedBox(
                    height: _backRow,
                    child: _item.chat != null ? _chatTopRow(_item.chat!) : Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: IconButton(
                          color: Colors.white,
                          iconSize: 24,
                          icon: const Icon(Icons.arrow_back),
                          onPressed: _dismiss,
                          tooltip: context.l10n.mediaOverlayBack,
                        ),
                      ),
                    ),
                  ),
                  // The media area: the same box on every page, the media
                  // fitted inside it on black (the backdrop) either way. The
                  // post's header lies OVER its top in a Stack, so the media
                  // can grow into that space: the box runs from the back row to the dots,
                  // the header keeps the spot it had, and a soft scrim under
                  // it keeps the name readable on a tall picture.
                  Expanded(
                    child: Stack(
                      children: [
                        // DESKTOP DELTA: bottom padding, so the media sits
                        // above the navigation dots: a window has room to spare, so the
                        // media stops where the bottom block (dots, gap,
                        // controls) starts. Mobile lets it run underneath.
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          bottom: _item.chat != null
                              ? _chatInset(pad)
                              : _dotsRow +
                              _dotsGap +
                              _controlsRow +
                              _bottomPad +
                              pad.bottom,
                          child: ClipRect(
                            child: _items.length == 1
                                ? _page(0, current: true)
                                // DESKTOP DELTA: let the mouse drag the pager too.
                                // Flutter's default behaviour drags a scrollable
                                // by touch/stylus only; the card's hero pager
                                // already adds the mouse, this did not.
                                : ScrollConfiguration(
                                    behavior: ScrollConfiguration.of(context)
                                        .copyWith(dragDevices: {
                                      PointerDeviceKind.touch,
                                      PointerDeviceKind.stylus,
                                      PointerDeviceKind.mouse,
                                      PointerDeviceKind.trackpad,
                                    }),
                                    child: PageView.builder(
                                    controller: _pages,
                                    physics: _zoomed
                                        ? const NeverScrollableScrollPhysics()
                                        : const PageScrollPhysics(),
                                    itemCount: _items.length,
                                    onPageChanged: (i) => setState(() {
                                      _index = i;
                                      _zoomed = false;
                                      // The leaving page's player is gone
                                      // with it.
                                      _video = null;
                                      _videoIndex = null;
                                    }),
                                    itemBuilder: (context, i) =>
                                        _page(i, current: i == _index),
                                  ),
                                  ),
                          ),
                        ),
                        // DESKTOP DELTA: page arrows, the card pager's.
                        if (_items.length > 1 && _index > 0)
                          _pageArrow(
                            left: true,
                            onTap: () => _pages.animateToPage(
                              _index - 1,
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                            ),
                          ),
                        if (_items.length > 1 && _index < _items.length - 1)
                          _pageArrow(
                            left: false,
                            onTap: () => _pages.animateToPage(
                              _index + 1,
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                            ),
                          ),
                        // Data only, nothing in it taps, and a tap on it does
                        // not reach the media or the backdrop. Dark tokens
                        // whatever the app's theme: the backdrop is black.
                        if (widget.header != null)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            child: AbsorbPointer(
                              child: Theme(
                                data: buildDarkTheme(),
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color(0xB3000000),
                                        Color(0x00000000),
                                      ],
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 18),
                                    child: widget.header!,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // The dots and the controls row lie OVER the bottom of
                        // the media too: a tall clip or picture no longer
                        // gives up their 96 px plus the safe inset, which is
                        // what pinched 9:16 media into side bars. A scrim
                        // that ignores the pointer keeps them readable; the
                        // rows themselves only hit-test their own buttons,
                        // so a tap on empty space still reaches the media.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: _dotsRow +
                              _dotsGap +
                              _controlsRow +
                              _bottomPad +
                              pad.bottom +
                              40,
                          child: const IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [
                                    Color(0xB3000000),
                                    Color(0x00000000),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                height: _item.chat != null ? 0 : _dotsRow,
                                child: _items.length > 1 && _item.chat == null
                                  ? Center(child: _dots())
                                  : null,
                              ),
                              SizedBox(height: _item.chat != null ? 0 : _dotsGap),
                              SizedBox(
                                height: _controlsRow,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  child: _controls(),
                                ),
                              ),
                              if (_item.chat != null)
                                SizedBox(
                                  height: _captionBox,
                                  child: _item.chat!.caption == null
                                      ? null
                                      : _chatCaption(_item.chat!.caption!),
                                ),
                              SizedBox(height: _bottomPad + pad.bottom),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  /// A page arrow for a carousel, DESKTOP DELTA (for a user who doesn't want
  /// to drag): the mute/loop disc's glass, 24 px, centred on the
  /// box's side.
  Widget _pageArrow({required bool left, required VoidCallback onTap}) {
    return Positioned(
      left: left ? 16 : null,
      right: left ? null : 16,
      top: 0,
      bottom: 0,
      child: Center(
        // Mouse-sized: small enough to stay off the picture.
        child: VideoGlassButton(
          icon: left
              ? Icons.chevron_left_rounded
              : Icons.chevron_right_rounded,
          size: 24,
          iconSize: 18,
          tooltip: left
              ? context.l10n.mediaTooltipPrevious
              : context.l10n.mediaTooltipNext,
          onTap: onTap,
        ),
      ),
    );
  }

  /// A chat page's top row: back, the sender (icon, name, time), then show in
  /// conversation, bookmark and save.
  Widget _chatTopRow(ChatMediaItem c) {
    final marked = c.isBookmarked?.call() ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            color: Colors.white,
            iconSize: 24,
            icon: const Icon(Icons.arrow_back),
            onPressed: _dismiss,
            tooltip: context.l10n.mediaOverlayBack,
          ),
          const SizedBox(width: 2),
          Expanded(child: AbsorbPointer(child: c.header)),
          if (c.onShowInConversation != null)
            IconButton(
              icon: const Icon(Icons.forum_outlined, color: Colors.white),
              onPressed: c.onShowInConversation,
            ),
          if (c.onToggleBookmark != null)
            IconButton(
              icon: BounceToggleIcon(
                key: ValueKey(c.heroTag), // each page's own: a swipe does not play it
                on: marked,
                onIcon: Icons.bookmark_rounded,
                offIcon: Icons.bookmark_border_rounded,
                size: 24,
                color:
                    marked ? GlassTokens.dark.connectedAccent : Colors.white,
              ),
              onPressed: () {
                c.onToggleBookmark!();
                setState(() {});
              },
            ),
          SizedBox(
            width: 48,
            height: 48,
            child: _isSaving
                ? const Center(
                    child:
                        PhigitalLoadingWidget(size: 16, showShadows: false),
                  )
                : IconButton(
                    icon: const Icon(Icons.save_alt, color: Colors.white),
                    onPressed: _save,
                  ),
          ),
        ],
      ),
    );
  }

  /// The attachment's description, over the bottom of a chat page.
  Widget _chatCaption(String text) {
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.3,
              shadows: [Shadow(color: Colors.black, blurRadius: 8)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dots() {
    return IgnorePointer(
      child: Semantics(
        label: '${_index + 1} / ${_items.length}',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < _items.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: i == _index ? 8 : 6,
                height: i == _index ? 8 : 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha: i == _index ? 1.0 : 0.35,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The bottom row: a video page's playback pill (once its player has
  /// reported itself), an image page's save button at the right. Same row,
  /// same height, whichever page is on screen.
  Widget _controls() {
    if (_item.kind == MediaKind.video) {
      final c = _video;
      if (c == null || _videoIndex != _index) return const SizedBox.shrink();
      return Center(
        child: VideoControlsPill(
          key: ValueKey(c),
          controller: c,
          // A chat page has its save in the top row.
          onSave: _item.chat != null ? null : _save,
          isSaving: _isSaving,
        ),
      );
    }
    if (_item.chat != null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerRight,
      child: _isSaving
          ? const PhigitalLoadingWidget(size: 16, showShadows: false)
          : IconButton(
              icon: const Icon(Icons.save_alt, color: Colors.white),
              onPressed: _save,
            ),
    );
  }
}

// ───────────────────────────────────────────────────────────────────────
// Image branch — pinch, drag, wheel and double tap over the whole page.
// ───────────────────────────────────────────────────────────────────────

/// One chat page: its bytes are read when the page is built and dropped with
/// it. A clip that is not the page being looked at mounts no player.
class _ChatPage extends StatefulWidget {
  final ChatMediaItem item;
  final bool current;
  final ValueChanged<VideoPlayerController> onController;
  final ValueChanged<bool> onZoomChanged;
  const _ChatPage({
    super.key,
    required this.item,
    required this.current,
    required this.onController,
    required this.onZoomChanged,
  });

  @override
  State<_ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<_ChatPage> {
  late final Future<Uint8List?> _bytes = widget.item.bytes != null
      ? Future<Uint8List?>.value(widget.item.bytes)
      : widget.item.load();

  Widget _show(Uint8List bytes) {
    if (!widget.item.isVideo) {
      return _ImageBranch(
        imageData: bytes,
        heroTag: widget.item.heroTag,
        onZoomChanged: widget.onZoomChanged,
      );
    }
    if (!widget.current) {
      return const Center(
        child: Icon(Icons.play_circle_outline_rounded,
            color: Colors.white54, size: 56),
      );
    }
    return _BytesVideoBranch(
      videoBytes: bytes,
      filename: widget.item.filename,
      onController: widget.onController,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.item.bytes;
    if (ready != null) return _show(ready);
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(
            child: PhigitalLoadingWidget(size: 16, showShadows: false),
          );
        }
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) {
          return const Center(
            child: Icon(Icons.broken_image, color: Colors.white54, size: 48),
          );
        }
        return _show(bytes);
      },
    );
  }
}

class _ImageBranch extends StatefulWidget {
  final String? imageUrl;
  final Uint8List? imageData;

  /// On the picture itself, not on the page: it flies from where the picture
  /// is, zoomed or not.
  final String heroTag;

  /// True while the image is zoomed or two fingers are on it, so a pager
  /// above can yield.
  final ValueChanged<bool>? onZoomChanged;

  /// A tap on the empty space around a picture that is not zoomed.
  final VoidCallback? onTapOutside;

  const _ImageBranch({
    super.key,
    this.imageUrl,
    this.imageData,
    required this.heroTag,
    this.onZoomChanged,
    this.onTapOutside,
  });

  @override
  State<_ImageBranch> createState() => _ImageBranchState();
}

/// Where the picture is: its scale, and how far its center is from the
/// page's center.
class _View {
  final double scale;
  final Offset offset;
  const _View(this.scale, this.offset);
  static const fit = _View(1, Offset.zero);
}

/// Zoom and drag. The touch area is the whole page, not the picture's box.
/// The first finger lands on a [Listener]; from there every finger is followed
/// through the pointer router, outside the gesture arena: a pager that already
/// began to turn takes the first finger and hides its pages from the second,
/// and the pinch must still work.
class _ImageBranchState extends State<_ImageBranch>
    with SingleTickerProviderStateMixin {
  static const double _doubleTapScale = 2.5;

  final ValueNotifier<_View> _view = ValueNotifier(_View.fit);
  final GlobalKey _picture = GlobalKey();
  late final AnimationController _anim = AnimationController(vsync: this)
    ..addListener(_onAnim);
  _View _from = _View.fit, _to = _View.fit;
  Curve _curve = Curves.easeOutCubic;

  final Map<int, Offset> _fingers = {};
  VelocityTracker? _velocity;
  Offset? _doubleTapAt;
  Size _page = Size.zero;
  bool _reported = false;

  @override
  void dispose() {
    _follow(false);
    _anim.dispose();
    _view.dispose();
    super.dispose();
  }

  /// The picture's size at scale 1.
  Size get _fitted {
    final box = _picture.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : Size.zero;
  }

  bool get _isZoomed => _view.value.scale > 1.01;

  /// The scale at which the picture is as wide as the page: a tall strip needs
  /// more than the usual double tap.
  double get _fillWidth {
    final w = _fitted.width;
    return w < 1 ? 1 : _page.width / w;
  }

  double get _maxScale => math.max(4, _fillWidth * 2);

  /// Zoomed, an edge can come as far as the middle of the page, so any part of
  /// the picture can be centered. The room closes as the scale nears 1, where
  /// the picture sits in the center.
  _View _bounded(double scale, Offset offset) {
    final s = scale.clamp(1.0, _maxScale);
    final room = ((s - 1) / 0.5).clamp(0.0, 1.0);
    final x = _fitted.width * s / 2 * room;
    final y = _fitted.height * s / 2 * room;
    return _View(s, Offset(offset.dx.clamp(-x, x), offset.dy.clamp(-y, y)));
  }

  /// Scales by [factor] keeping what is under [at] (page coordinates) under it.
  _View _scaledAt(double factor, Offset at) {
    final v = _view.value;
    final s = (v.scale * factor).clamp(1.0, _maxScale);
    final p = at - _page.center(Offset.zero);
    return _View(s, p - (p - v.offset) * (s / v.scale));
  }

  void _report() {
    final busy = _isZoomed || _fingers.length > 1;
    if (busy == _reported) return;
    _reported = busy;
    widget.onZoomChanged?.call(busy);
  }

  void _animateTo(_View to, Duration time, Curve curve) {
    _from = _view.value;
    _to = to;
    _curve = curve;
    _anim
      ..duration = time
      ..forward(from: 0);
  }

  void _onAnim() {
    final t = _curve.transform(_anim.value);
    _view.value = _View(
      _from.scale + (_to.scale - _from.scale) * t,
      Offset.lerp(_from.offset, _to.offset, t)!,
    );
    _report();
  }

  bool _following = false;
  void _follow(bool on) {
    if (on == _following) return;
    _following = on;
    final router = GestureBinding.instance.pointerRouter;
    on ? router.addGlobalRoute(_routed) : router.removeGlobalRoute(_routed);
  }

  Offset _local(PointerEvent e) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(e.position);

  void _routed(PointerEvent e) {
    if (e is PointerDownEvent) {
      if (!_fingers.containsKey(e.pointer) &&
          (Offset.zero & _page).contains(_local(e))) {
        _down(e);
      }
    } else if (e is PointerMoveEvent) {
      _move(e);
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _up(e);
    }
  }

  void _down(PointerDownEvent e) {
    _anim.stop();
    _fingers[e.pointer] = _local(e);
    _velocity =
        _fingers.length == 1 ? VelocityTracker.withKind(e.kind) : null;
    _follow(true);
    _report();
  }

  void _move(PointerMoveEvent e) {
    final was = _fingers[e.pointer];
    if (was == null) return;
    final at = _local(e);
    if (_fingers.length == 1) {
      _fingers[e.pointer] = at;
      _velocity?.addPosition(e.timeStamp, at);
      if (_isZoomed) _pan(at - was);
      return;
    }
    final two = _fingers.keys.take(2).toList();
    final a0 = _fingers[two[0]]!, b0 = _fingers[two[1]]!;
    _fingers[e.pointer] = at;
    if (!two.contains(e.pointer)) return;
    final a1 = _fingers[two[0]]!, b1 = _fingers[two[1]]!;
    final before = (a0 - b0).distance, after = (a1 - b1).distance;
    final middle = (a1 + b1) / 2;
    final v = _scaledAt(before < 1 ? 1 : after / before, middle);
    _view.value = _bounded(v.scale, v.offset + middle - (a0 + b0) / 2);
  }

  void _pan(Offset by) {
    final v = _view.value;
    _view.value = _bounded(v.scale, v.offset + by);
  }

  void _up(PointerEvent e) {
    if (_fingers.remove(e.pointer) == null) return;
    if (_fingers.isEmpty && _isZoomed && e is PointerUpEvent) {
      final v = _velocity?.getVelocity().pixelsPerSecond ?? Offset.zero;
      if (v.distance > 200) {
        final now = _view.value;
        _animateTo(_bounded(now.scale, now.offset + v * 0.18),
            const Duration(milliseconds: 450), Curves.easeOutCubic);
      }
    }
    if (_fingers.isEmpty) {
      _velocity = null;
      _follow(false);
    }
    _report();
  }

  void _signal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      _anim.stop();
      final v =
          _scaledAt(math.exp(-e.scrollDelta.dy / 200), e.localPosition);
      _view.value = _bounded(v.scale, v.offset);
      _report();
    });
  }

  double _padScale = 1;

  void _padMove(PointerPanZoomUpdateEvent e) {
    final v = _scaledAt(e.scale / _padScale, e.localPosition);
    if (v.scale <= 1.01 && !_isZoomed) {
      // Keep the start of a slow pinch: its steps are too small one by one.
      _padScale = math.min(_padScale, e.scale);
      return;
    }
    _padScale = e.scale;
    _view.value = _bounded(v.scale, v.offset + e.localPanDelta);
    _report();
  }

  void _handleDoubleTap() {
    final at = _doubleTapAt;
    if (_isZoomed || at == null) {
      _animateTo(_View.fit, const Duration(milliseconds: 200),
          Curves.easeOutCubic);
      return;
    }
    final v = _scaledAt(math.max(_doubleTapScale, _fillWidth), at);
    final to = _bounded(v.scale, v.offset);
    // A side that still fits in the page stays centered.
    _animateTo(
      _View(
        to.scale,
        Offset(
          _fitted.width * to.scale <= _page.width + 1 ? 0 : to.offset.dx,
          _fitted.height * to.scale <= _page.height + 1 ? 0 : to.offset.dy,
        ),
      ),
      const Duration(milliseconds: 200),
      Curves.easeOutCubic,
    );
  }

  void _tapped(TapUpDetails d) {
    if (_isZoomed) return;
    final box = Rect.fromCenter(
      center: _page.center(Offset.zero),
      width: _fitted.width,
      height: _fitted.height,
    );
    if (!box.contains(d.localPosition)) widget.onTapOutside!();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        _page = box.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerSignal: _signal,
          onPointerPanZoomStart: (_) {
            _anim.stop();
            _padScale = 1;
          },
          onPointerPanZoomUpdate: _padMove,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.onTapOutside == null ? null : _tapped,
            onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
            onDoubleTap: _handleDoubleTap,
            child: SizedBox.expand(
              child: ValueListenableBuilder<_View>(
                valueListenable: _view,
                builder: (context, v, child) => Transform.translate(
                  offset: v.offset,
                  child: Transform.scale(scale: v.scale, child: child),
                ),
                child: Center(
                  child: Hero(
                    tag: widget.heroTag,
                    child: KeyedSubtree(key: _picture, child: _buildImage()),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildImage() {
    if (widget.imageData != null) {
      return Image.memory(
        widget.imageData!,
        fit: BoxFit.contain,
        errorBuilder: (context, _, __) => Center(
          child: Icon(
            Icons.broken_image,
            color: ThemeProvider.errorDark,
            size: 48.0,
          ),
        ),
      );
    }
    return ZeroCachedImage(
      imageUrl: widget.imageUrl!,
      fit: BoxFit.contain,
      placeholder: (context, _) => const Center(
        child: PhigitalLoadingWidget(size: 16, showShadows: false),
      ),
      errorWidget: (context, _, __) => Center(
        child: Icon(
          Icons.error_outline,
          color: ThemeProvider.errorDark,
          size: 48.0,
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────────────────
// Video branch — PublicOSVideo with threshold override (user opted in).
// ───────────────────────────────────────────────────────────────────────

class _VideoBranch extends StatelessWidget {
  final String videoUrl;
  final VideoHandoff? handoff;
  final ValueChanged<VideoPlayerController> onController;
  const _VideoBranch({
    required this.videoUrl,
    required this.handoff,
    required this.onController,
  });

  @override
  Widget build(BuildContext context) {
    return PublicOSVideo(
      videoUrl: videoUrl,
      fit: BoxFit.contain,
      autoplay: true,
      // Show the decoded frame immediately while the player initializes — the
      // thumbnail shares the same cached file the player streams from.
      poster: VideoUrlThumbnail(videoUrl: videoUrl, fit: BoxFit.contain),
      // The user opted in by opening the overlay; never gate here.
      thresholdOverrideMb: double.infinity,
      // Picks up where the inline player was when it handed off, muted and
      // looping as it was. With no handoff (a poster tile, a chat clip) the
      // sound is on: the user opted in by opening the clip.
      initialPosition: handoff?.position,
      startMuted: handoff?.muted ?? false,
      loop: handoff?.looping ?? false,
      // The controls live in the overlay's bottom row, not over the video:
      // hand the controller up and draw nothing here.
      controlsBuilder: (ctx, c) {
        onController(c as VideoPlayerController);
        return const SizedBox.shrink();
      },
      placeholder: (_, __) => const Center(
        child: PhigitalLoadingWidget(size: 16, showShadows: false),
      ),
      errorWidget: (_, __, ___) => Center(
        child: Icon(
          Icons.error_outline,
          color: ThemeProvider.errorDark,
          size: 48.0,
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────────────────
// Bytes-video branch — same fullscreen treatment, different player.
// ───────────────────────────────────────────────────────────────────────

class _BytesVideoBranch extends StatelessWidget {
  final Uint8List videoBytes;
  final String? filename;
  final ValueChanged<VideoPlayerController> onController;

  const _BytesVideoBranch({
    required this.videoBytes,
    this.filename,
    required this.onController,
  });

  @override
  Widget build(BuildContext context) {
    return PublicOSBytesVideo(
      data: videoBytes,
      filename: filename,
      fit: BoxFit.contain,
      autoplay: true,
      showBuiltInPlayPause: true,
      // No autoplay-mute in overlay — user opted in by tapping expand.
      // Same as the URL branch: the pill is the overlay's bottom row.
      controlsBuilder: (ctx, c) {
        onController(c);
        return const SizedBox.shrink();
      },
      placeholder: (_) => const Center(
        child: PhigitalLoadingWidget(size: 16, showShadows: false),
      ),
      errorWidget: (_, __) => Center(
        child: Icon(
          Icons.error_outline,
          color: ThemeProvider.errorDark,
          size: 48.0,
        ),
      ),
    );
  }
}
