import 'package:flutter/material.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';

/// One thing written in the registry. [kind] is its place in [AppLocalizations.entries];
/// -1 is the person connecting.
class Entry {
  final int id, kind;
  final Color color;
  const Entry(this.id, this.kind, this.color);
}

/// The registry being written: a new line comes in at the bottom, is locked to
/// the one before it, and the old ones leave through the top.
class RegistryBook extends StatelessWidget {
  final List<Entry> entries;

  /// 0 when the last entry has just arrived, 1 when the next one does.
  final Animation<double> beat;
  const RegistryBook({super.key, required this.entries, required this.beat});

  static const row = 26.0;

  /// Under the last line, where the next one comes out of nothing.
  static const foot = 14.0;
  static const icons = [
    Icons.person_rounded,
    Icons.how_to_vote_rounded,
    Icons.payments_rounded,
    Icons.badge_rounded,
    Icons.gavel_rounded,
    Icons.edit_rounded,
    Icons.token_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent
        ],
        stops: [
          0,
          (row * 1.6 / r.height).clamp(0.0, .6),
          1 - foot / r.height,
          1
        ],
      ).createShader(r),
      child: ClipRect(
        child: AnimatedBuilder(
          animation: beat,
          builder: (_, __) {
            final up = Curves.easeOutCubic
                .transform((beat.value / .28).clamp(0.0, 1.0));
            // The link grows down from the line before, then the lock closes.
            final tied = Curves.easeInOut
                .transform(((beat.value - .22) / .3).clamp(0.0, 1.0));
            final locked = Curves.easeOutBack
                .transform(((beat.value - .52) / .16).clamp(0.0, 1.0));
            return OverflowBox(
              alignment: Alignment.bottomCenter,
              maxHeight: double.infinity,
              child: Transform.translate(
                offset: Offset(0, (1 - up) * row - foot),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, e) in entries.indexed)
                      Opacity(
                        key: ValueKey(e.id),
                        opacity: i == entries.length - 1 ? up : 1,
                        child: _line(
                          t,
                          w,
                          e,
                          i == 0 ? 0 : (i == entries.length - 1 ? tied : 1),
                          i == entries.length - 1 ? locked : 1,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _line(
      GlassTokens t, AppLocalizations w, Entry e, double tied, double locked) {
    final done = locked.clamp(0.0, 1.0);
    return SizedBox(
      height: row,
      child: Row(
        children: [
          SizedBox(
            width: 18,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // What ties it to the line before.
                Expanded(
                  child: FractionallySizedBox(
                    alignment: Alignment.topCenter,
                    heightFactor: tied,
                    child: Container(
                        width: 2,
                        color: t.connectedAccent.withValues(alpha: .7)),
                  ),
                ),
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                      color: e.color, borderRadius: BorderRadius.circular(7)),
                  child: Icon(
                    e.kind < 0 ? Icons.link_rounded : icons[e.kind],
                    size: 12,
                    color: const Color(0xFF101014),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                e.kind < 0 ? w.tourYouJoined : tourEntries(w)[e.kind],
                maxLines: 1,
                softWrap: false,
                // The rows don't grow, and a text taller than its row fades.
                textScaler: TextScaler.noScaling,
                overflow: TextOverflow.fade,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: Color.lerp(t.connectedAccent, t.starkWhite, done),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Transform.scale(
              scale: locked,
              child:
                  Icon(Icons.lock_rounded, size: 12, color: t.connectedAccent),
            ),
          ),
        ],
      ),
    );
  }
}
