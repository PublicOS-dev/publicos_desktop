import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:publicos_desktop/widgets/media_overlay.dart';
import 'package:zero_cached_image/zero_cached_image.dart';

/// Picture bytes as a tile draws them: decoded once, no larger than a tile can
/// show (a 12 MP photo is 48 MB decoded, and a few of those pushed each other
/// out of the image cache, so each was decoded again and blinked).
class TilePicture {
  TilePicture._();

  static const int _maxSide = 1440;

  /// The shape of bytes decoded before, kept as long as the bytes are.
  static final Expando<({double ratio, double width})> _shapes = Expando();

  static ImageProvider of(Uint8List bytes) =>
      ResizeImage(MemoryImage(bytes), width: _maxSide, height: _maxSide, policy: ResizeImagePolicy.fit);

  /// Width over height, and the width in pixels. Null until [decode] ran.
  static ({double ratio, double width})? shapeOf(Uint8List bytes) => _shapes[bytes];

  /// Decodes [bytes]. The handle keeps the picture in memory until it is
  /// disposed; it does not run an animation. Null when they are no picture.
  static Future<ImageStreamCompleterHandle?> decode(Uint8List bytes) {
    final done = Completer<ImageStreamCompleterHandle?>();
    final stream = of(bytes).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      _shapes[bytes] = (ratio: info.image.width / info.image.height, width: info.image.width.toDouble());
      info.dispose();
      if (!done.isCompleted) done.complete(stream.completer?.keepAlive());
      stream.removeListener(listener);
    }, onError: (_, __) {
      if (!done.isCompleted) done.complete(null);
      stream.removeListener(listener);
    });
    stream.addListener(listener);
    return done.future;
  }
}

/// A unified tappable image widget that opens a fullscreen overlay with Hero animation.
/// Use this anywhere you want consistent image viewing behavior.
class TappableImage extends StatelessWidget {
  /// URL for network images
  final String? imageUrl;

  /// Binary data for memory images
  final Uint8List? imageData;

  /// Unique tag for Hero animation - must be unique across the app
  final String heroTag;

  /// Border radius for the image
  final BorderRadius? borderRadius;

  /// Width of the image
  final double? width;

  /// Height of the image
  final double? height;

  /// How the image should be inscribed into the box
  final BoxFit fit;

  /// Widget to show while loading (network images only)
  final Widget Function(BuildContext, Widget, ImageChunkEvent?)? loadingBuilder;

  /// Widget to show on error
  final Widget Function(BuildContext, Object, StackTrace?)? errorBuilder;

  /// The post's whole media list and this tile's place in it: the overlay
  /// then pages through all of them from here. Null = alone.
  final List<MediaGalleryItem>? gallery;
  final int galleryIndex;

  /// The post's header for the overlay's fixed top row ([MediaOverlay.header]).
  final Widget? overlayHeader;

  /// Opens the media somewhere else (the chat: its conversation viewer).
  /// False = it could not, and the tile opens it alone as before.
  final Future<bool> Function()? onOpen;

  const TappableImage({
    super.key,
    this.imageUrl,
    this.imageData,
    required this.heroTag,
    this.borderRadius,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.loadingBuilder,
    this.errorBuilder,
    this.gallery,
    this.galleryIndex = 0,
    this.overlayHeader,
    this.onOpen,
  }) : assert(
          imageUrl != null || imageData != null,
          'Either imageUrl or imageData must be provided.',
        );

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _tap(context),
      child: Hero(
        tag: heroTag,
        child: ClipRRect(
          borderRadius: borderRadius ?? BorderRadius.zero,
          child: _buildImage(context),
        ),
      ),
    );
  }

  Future<void> _tap(BuildContext context) async {
    final open = onOpen;
    if (open != null && await open()) return;
    if (context.mounted) _openOverlay(context);
  }

  void _openOverlay(BuildContext context) {
    Navigator.push(
      context,
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (context, animation, secondaryAnimation) =>
            // One lightbox for both, so a lone image gets the header row
            // too.
            gallery != null
                ? MediaOverlay(
                    gallery: gallery,
                    initialIndex: galleryIndex,
                    heroTag: heroTag,
                    header: overlayHeader,
                    onClose: () => Navigator.pop(context),
                  )
                : MediaOverlay(
                    imageUrl: imageUrl,
                    imageData: imageData,
                    heroTag: heroTag,
                    header: overlayHeader,
                    onClose: () => Navigator.pop(context),
                  ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
      ),
    );
  }

  Widget _buildImage(BuildContext context) {
    if (imageData != null) {
      return Image(
        image: TilePicture.of(imageData!),
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: errorBuilder ??
            (context, error, stackTrace) => _defaultErrorWidget(context),
      );
    }

    // Network images go through ZeroCachedImage for a persistent disk+memory
    // cache. This means pushing a route on top of a feed (compose, channel
    // management, etc.) and popping back doesn't re-fetch/re-decode — the
    // bytes stay cached. `loadingBuilder` is kept on the public API for
    // compatibility: translated to `placeholder`, invoked with a non-null
    // progress event so callers showing a spinner during loading keep
    // working. Progress bytes aren't reported (ZeroCachedImage doesn't
    // stream those), but all existing call sites only distinguish
    // "loading vs done" anyway.
    return ZeroCachedImage(
      imageUrl: imageUrl!,
      width: width,
      height: height,
      fit: fit,
      placeholder: loadingBuilder == null
          ? null
          : (context, _) => loadingBuilder!(
                context,
                const SizedBox.shrink(),
                const ImageChunkEvent(
                  cumulativeBytesLoaded: 0,
                  expectedTotalBytes: null,
                ),
              ),
      errorWidget: (context, _, error) => errorBuilder != null
          ? errorBuilder!(context, error, null)
          : _defaultErrorWidget(context),
    );
  }

  Widget _defaultErrorWidget(BuildContext context) {
    return Container(
      width: width ?? 100,
      height: height ?? 100,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.broken_image,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
      ),
    );
  }
}
