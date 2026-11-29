import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:lottie/lottie.dart';
import 'package:path_provider/path_provider.dart';

/// Animated versions of common emoji (Noto Emoji Animation, Google, CC BY 4.0).
///
/// Display only: what is sent stays a plain emoji. A message that is a single
/// emoji, and the reaction chips, show the animation when one exists.
///
/// Where the files come from, in order:
/// 1. the ~50 bundled in `assets/animated_emoji/` (listed in its `index.json`);
/// 2. files downloaded before, in the app support folder (`animated_emoji/`);
/// 3. Google's server, fetched the first time and kept on disk.
///
/// `index.json` also lists every emoji Google animates, so a lookup for an
/// emoji outside the set costs nothing and never touches the network.
class AnimatedEmojiStore {
  AnimatedEmojiStore._();
  static final AnimatedEmojiStore instance = AnimatedEmojiStore._();

  static const _indexAsset = 'assets/animated_emoji/index.json';
  static const _assetDir = 'assets/animated_emoji/';
  static const _downloadTimeout = Duration(seconds: 15);

  Future<void>? _ready;
  Set<String> _all = const {};
  Set<String> _bundled = const {};
  String _urlPattern = '';
  Directory? _dir;

  /// Parsed animations, kept for the session (a chat repeats the same few).
  final Map<String, Future<LottieComposition?>> _compositions = {};

  Future<void> _init() => _ready ??= () async {
        try {
          final raw = await rootBundle.loadString(_indexAsset);
          final j = jsonDecode(raw) as Map<String, dynamic>;
          _all = (j['all'] as List).cast<String>().toSet();
          _bundled = (j['bundled'] as List).cast<String>().toSet();
          _urlPattern = j['url'] as String;
        } catch (e) {
          debugPrint('[animated_emoji] index not loaded: $e');
        }
        if (!kIsWeb) {
          try {
            final base = await getApplicationSupportDirectory();
            _dir = Directory('${base.path}${Platform.pathSeparator}animated_emoji');
          } catch (_) {}
        }
      }();

  /// The set's key for [text] when it is exactly one emoji Google animates,
  /// else null. Keys are code points in hex joined by `_` (`1f602`,
  /// `2764_fe0f`); the set sometimes drops the trailing `fe0f`, so both are
  /// tried. Call after [ensureReady].
  String? keyFor(String text) {
    final t = text.trim();
    if (t.isEmpty || t.length > 16) return null;
    final key = t.runes.map((r) => r.toRadixString(16)).join('_');
    if (_all.contains(key)) return key;
    final bare = key.replaceAll('_fe0f', '');
    if (_all.contains(bare)) return bare;
    return null;
  }

  Future<void> ensureReady() => _init();

  bool get isReady => _all.isNotEmpty;

  /// The animation for [key], or null when it cannot be had (offline, server
  /// gone). Never throws.
  Future<LottieComposition?> composition(String key) =>
      _compositions.putIfAbsent(key, () => _load(key).then((c) {
            // A failed download is not remembered, so a later message retries.
            if (c == null) _compositions.remove(key);
            return c;
          }));

  Future<LottieComposition?> _load(String key) async {
    await _init();
    try {
      final bytes = await _bytes(key);
      if (bytes == null) return null;
      return await LottieComposition.fromBytes(bytes);
    } catch (e) {
      debugPrint('[animated_emoji] $key not usable: $e');
      return null;
    }
  }

  Future<Uint8List?> _bytes(String key) async {
    if (_bundled.contains(key)) {
      final data = await rootBundle.load('$_assetDir$key.json');
      return data.buffer.asUint8List();
    }
    final dir = _dir;
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}$key.json');
    if (await file.exists()) return file.readAsBytes();

    final url = _urlPattern.replaceAll('{codepoint}', key);
    final res = await http.get(Uri.parse(url)).timeout(_downloadTimeout);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      debugPrint('[animated_emoji] $key: http ${res.statusCode}');
      return null;
    }
    // Write beside, then rename, so a cut download never leaves half a file.
    await dir.create(recursive: true);
    final tmp = File('${file.path}.part');
    await tmp.writeAsBytes(res.bodyBytes, flush: true);
    await tmp.rename(file.path);
    return res.bodyBytes;
  }
}

/// An emoji that plays its animation [plays] times when it appears, then
/// rests on its last frame. With [interactive], a tap plays it again and a
/// tap while it plays stops it. Until the animation is ready (or when there
/// is none) the plain emoji is shown at the same size.
class AnimatedEmoji extends StatefulWidget {
  final String emoji;
  final double size;
  final int plays;
  final bool interactive;

  const AnimatedEmoji({
    super.key,
    required this.emoji,
    required this.size,
    this.plays = 3,
    this.interactive = true,
  });

  @override
  State<AnimatedEmoji> createState() => _AnimatedEmojiState();
}

class _AnimatedEmojiState extends State<AnimatedEmoji>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  LottieComposition? _composition;
  int _played = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener(_onStatus);
    _resolve();
  }

  @override
  void didUpdateWidget(covariant AnimatedEmoji old) {
    super.didUpdateWidget(old);
    if (old.emoji != widget.emoji) {
      _controller.stop();
      _composition = null;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final store = AnimatedEmojiStore.instance;
    await store.ensureReady();
    final key = store.keyFor(widget.emoji);
    if (key == null) return;
    final emoji = widget.emoji;
    final c = await store.composition(key);
    if (!mounted || c == null || widget.emoji != emoji) return;
    setState(() => _composition = c);
    _controller.duration = c.duration;
    _start();
  }

  void _start() {
    _played = 0;
    _controller.forward(from: 0);
  }

  void _onStatus(AnimationStatus s) {
    if (s != AnimationStatus.completed) return;
    _played++;
    if (_played < widget.plays) _controller.forward(from: 0);
  }

  void _onTap() {
    if (_composition == null) return;
    if (_controller.isAnimating) {
      _controller.stop();
    } else {
      _start();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _composition;
    final Widget child = c == null
        ? Center(
            child: Text(
              widget.emoji,
              style: TextStyle(fontSize: widget.size * 0.8, height: 1.0),
            ),
          )
        : Lottie(composition: c, controller: _controller);
    final box = SizedBox(width: widget.size, height: widget.size, child: child);
    if (!widget.interactive) return box;
    return GestureDetector(onTap: _onTap, child: box);
  }
}
