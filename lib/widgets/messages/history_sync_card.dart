import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/messages/messages_backup.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/utils/keep_screen_on.dart';

/// What the chat with oneself shows of a history sync: an ask, with a button on
/// every device but the one that asked, and the answer, with a button only on
/// the one that did, while its files are on the server. The work is
/// `PublicOSMessagesSync` in Core; **the two buttons are the only thing that
/// makes a device send its chats or take in others.**
class HistorySyncCard extends StatefulWidget {
  const HistorySyncCard({super.key, required this.content, required this.messageId, required this.ink, required this.paper});
  final HistorySync content;
  final String? messageId;

  /// The colours of the bubble it is in: its text, and its fill.
  final Color ink, paper;

  /// Whether an answer's files are on the server; a test puts its own.
  @visibleForTesting
  static Future<bool> Function(String id) look = PublicOSMessagesSync.isThere;

  @override
  State<HistorySyncCard> createState() => _HistorySyncCardState();
}

class _HistorySyncCardState extends State<HistorySyncCard> {
  late final _asked = PublicOSMessagesSync.watch(widget.messageId!);
  late final _ready = PublicOSMessagesSync.watchReady(widget.messageId!);

  /// Whether the answer's files are on the server: looked at once, when there is
  /// a button to decide about.
  Future<bool>? _there;

  Future<void> _answer() async {
    await keepScreenOn(true);
    try {
      await PublicOSMessagesSync.answer(widget.messageId!);
    } finally {
      await keepScreenOn(false);
    }
  }

  Future<void> _bring() async {
    await keepScreenOn(true);
    try {
      await PublicOSMessagesSync.bring(widget.messageId!);
    } finally {
      await keepScreenOn(false);
    }
  }

  String _name(String? device) => device == null || device.isEmpty ? context.l10n.historySyncOtherDevice : device;

  static String _short(String key) => key.length < 12 ? key : '${key.substring(0, 6)}…${key.substring(key.length - 4)}';

  @override
  Widget build(BuildContext context) {
    if (widget.messageId == null) return _frame(context.l10n.historySyncAnswered(_name(widget.content.device)));
    return widget.content is HistoryAsk ? _askBubble() : _readyBubble();
  }

  Widget _readyBubble() {
    final l10n = context.l10n, from = _name(widget.content.device);
    return StreamBuilder(
      stream: _ready,
      builder: (context, snap) => ValueListenableBuilder(
        valueListenable: PublicOSMessagesSync.work,
        builder: (context, all, _) {
          final a = snap.data, work = all[widget.messageId];
          if (a == null || !a.forMe) return _frame(l10n.historySyncAnswered(from));
          switch (work?.step) {
            case HistorySyncStep.bringing:
              return _frame(l10n.historySyncReady, line: l10n.historySyncBringing(from), busy: true, done: _done(work!));
            case HistorySyncStep.got:
              return _frame(l10n.historySyncFrom(from), line: l10n.chatsBackupGotBody(work!.added));
            case HistorySyncStep.failed when !a.late:
              return _frame(l10n.historySyncReady,
                  line: chatsBackupProblem(l10n, work!.error), button: l10n.historySyncTryAgain, onPressed: _bring);
            default:
          }
          if (a.late) return _frame(l10n.historySyncAnswered(from), line: l10n.historySyncNoFile);
          return FutureBuilder(
            future: _there ??= HistorySyncCard.look(widget.messageId!),
            builder: (context, there) {
              if (there.connectionState != ConnectionState.done) {
                return _frame(l10n.historySyncAnswered(from), line: l10n.messagesSettingsSheetSspBackupChecking);
              }
              if (there.hasError) {
                return _frame(l10n.historySyncAnswered(from),
                    line: l10n.messagesSettingsSheetSspBackupCheckFailed,
                    button: l10n.historySyncTryAgain,
                    onPressed: () => setState(() => _there = null));
              }
              if (there.data != true) return _frame(l10n.historySyncAnswered(from), line: l10n.historySyncNoFile);
              return _frame(l10n.historySyncReady,
                  line: l10n.historySyncReadyBody(from, _short(a.signer)), button: l10n.chatsBackupGet, onPressed: _bring);
            },
          );
        },
      ),
    );
  }

  Widget _askBubble() {
    final l10n = context.l10n;
    return StreamBuilder(
      stream: _asked,
      builder: (context, snap) => ValueListenableBuilder(
        valueListenable: PublicOSMessagesSync.work,
        builder: (context, all, _) {
          final ask = snap.data, work = all[widget.messageId];
          if (ask == null) return _frame(l10n.historySyncTheirs(_name(widget.content.device)));
          final mine = PublicOSMessagesSync.isMine(ask.signer), from = _name(ask.answeredBy);
          final title = mine ? l10n.historySyncMine : l10n.historySyncTheirs(_name(widget.content.device));
          switch (work?.step) {
            case HistorySyncStep.preparing:
              return _frame(title, line: l10n.historySyncPreparing, busy: true);
            case HistorySyncStep.uploading:
              return _frame(title,
                  line: l10n.historySyncUploading(work!.total == 0 ? 0 : work.sent * 100 ~/ work.total), busy: true, done: _done(work));
            case HistorySyncStep.failed when !ask.late && ask.answeredBy == null:
              return _frame(title,
                  line: chatsBackupProblem(l10n, work!.error),
                  button: l10n.historySyncTryAgain,
                  onPressed: _answer);
            default:
          }
          if (ask.answeredBy != null) return _frame(title, line: mine ? l10n.historySyncAnswered(from) : l10n.historySyncFrom(from));
          if (ask.late) return _frame(title, line: l10n.historySyncLate);
          if (mine) return _frame(title, line: l10n.historySyncWaiting);
          return _frame(title, line: l10n.historySyncCheck(_short(ask.signer)), button: l10n.historySyncButton, onPressed: _answer);
        },
      ),
    );
  }

  /// How much of the bar is full; null while there is nothing to tell yet.
  static double? _done(HistorySyncWork w) => w.sent == 0 || w.total == 0 ? null : w.sent / w.total;

  Widget _frame(String title, {String? line, bool busy = false, double? done, String? button, VoidCallback? onPressed}) {
    TextStyle style(double size, FontWeight weight, double alpha) => TextStyle(
        fontFamily: 'SpaceGrotesk', color: widget.ink.withValues(alpha: alpha), fontSize: size, fontWeight: weight, height: 1.35);
    // one width, so it does not jump as its words change
    return SizedBox(
      width: 250,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(Icons.sync_rounded, size: 18, color: widget.ink),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: style(14, FontWeight.w700, 1))),
              ]),
              if (line != null) ...[const SizedBox(height: 6), Text(line, style: style(12.5, FontWeight.w400, 0.75))],
              if (busy) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                    value: done, minHeight: 3, color: widget.ink, backgroundColor: widget.ink.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(2)),
              ],
              if (button != null) ...[
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                      backgroundColor: widget.ink,
                      foregroundColor: widget.paper,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: Text(button,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 14, fontWeight: FontWeight.w700)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
