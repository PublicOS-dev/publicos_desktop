import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/router_helpers.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/utils/keep_screen_on.dart';
import 'package:publicos_desktop/widgets/error/error_l10n.dart';
import 'package:publicos_desktop/widgets/fullscreen_overlay.dart';

/// Moving the chats to another install of the same key: [backUpChats] puts a
/// locked copy on the account's server for 24 hours, [getChatsBackup] brings it
/// in at any time, [offerChatsBackup] offers it when a new install opens. All
/// the work is `PublicOSMessagesBackup` in Core.

const _tag = 'BackupUI';

String _mb(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb < 0.1 ? '0.1' : mb.toStringAsFixed(1);
}

String _when(BuildContext context, String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  return t == null ? '?' : DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag()).add_Hm().format(t);
}

Future<void> backUpChats(BuildContext context) async {
  final l10n = context.l10n;
  if (!await askAboutChatsBackup(context, l10n.chatsBackupMake, l10n.chatsBackupMakeBody, l10n.chatsBackupMakeButton)) return;
  if (!context.mounted) return;
  final cancel = Completer<void>();
  late final TransactionOverlayController overlay;
  overlay = FullscreenOverlay.showBlocking(context, l10n.messagesSettingsSheetSspBackupWorking,
      cancelLabel: l10n.messagesSettingsSheetSspBackupCancel, onCancel: () {
    if (cancel.isCompleted) return;
    cancel.complete();
    overlay.hideCancel();
    overlay.updateMessage(l10n.messagesSettingsSheetSspBackupCancelling);
  });
  await keepScreenOn(true);
  PediaFile? made;
  Object? failure;
  try {
    made = await PublicOSMessagesBackup.backUp(
        cancelTrigger: cancel.future,
        onProgress: (sent, total) {
          if (cancel.isCompleted) return;
          if (sent >= total) overlay.hideCancel();
          // all bytes handed over is not a backup yet: the server still has to
          // take the last of them and store the file
          overlay.updateMessage(sent >= total
              ? l10n.messagesSettingsSheetSspBackupFinishing
              : l10n.messagesSettingsSheetSspBackupProgress(sent * 100 ~/ total, _mb(sent), _mb(total)));
        });
    // this install made it: it has no use for the offer
    await _offered();
  } catch (e) {
    Log.w(_tag, 'backup not made: $e');
    failure = e;
  } finally {
    await keepScreenOn(false);
    overlay.dismiss();
  }
  if (!context.mounted || failure is MessagesBackupCancelled) return;
  await _show(
      context,
      made != null
          ? ChatsBackupResult(
              title: l10n.messagesSettingsSheetSspBackupDoneTitle,
              body: l10n.chatsBackupMadeBody,
              facts: [
                (l10n.messagesSettingsSheetSspBackupFactSize, '${_mb(made.fileSize)} MB'),
                (l10n.messagesSettingsSheetSspBackupFactDeleted, _when(context, made.expiresAt)),
              ],
            )
          : ChatsBackupResult(failed: true, title: l10n.chatsBackupNotMade, body: chatsBackupProblem(l10n, failure)));
}

/// Looks for a backup of this key and, on a yes, brings it in.
Future<void> getChatsBackup(BuildContext context) async {
  final l10n = context.l10n;
  final overlay = FullscreenOverlay.showBlocking(context, l10n.messagesSettingsSheetSspBackupChecking);
  PediaFile? found;
  Object? failure;
  try {
    found = await PublicOSMessagesBackup.find();
  } catch (e) {
    Log.w(_tag, 'could not look for a backup: $e');
    failure = e;
  } finally {
    overlay.dismiss();
  }
  if (!context.mounted) return;
  if (found == null) {
    return _show(
        context,
        failure == null
            ? ChatsBackupResult(failed: true, title: l10n.chatsBackupNone, body: l10n.chatsBackupNoneBody)
            : ChatsBackupResult(
                failed: true, title: l10n.messagesSettingsSheetSspBackupCheckFailed, body: chatsBackupProblem(l10n, failure)));
  }
  final yes = await askAboutChatsBackup(context, l10n.chatsBackupFound,
      l10n.chatsBackupFoundBody(_when(context, found.createdAt), _mb(found.fileSize)), l10n.chatsBackupGet);
  if (yes && context.mounted) await _bringIn(context, found);
}

Future<void> _bringIn(BuildContext context, PediaFile backup) async {
  final l10n = context.l10n;
  final overlay = FullscreenOverlay.showBlocking(context, l10n.chatsBackupGetting);
  await keepScreenOn(true);
  int? added;
  Object? failure;
  try {
    added = await PublicOSMessagesBackup.import(backup);
  } catch (e) {
    Log.w(_tag, 'backup not brought in: $e');
    failure = e;
  } finally {
    await keepScreenOn(false);
    overlay.dismiss();
  }
  if (!context.mounted) return;
  await _show(
      context,
      added != null
          ? ChatsBackupResult(title: l10n.chatsBackupGot, body: l10n.chatsBackupGotBody(added))
          : ChatsBackupResult(failed: true, title: l10n.chatsBackupNotGot, body: chatsBackupProblem(l10n, failure)));
}

/// Asks the account's other devices for their chats, in the chat with oneself,
/// and opens it. What happens next is on the bubble (`history_sync_card.dart`).
Future<void> askForHistory(BuildContext context) async {
  final l10n = context.l10n;
  if (!await askAboutChatsBackup(context, l10n.historySyncAsk, l10n.historySyncAskBody, l10n.historySyncAskButton)) return;
  if (!context.mounted) return;
  final overlay = FullscreenOverlay.showBlocking(context, l10n.historySyncAsking);
  Object? failure;
  try {
    await PublicOSMessagesSync.ask();
  } catch (e) {
    Log.w(_tag, 'history not asked for: $e');
    failure = e;
  } finally {
    overlay.dismiss();
  }
  if (!context.mounted) return;
  if (failure != null) {
    return _show(context, ChatsBackupResult(failed: true, title: l10n.historySyncNotAsked, body: chatsBackupProblem(l10n, failure)));
  }
  final me = PublicOSMessages.me, nav = Navigator.of(context);
  if (me == null) return;
  nav.pop(); // the settings
  unawaited(AppNav.toChat(nav.context, me, me));
}

// ---- the offer on a new install ----

const _offeredKey = 'messages_backup_offered';

Future<void> _offered() async {
  try {
    await PublicOSSettings.setSetting(
        _offeredKey, Record.asSettings(key: _offeredKey, value: 'true', isSystem: true, isExpired: false));
  } catch (e) {
    Log.w(_tag, 'the offer was not noted: $e');
  }
}

bool _offering = false;

/// Offers the backup of this key, once per install, when the server has one.
/// While this install has no chats it looks again each time the app opens: the
/// old device may make the backup later. A look that failed is tried again too.
Future<void> offerChatsBackup(BuildContext context) async {
  if (_offering) return;
  _offering = true;
  try {
    if ((await PublicOSSettings.getSetting(_offeredKey))?.value == 'true') return;
    final found = await PublicOSMessagesBackup.find();
    if (found == null) {
      if (!await PublicOSMessagesBackup.isEmpty()) await _offered();
      return;
    }
    if (!context.mounted) return;
    final l10n = context.l10n;
    final yes = await askAboutChatsBackup(
        context,
        l10n.chatsBackupFound,
        '${l10n.chatsBackupFoundBody(_when(context, found.createdAt), _mb(found.fileSize))}\n\n${l10n.chatsBackupLater}',
        l10n.chatsBackupGet);
    await _offered();
    if (yes && context.mounted) await _bringIn(context, found);
  } catch (e) {
    Log.i(_tag, 'no offer of a backup: $e');
  } finally {
    _offering = false;
  }
}

// ---- what is on the screen ----

/// Why a backup or a history sync was not made or not brought in, for a person.
String chatsBackupProblem(AppLocalizations l10n, Object? e) => switch (e) {
      MessagesBackupTooLarge() => l10n.chatsBackupTooLarge,
      MessagesBackupNoSpace(:final needMb, :final freeMb) => l10n.messagesSettingsSheetSspBackupNoSpace(needMb, freeMb),
      MessagesBackupKeyException() => l10n.chatsBackupWrongKey,
      HistorySyncException(:final problem) => switch (problem) {
          HistorySyncProblem.noOtherDevice => l10n.historySyncNoOther,
          HistorySyncProblem.notYourDevice => l10n.historySyncNotYours,
          HistorySyncProblem.answered => l10n.historySyncAlready,
          HistorySyncProblem.late => l10n.historySyncLate,
          HistorySyncProblem.noFile => l10n.historySyncNoFile,
        },
      _ => localizedError(l10n, e),
    };

@visibleForTesting
Future<bool> askAboutChatsBackup(BuildContext context, String title, String body, String yes) async {
  final tokens = GlassTokens.of(context);
  TextStyle style(Color color, double size, FontWeight weight) =>
      TextStyle(fontFamily: 'SpaceGrotesk', color: color, fontSize: size, fontWeight: weight, height: 1.4);
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          constraints: const BoxConstraints(minWidth: DialogWidth.min, maxWidth: DialogWidth.s),
          backgroundColor: tokens.surfaceDeep,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(title, style: style(tokens.starkWhite, 17, FontWeight.w800)),
          content: SingleChildScrollView(child: Text(body, style: style(tokens.textDim, 13, FontWeight.w400))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ctx.l10n.chatsBackupNotNow, style: style(tokens.textDim, 14, FontWeight.w600)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes, style: style(tokens.connectedAccent, 14, FontWeight.w700)),
            ),
          ],
        ),
      ) ==
      true;
}

Future<void> _show(BuildContext context, Widget result) => Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => FullscreenOverlay(opacity: 0.96, child: result),
      transitionsBuilder: (_, anim, __, child) => FadeTransition(opacity: anim, child: child),
    ));

/// How it went, on the same dark screen the work was shown on.
@visibleForTesting
class ChatsBackupResult extends StatelessWidget {
  const ChatsBackupResult({super.key, required this.title, required this.body, this.facts = const [], this.failed = false});
  final String title, body;
  final List<(String, String)> facts;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    const dim = TextStyle(color: Colors.white70, fontSize: 13, height: 1.4);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(failed ? Icons.cloud_off_outlined : Icons.cloud_done_outlined, color: Colors.white, size: 36),
              const SizedBox(height: 12),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(body, textAlign: TextAlign.center, style: dim),
              if (facts.isNotEmpty) const SizedBox(height: 20),
              for (final f in facts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Text(f.$1, style: dim),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(f.$2,
                            textAlign: TextAlign.right,
                            style: dim.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.messagesSettingsSheetContinue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
