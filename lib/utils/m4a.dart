import 'dart:math' as math;
import 'dart:typed_data';

/// What an M4A voice note says about itself, read from the file with nothing
/// decoded: how long it is, and how loud each slice of it is.
class M4a {
  final Duration length;

  /// How loud each slice (about 23 ms) is. Empty when the file does not tell:
  /// not AAC, or in stereo.
  final List<double> levels;

  const M4a._(this.length, this.levels);
  static const none = M4a._(Duration.zero, []);

  /// Never throws: a file that is something else gives [none].
  factory M4a.read(Uint8List? bytes) {
    if (bytes == null) return none;
    try {
      final r = _Reader(bytes);
      final moov = r.box(0, bytes.length, 'moov');
      if (moov == null) return none;
      return M4a._(r.length(moov), r.levels(moov));
    } on RangeError {
      return none; // cut short, or not what its boxes say
    }
  }

  /// [n] bars, 0 to 1, for a drawing of it.
  List<double> bars(int n) {
    if (levels.isEmpty || n < 1) return const [];
    final out = List.generate(n, (i) {
      final from = i * levels.length ~/ n;
      final to = math.max(from + 1, (i + 1) * levels.length ~/ n);
      var sum = 0.0;
      for (var k = from; k < to; k++) {
        sum += levels[k];
      }
      return sum / (to - from);
    });
    // the quiet of the place is the floor
    final sorted = [...out]..sort();
    final floor = sorted[n ~/ 8], range = math.max(sorted.last - floor, floor);
    if (range <= 0) return List.filled(n, 0);
    return [for (final v in out) math.pow(((v - floor) / range).clamp(0.0, 1.0), 0.7).toDouble()];
  }
}

typedef _Box = ({int from, int to});

class _Reader {
  final Uint8List b;
  final ByteData d;
  _Reader(this.b) : d = ByteData.sublistView(b);

  _Box? box(int from, int to, String type) {
    for (var at = from; at + 8 <= to;) {
      var size = d.getUint32(at), head = 8;
      if (size == 1) {
        size = _u64(at + 8);
        head = 16;
      } else if (size == 0) {
        size = to - at; // up to the end
      }
      if (size < head || at + size > to) return null;
      if (String.fromCharCodes(b, at + 4, at + 8) == type) return (from: at + head, to: at + size);
      at += size;
    }
    return null;
  }

  // not getUint64: the web has none
  int _u64(int at) => d.getUint32(at) * 0x100000000 + d.getUint32(at + 4);

  Duration length(_Box moov) {
    final h = box(moov.from, moov.to, 'mvhd');
    if (h == null) return Duration.zero;
    final long = b[h.from] == 1; // 64-bit times
    final scale = d.getUint32(h.from + (long ? 20 : 12));
    final n = long ? _u64(h.from + 24) : d.getUint32(h.from + 16);
    if (scale == 0 || n / scale > 86400) return Duration.zero; // a day: "not known"
    return Duration(milliseconds: (n * 1000 / scale).round());
  }

  /// Each AAC slice of one channel starts with 3 bits of what it is (0), 4 of
  /// which one, and 8 of its gain, in steps of 1.5 dB.
  List<double> levels(_Box moov) {
    _Box? at = moov;
    for (final t in const ['trak', 'mdia', 'minf', 'stbl']) {
      at = at == null ? null : box(at.from, at.to, t);
    }
    if (at == null) return const [];
    final kind = box(at.from, at.to, 'stsd');
    if (kind == null || String.fromCharCodes(b, kind.from + 12, kind.from + 16) != 'mp4a') return const [];
    final sizes = box(at.from, at.to, 'stsz'), runs = box(at.from, at.to, 'stsc');
    final short = box(at.from, at.to, 'stco'), chunks = short ?? box(at.from, at.to, 'co64');
    if (sizes == null || runs == null || chunks == null) return const [];

    final same = d.getUint32(sizes.from + 4), count = d.getUint32(sizes.from + 8);
    final nRuns = d.getUint32(runs.from + 4), nChunks = d.getUint32(chunks.from + 4);
    final out = <double>[];
    var k = 0, run = 0;
    for (var c = 0; c < nChunks; c++) {
      while (run + 1 < nRuns && d.getUint32(runs.from + 8 + 12 * (run + 1)) <= c + 1) {
        run++;
      }
      var pos = short != null ? d.getUint32(chunks.from + 8 + 4 * c) : _u64(chunks.from + 8 + 8 * c);
      for (var i = d.getUint32(runs.from + 12 + 12 * run); i > 0 && k < count; i--, k++) {
        final size = same != 0 ? same : d.getUint32(sizes.from + 12 + 4 * k);
        if (size >= 2) {
          if (b[pos] >> 5 != 0) return const [];
          final gain = (b[pos] << 7 | b[pos + 1] >> 1) & 0xff;
          out.add(math.pow(10, gain * 1.505 / 20).toDouble());
        }
        pos += size;
      }
    }
    // the first two slices are the encoder's run-up
    return out.length > 4 ? out.sublist(2) : const [];
  }
}
