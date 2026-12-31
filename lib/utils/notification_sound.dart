import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:publicos_core/publicos_core.dart';

/// Singleton that generates a short bell chime in memory and plays it
/// for incoming messages. Togglable via [enabled] / [setEnabled].
///
/// Ported from old_lib/notification_sound.dart (the pre-glass desktop's
/// chime, restored with Messages M3: chime on ALL
/// incoming messages, toggle in the Chat-settings dialog). One delta: the
/// preference moved from SharedPreferences to PublicOSSettings
/// (`chat_chime_enabled`), the desktop's settings store. The bell itself is
/// synthesized — C6 + G6 + C7 with exponential decay — so no audio asset
/// exists or is needed.
class NotificationSound {
  static final NotificationSound instance = NotificationSound._();
  NotificationSound._();

  static const _settingKey = 'chat_chime_enabled';

  AudioPlayer? _player;
  String? _chimePath;
  DateTime? _lastPlayed;

  bool get enabled => MessageSounds.now.value != MessageSounds.silence;

  /// Call once at app start (e.g. in AppShell.initState).
  Future<void> init() async {
    try {
      // the switch from before the sounds: off is silence
      final off = (await PublicOSSettings.getSetting(_settingKey))?.value == 'false';
      if (off && !await MessageSounds.isPicked()) await MessageSounds.choose(MessageSounds.silence);
      await MessageSounds.current();
    } catch (_) {}

    // Generate chime WAV and write to temp file once
    final wavBytes = _generateChime();
    final file = File('${Directory.systemTemp.path}/publicos_chime.wav');
    await file.writeAsBytes(wavBytes, flush: true);
    _chimePath = file.path;

    _player = AudioPlayer();
    await _player!.setReleaseMode(ReleaseMode.stop);
    await _player!.setVolume(0.7);
  }

  /// Toggle the chime on/off and persist the preference.
  /// Off is silence; on again starts from the standard sound.
  Future<void> setEnabled(bool value) async {
    if (value == enabled) return;
    await MessageSounds.choose(value ? MessageSounds.standard : MessageSounds.silence);
  }

  /// Play the chime if enabled. Rate-limited to once per 2 seconds.
  Future<void> play() async {
    if (_player == null || await MessageSounds.current() == MessageSounds.silence) return;

    final now = DateTime.now();
    if (_lastPlayed != null &&
        now.difference(_lastPlayed!).inMilliseconds < 2000) {
      return;
    }
    _lastPlayed = now;

    await playForced();
  }

  /// Play unconditionally — no rate limit, ignores enabled state. (The
  /// settings dialog uses this to preview the bell.)
  Future<void> playForced() async => preview(await MessageSounds.current());

  /// Plays [sound] once: a file of ours, or the bell made here.
  Future<void> preview(MessageSound sound) async {
    if (_player == null) return;
    try {
      await _player!.stop();
      if (sound == MessageSounds.silence) return;
      final path = sound == MessageSounds.device ? _chimePath : await _fileOf(sound);
      if (path == null) return;
      await _player!.play(DeviceFileSource(path));
    } catch (_) {}
  }

  final Map<String, String> _files = {};

  /// The player takes a file: each sound is written out the first time.
  Future<String> _fileOf(MessageSound s) async {
    final had = _files[s.id];
    if (had != null) return had;
    final f = File('${Directory.systemTemp.path}/publicos_${s.id}.wav');
    await f.writeAsBytes(await MessageSounds.bytesOf(s), flush: true);
    return _files[s.id] = f.path;
  }

  /// Generate a pleasant short bell chime as a WAV byte array.
  ///
  /// C6 (1046.5 Hz) + G6 (1568 Hz) + C7 (2093 Hz) — a bright perfect fifth
  /// with octave harmonic, exponential decay over 250 ms.
  Uint8List _generateChime() {
    const sampleRate = 44100;
    const durationMs = 250;
    const numSamples = sampleRate * durationMs ~/ 1000;

    final samples = Int16List(numSamples);
    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final progress = i / numSamples;
      final decay = exp(-progress * 5.0);
      final sample = (sin(2 * pi * 1046.5 * t) * 0.45 +
              sin(2 * pi * 1568.0 * t) * 0.25 +
              sin(2 * pi * 2093.0 * t) * 0.15) *
          decay;
      samples[i] = (sample * 32767 * 0.5).round().clamp(-32768, 32767);
    }

    final dataSize = numSamples * 2;
    final buffer = ByteData(44 + dataSize);

    // RIFF header
    _writeAscii(buffer, 0, 'RIFF');
    buffer.setUint32(4, 36 + dataSize, Endian.little);
    _writeAscii(buffer, 8, 'WAVE');

    // fmt chunk
    _writeAscii(buffer, 12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little); // PCM
    buffer.setUint16(22, 1, Endian.little); // mono
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    buffer.setUint16(32, 2, Endian.little); // block align
    buffer.setUint16(34, 16, Endian.little); // bits per sample

    // data chunk
    _writeAscii(buffer, 36, 'data');
    buffer.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < numSamples; i++) {
      buffer.setInt16(44 + i * 2, samples[i], Endian.little);
    }

    return buffer.buffer.asUint8List();
  }

  void _writeAscii(ByteData buffer, int offset, String str) {
    for (int i = 0; i < str.length; i++) {
      buffer.setUint8(offset + i, str.codeUnitAt(i));
    }
  }

  void dispose() {
    _player?.dispose();
  }
}
