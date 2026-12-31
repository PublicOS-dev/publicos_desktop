import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/router.dart' show appRouteObserver;
import 'package:publicos_desktop/utils/m4a.dart';
import 'package:publicos_desktop/widgets/post_playback_scope.dart';
import 'package:publicos_desktop/widgets/video_controls_pill.dart';
import 'package:video_player/video_player.dart';
import 'package:zero_cached_image/zero_cached_image.dart' show ZeroCacheManager;

/// The posts' sound tracks on disk: their own folder and budget, so audio
/// never evicts the feed's images or videos (each zero_cached cache keeps
/// its own). Least recently played goes first past the budget.
const Set<String> _audioExtensions = {'.mp3', '.m4a', '.wav', '.ogg', '.oga', '.aac'};
final ZeroCacheManager _audioCache = ZeroCacheManager(
  cacheDirName: 'zero_cached_audio',
  maxCacheSize: 300 * 1024 * 1024,
  extensionAllowlist: _audioExtensions,
  evictionCheckInterval: 40,
);

/// The extension a player expects for an audio MIME (the SSP allow-list's four
/// families). Null = unknown, leave the file as it is.
String? _extForMime(String? mime) {
  switch ((mime ?? '').toLowerCase()) {
    case 'audio/mpeg':
    case 'audio/mp3':
      return '.mp3';
    case 'audio/mp4':
    case 'audio/x-m4a':
    case 'audio/m4a':
    case 'audio/aac':
      return '.m4a';
    case 'audio/wav':
    case 'audio/x-wav':
    case 'audio/wave':
      return '.wav';
    case 'audio/ogg':
      return '.ogg';
  }
  return null;
}

/// The post's one sound track (PublicOS Feed v1 `audio`), drawn as ONE row
/// on every post: under the hero when there is one, in the same spot (above
/// the text) when there is none. The same widget is the composer's preview
/// (the composer IS the card).
///
/// Left to right: the play/pause disc, the title with small live bars while
/// playing, the scrub line with elapsed and total under the title, the loop
/// toggle (the hero video's repeat disc, [VideoGlassButton]), the mute disc,
/// and in the composer a remove glyph. No border on the container; every
/// control takes [color], which is the text colour by default and the
/// author's `color` record when they have one (the message bubble's rule).
///
/// Playback is `video_player` on the file (ExoPlayer · AVPlayer · libmpv all
/// decode audio; no video surface is mounted). The controller is created on
/// the first play tap, never at build, so a feed of audio posts holds no
/// decoder until one is asked for; the composer passes [eager] to learn the
/// duration at once. One row plays at a time across the app: starting one
/// pauses the other.
class PostAudioRow extends StatefulWidget {
  /// The remote file. One of [url] / [bytes] is required.
  final String? url;

  /// The local bytes (the composer's draft): written once to the temp dir and
  /// played from there. Not on web, where the row waits for the URL.
  final Uint8List? bytes;
  final String? filename;

  /// The media object's `mime_type`. Names the played copy of a cached file
  /// whose URL carries no audio extension (the SSPs store audio as `.bin`).
  final String? mimeType;

  /// Shown at the left of the line. The media object's `title`, else the
  /// file's name.
  final String title;

  /// The media object's `duration_in_seconds`, shown until the file is
  /// opened and tells its own.
  final num? durationHint;

  /// The author's intent (`loop` on the media object); the toggle starts
  /// from it. The composer listens with [onLoopChanged] and signs it.
  final bool loop;
  final ValueChanged<bool>? onLoopChanged;

  /// The row's colour: discs, title, line, times, glyphs.
  final Color color;

  /// Composer only: the remove glyph at the right end.
  final VoidCallback? onRemove;

  /// Open the file at mount (the composer: one row, the duration goes into
  /// the signed media object through [onDuration]).
  final bool eager;
  final ValueChanged<Duration>? onDuration;

  /// The feed's playback rules, the inline video's.
  /// With an id the row competes for the list's one slot
  /// under it ([PostPlaybackScope]): it plays when it wins, with the slot's
  /// mute choice, and pauses when it loses or scrolls out; with no scope
  /// above (the focused post) it is always the winner, like a video there.
  /// With or without an id it pauses under a covering route and offstage.
  /// Null (the composer) = manual play only.
  final String? playbackId;

  /// The post card's box, measured in place of the row's own:
  /// under a tall hero the row itself leaves the viewport while
  /// the reader is still on the pictures. Null = measure the row.
  final GlobalKey? postKey;

  /// False hides the loop and mute discs: chat voice notes (the staged strip
  /// and the bubble) show only play, the scrub line and times.
  final bool showLoopAndMute;

  /// Draws the sound of [bytes] in place of the plain line, when the file
  /// tells it.
  final bool wave;

  const PostAudioRow({
    super.key,
    this.url,
    this.bytes,
    this.filename,
    this.mimeType,
    required this.title,
    this.durationHint,
    this.loop = false,
    this.onLoopChanged,
    required this.color,
    this.onRemove,
    this.eager = false,
    this.onDuration,
    this.playbackId,
    this.postKey,
    this.showLoopAndMute = true,
    this.wave = false,
  }) : assert(url != null || bytes != null);

  /// The message bubble's foreground crossover (hand-copied on purpose): a
  /// glyph on a
  /// disc filled with [color] is white below it, black above it.
  static const double fgCrossover = 0.179;

  static Color foregroundOn(Color fill) =>
      fill.computeLuminance() < fgCrossover ? Colors.white : Colors.black;

  @override
  State<PostAudioRow> createState() => _PostAudioRowState();
}

class _PostAudioRowState extends State<PostAudioRow>
    with SingleTickerProviderStateMixin, RouteAware {
  /// The row playing right now, app-wide; starting another pauses it.
  static _PostAudioRowState? _playing;

  // The list's one-at-a-time slot (post_playback_scope.dart), the video
  // tile's wiring: measure on each scroll tick, report, follow the winner.
  PostPlaybackController? _playback;
  bool _wasActive = false;
  // False under a hidden shell tab (TickerMode) or a route pushed on top.
  bool _onstage = true;
  bool _covered = false;

  VideoPlayerController? _ctrl;
  Future<void>? _opening;
  bool _loop = false;
  bool _muted = false;
  bool _failed = false;

  /// While a finger is on the line: the fraction under it.
  double? _scrub;

  /// Built in initState, NOT lazily: a lazy `late final` that was never read
  /// gets created inside dispose() (`_bars.dispose()`), and creating a ticker
  /// on a deactivated element throws mid-unmount. That half-unmounted subtree
  /// then breaks the whole feed list (red screen, snapping dead).
  late final AnimationController _bars;

  bool get _isPlaying => _ctrl?.value.isPlaying ?? false;

  Duration get _duration {
    final d = _ctrl?.value.duration;
    if (d != null && d > Duration.zero) return d;
    final hint = widget.durationHint;
    return hint == null
        ? _file.length
        : Duration(milliseconds: (hint * 1000).round());
  }

  /// What the file itself says, before it is opened.
  late M4a _file = M4a.read(widget.bytes);

  Duration get _position => _ctrl?.value.position ?? Duration.zero;

  @override
  void initState() {
    super.initState();
    _bars = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _loop = widget.loop;
    if (widget.eager) _open();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) appRouteObserver.subscribe(this, route);
    _onstage = TickerMode.valuesOf(context).enabled;
    final playback =
        widget.playbackId == null ? null : PostPlaybackScope.maybeOf(context);
    if (!identical(playback, _playback)) {
      _playback?.removeListener(_syncPlayback);
      _playback?.scrollTick.removeListener(_measure);
      _playback?.mutedChoice.removeListener(_followMute);
      _playback = playback;
      _playback?.addListener(_syncPlayback);
      _playback?.scrollTick.addListener(_measure);
      _playback?.mutedChoice.addListener(_followMute);
      if (_playback != null) _muted = _playback!.muted;
      _scheduleMeasure();
    }
    _syncPlayback();
  }

  @override
  void didPushNext() {
    _covered = true;
    _syncPlayback();
  }

  @override
  void didPopNext() {
    _covered = false;
    _syncPlayback();
  }

  void _scheduleMeasure() {
    if (_playback == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final playback = _playback;
    final id = widget.playbackId;
    if (playback == null || id == null || !mounted) return;
    // The post's fraction, the row's own top: the fraction keeps the sound
    // on while the post is on screen; the top keeps today's tie-break, so a
    // hero video of the same post (higher up) still wins the slot over the
    // row when both read equally visible.
    final seen = measureVisibility(context, of: widget.postKey?.currentContext);
    if (seen == null) return;
    final own = measureVisibility(context);
    playback.report(id, fraction: seen.fraction, top: own?.top ?? seen.top);
  }

  /// The one decision: covered or offstage pauses whatever the slot says;
  /// otherwise the row plays while it is the list's winner (or there is no
  /// list) and pauses when it is not. The composer (no id) never autoplays.
  void _syncPlayback() {
    if (!mounted) return;
    if (!_onstage || _covered) {
      _wasActive = false;
      _pause();
      return;
    }
    final id = widget.playbackId;
    if (id == null) return;
    final active = _playback == null || _playback!.activeId == id;
    if (active == _wasActive) return;
    _wasActive = active;
    if (active) {
      _autoplay();
    } else {
      _pause();
    }
  }

  /// The slot is this row's: play, with the list's one mute choice (the
  /// same one the videos use; unmuted when there is no list above).
  Future<void> _autoplay() async {
    if (_failed) return;
    _muted = _playback?.muted ?? false;
    await _open();
    final c = _ctrl;
    if (c == null || !mounted || !_wasActive) return;
    await c.setVolume(_muted ? 0 : 1);
    final other = _playing;
    if (other != null && !identical(other, this)) other._ctrl?.pause();
    _playing = this;
    if (!_loop &&
        c.value.duration > Duration.zero &&
        c.value.position >= c.value.duration) {
      await c.seekTo(Duration.zero);
    }
    await c.play();
    if (mounted) setState(() {});
  }

  void _pause() {
    final c = _ctrl;
    if (c != null && c.value.isPlaying) c.pause();
    if (identical(_playing, this)) _playing = null;
  }

  @override
  void didUpdateWidget(PostAudioRow old) {
    super.didUpdateWidget(old);
    if (old.loop != widget.loop && _loop != widget.loop) {
      _loop = widget.loop;
      _ctrl?.setLooping(_loop);
    }
    // A new file (the composer swapped the track): drop the old player. A
    // URL arriving next to the same bytes (the upload landed) is not one:
    // the row keeps playing the local file.
    final newBytes = !identical(old.bytes, widget.bytes);
    final newUrl = widget.bytes == null && old.url != widget.url;
    if (newBytes) _file = M4a.read(widget.bytes);
    if (newBytes || newUrl) {
      _disposeController();
      if (widget.eager) _open();
    }
  }

  @override
  void dispose() {
    _playback?.removeListener(_syncPlayback);
    _playback?.scrollTick.removeListener(_measure);
    _playback?.mutedChoice.removeListener(_followMute);
    final id = widget.playbackId;
    if (id != null) _playback?.forget(id);
    appRouteObserver.unsubscribe(this);
    _bars.dispose();
    _disposeController();
    super.dispose();
  }

  void _disposeController() {
    if (identical(_playing, this)) _playing = null;
    final c = _ctrl;
    _ctrl = null;
    _opening = null;
    c?.removeListener(_onTick);
    c?.dispose();
  }

  /// The post's track from the disk cache, fetched whole on the first play
  /// and played from the file after that, like the feed's images and videos.
  /// Null on web, or when the fetch fails: the caller streams the URL instead.
  Future<VideoPlayerController?> _cachedController(String url) async {
    if (kIsWeb) return null;
    try {
      var path = await _audioCache.getFilePath(url);
      // The cache keeps an audio extension only when the URL has one; the
      // SSPs name audio `.bin`. AVPlayer picks the decoder from the file's
      // name, so iOS and macOS play a named copy from the temp dir.
      final ext = _extForMime(widget.mimeType);
      final lower = path.toLowerCase();
      if ((Platform.isIOS || Platform.isMacOS) &&
          ext != null &&
          !_audioExtensions.any(lower.endsWith)) {
        final dir = await getTemporaryDirectory();
        final named = File('${dir.path}${Platform.pathSeparator}'
            'pac_${path.split(Platform.pathSeparator).last}$ext');
        if (!await named.exists()) await File(path).copy(named.path);
        path = named.path;
      }
      return VideoPlayerController.file(File(path));
    } catch (_) {
      return null;
    }
  }

  /// Open the file once. Local bytes go to the temp dir first (video_player
  /// reads files and URLs, not memory).
  Future<void> _open() {
    return _opening ??= () async {
      VideoPlayerController c;
      try {
        final url = widget.url;
        final bytes = widget.bytes;
        if (bytes != null && !kIsWeb) {
          final dir = await getTemporaryDirectory();
          final name = widget.filename ?? 'audio';
          final ext = name.contains('.') ? name.split('.').last : 'bin';
          final file = File(
              '${dir.path}${Platform.pathSeparator}par_${Object.hash(name, bytes.length)}.$ext');
          if (!await file.exists()) {
            await file.writeAsBytes(bytes, flush: true);
          }
          c = VideoPlayerController.file(file);
        } else if (url != null) {
          c = await _cachedController(url) ??
              VideoPlayerController.networkUrl(Uri.parse(url));
        } else {
          throw StateError('no audio source yet');
        }
        await c.initialize();
      } catch (_) {
        if (mounted) setState(() => _failed = true);
        return;
      }
      if (!mounted) {
        c.dispose();
        return;
      }
      await c.setLooping(_loop);
      await c.setVolume(_muted ? 0 : 1);
      c.addListener(_onTick);
      setState(() => _ctrl = c);
      final d = c.value.duration;
      if (d > Duration.zero) widget.onDuration?.call(d);
    }();
  }

  void _onTick() {
    if (!mounted) return;
    final c = _ctrl;
    if (c == null) return;
    if (c.value.isPlaying && !_bars.isAnimating) _bars.repeat();
    if (!c.value.isPlaying && _bars.isAnimating) _bars.stop();
    setState(() {});
  }

  Future<void> _togglePlay() async {
    if (_failed) return;
    await _open();
    final c = _ctrl;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      if (identical(_playing, this)) _playing = null;
    } else {
      // A tap on a waiting row claims the list's slot, like a video tile's
      // poster tap; the slot's own sync then plays it. Nothing to do here.
      final id = widget.playbackId;
      final playback = _playback;
      if (id != null && playback != null && playback.activeId != id) {
        playback.claim(id);
        return;
      }
      final other = _playing;
      if (other != null && !identical(other, this)) other._ctrl?.pause();
      _playing = this;
      // At the end of a non-looping track, play again from the top.
      if (!_loop &&
          c.value.duration > Duration.zero &&
          c.value.position >= c.value.duration) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
    }
  }

  void _toggleLoop() {
    setState(() => _loop = !_loop);
    _ctrl?.setLooping(_loop);
    widget.onLoopChanged?.call(_loop);
  }

  /// A mute toggled on a video in the same list reaches this row too.
  void _followMute() {
    final m = _playback?.muted;
    if (m == null || m == _muted || !mounted) return;
    setState(() => _muted = m);
    _ctrl?.setVolume(_muted ? 0 : 1);
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _ctrl?.setVolume(_muted ? 0 : 1);
    // The choice travels with the list's slot (the video pill does the same).
    _playback?.setMuted(_muted);
  }

  Future<void> _seekTo(double fraction) async {
    await _open();
    final c = _ctrl;
    if (c == null) return;
    final d = c.value.duration;
    if (d <= Duration.zero) return;
    await c.seekTo(d * fraction.clamp(0.0, 1.0));
  }

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    final mm = h > 0 ? m.toString().padLeft(2, '0') : m.toString();
    return '${h > 0 ? '$h:' : ''}$mm:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    final fg = PostAudioRow.foregroundOn(color);
    final dim = color.withValues(alpha: 0.6);
    final playing = _isPlaying;
    final total = _duration;
    final frac = _scrub ??
        (total > Duration.zero
            ? (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
            : 0.0);
    final shown = _scrub != null ? total * _scrub! : _position;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Play / pause: a disc filled with the colour.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePlay,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: _opening != null && _ctrl == null && !_failed
                ? Padding(
                    padding: const EdgeInsets.all(9),
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: fg),
                  )
                : Icon(
                    _failed
                        ? Icons.error_outline_rounded
                        : playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                    size: 20,
                    color: fg,
                  ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (playing) ...[
                    const SizedBox(width: 6),
                    _LiveBars(animation: _bars, color: color),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  _time(_fmt(shown), dim),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _ScrubLine(
                      fraction: frac,
                      color: color,
                      wave: widget.wave && _file.levels.isNotEmpty ? _file : null,
                      onStart: (f) => setState(() => _scrub = f),
                      onUpdate: (f) => setState(() => _scrub = f),
                      onEnd: (f) {
                        setState(() => _scrub = null);
                        _seekTo(f);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  _time(_fmt(total), dim),
                ],
              ),
            ],
          ),
        ),
        if (widget.showLoopAndMute) ...[
        const SizedBox(width: 8),
        VideoGlassButton(
          icon: Icons.repeat_rounded,
          size: 28,
          iconSize: 15,
          color: _loop ? color : dim,
          slashed: !_loop,
          tooltip: context.l10n.mediaTooltipLoop,
          onTap: _toggleLoop,
        ),
        const SizedBox(width: 6),
        VideoGlassButton(
          icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          size: 28,
          iconSize: 15,
          color: _muted ? dim : color,
          tooltip: _muted
              ? context.l10n.mediaTooltipUnmute
              : context.l10n.mediaTooltipMute,
          onTap: _toggleMute,
        ),
        ],
        if (widget.onRemove != null) ...[
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onRemove,
            child: SizedBox(
              width: 28,
              height: 28,
              child: Icon(Icons.close_rounded, size: 16, color: dim),
            ),
          ),
        ],
      ],
    );
  }

  Widget _time(String s, Color c) => Text(
        s,
        style: TextStyle(
          color: c,
          fontSize: 10.5,
          height: 1,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
}

/// Four small bars bouncing while the track plays.
class _LiveBars extends StatelessWidget {
  final Animation<double> animation;
  final Color color;
  const _LiveBars({required this.animation, required this.color});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, __) {
        final t = animation.value;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Container(
                width: 2.5,
                // Each bar on its own phase of one sine.
                height: 4 + 8 * (0.5 + 0.5 * math.sin((t + i * 0.2) * 2 * math.pi)),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

}

/// The 2 px line with its knob; the touch strip is 16 px tall so a finger
/// can find it. Drag or tap to seek. With a [wave], the bars of its sound.
class _ScrubLine extends StatelessWidget {
  final double fraction;
  final Color color;
  final M4a? wave;
  final ValueChanged<double> onStart;
  final ValueChanged<double> onUpdate;
  final ValueChanged<double> onEnd;

  const _ScrubLine({
    required this.fraction,
    required this.color,
    this.wave,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      double frac(Offset p) => w <= 0 ? 0 : (p.dx / w).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => onStart(frac(d.localPosition)),
        onTapUp: (d) => onEnd(frac(d.localPosition)),
        onHorizontalDragStart: (d) => onStart(frac(d.localPosition)),
        onHorizontalDragUpdate: (d) => onUpdate(frac(d.localPosition)),
        onHorizontalDragEnd: (_) => onEnd(fraction),
        child: SizedBox(
          height: wave == null ? 16 : 28,
          child: CustomPaint(
            painter: wave == null
                ? _ScrubPainter(fraction: fraction, color: color)
                : _WavePainter(wave: wave!, fraction: fraction, color: color),
          ),
        ),
      );
    });
  }
}

/// A bar per slice of the sound: what was played in full colour, the rest dim.
class _WavePainter extends CustomPainter {
  final M4a wave;
  final double fraction;
  final Color color;
  const _WavePainter({required this.wave, required this.fraction, required this.color});

  static const double _bar = 2.5, _step = 4.5;

  @override
  void paint(Canvas canvas, Size size) {
    final n = (size.width + _step - _bar) ~/ _step;
    final bars = wave.bars(n);
    if (bars.isEmpty) return;
    final step = n == 1 ? 0.0 : (size.width - _bar) / (n - 1);
    final all = Path();
    for (final (i, v) in bars.indexed) {
      final h = _bar + (size.height - _bar) * v;
      all.addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(i * step, (size.height - h) / 2, _bar, h), const Radius.circular(_bar / 2)));
    }
    canvas.drawPath(all, Paint()..color = color.withValues(alpha: 0.35));
    if (fraction <= 0) return;
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * fraction, size.height));
    canvas.drawPath(all, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.fraction != fraction || old.color != color || !identical(old.wave, wave);
}

class _ScrubPainter extends CustomPainter {
  final double fraction;
  final Color color;
  const _ScrubPainter({required this.fraction, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final track = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), track);
    final x = size.width * fraction;
    if (x > 0) canvas.drawLine(Offset(0, y), Offset(x, y), fill);
    canvas.drawCircle(Offset(x, y), 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      old.fraction != fraction || old.color != color;
}
