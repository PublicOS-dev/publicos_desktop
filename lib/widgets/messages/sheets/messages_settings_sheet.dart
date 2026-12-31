import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:publicos_core/publicos_core.dart';

import 'package:publicos_desktop/widgets/messages/money_cards.dart';
import 'package:publicos_desktop/widgets/messages/messages_backup.dart';
import 'package:publicos_desktop/widgets/messages/sheets/denied_conversations_sheet.dart';
import 'package:publicos_desktop/widgets/messages/sheets/message_sound_sheet.dart';
import 'package:publicos_desktop/widgets/messages/sheets/people_sheets.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// Glass messages tab settings — read-receipt toggles + a "show contact
/// banners" toggle + an entry point into the blocked-conversations sheet.
///
/// Persistence keys (`PublicOSSettings`, `Record.asSettings` shape, 365d):
/// - `read_receipt_send` (default false)
/// - `read_receipt_display` (default true)
/// - `messages_show_contact_banner` (default true)
Future<bool?> showMessagesSettingsSheet(BuildContext context) {
  // DELTA(desktop): centered glass dialog instead of a bottom sheet.
  return showDialog<bool>(
    context: context,
    builder: (dialogCtx) => Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: DialogWidth.l,
          maxHeight: MediaQuery.of(dialogCtx).size.height * 0.85,
        ),
        child: const _MessagesSettingsSheet(),
      ),
    ),
  );
}

class _MessagesSettingsSheet extends StatefulWidget {
  const _MessagesSettingsSheet();

  @override
  State<_MessagesSettingsSheet> createState() =>
      _MessagesSettingsSheetState();
}

class _MessagesSettingsSheetState extends State<_MessagesSettingsSheet> {
  bool _sendReceipts = false; // Default: do not send
  bool _showReceipts = true; // Default: do display
  bool _showContactBanners = true; // Default: do show
  bool _paperMoneyCards = true; // Default: paper (money_cards.dart)
  MessageSound _sound = MessageSounds.now.value;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final results = await Future.wait([
        PublicOSSettings.getSetting('read_receipt_send'),
        PublicOSSettings.getSetting('read_receipt_display'),
        PublicOSSettings.getSetting('messages_show_contact_banner'),
        PublicOSSettings.getSetting(MoneyCardPrefs.key),
      ]);
      final sound = await MessageSounds.current();
      if (!mounted) return;
      setState(() {
        _sendReceipts = results[0]?.value == 'true';
        _showReceipts = results[1]?.value != 'false';
        _showContactBanners = results[2]?.value != 'false';
        _paperMoneyCards = results[3]?.value != 'false';
        _sound = sound;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // ---- who may write: kept by the account's server, the same on every device ----

  String? _reachTapped; // shown at once, until the server has it
  bool _reachFailed = false;

  Future<void> _setReach(String setting) async {
    if (_reachTapped != null || PublicOSMessages.whoMayWrite.value == setting) return;
    setState(() {
      _reachTapped = setting;
      _reachFailed = false;
    });
    try {
      await PublicOSMessages.setWhoMayWrite(setting);
    } catch (e) {
      debugPrint('[messages] who may write was not changed: $e');
      _reachFailed = true;
    } finally {
      _reachTapped = null;
      if (mounted) setState(() {});
    }
  }

  /// Nothing while the server has not said what is set.
  Widget _reach(GlassTokens tokens) => ValueListenableBuilder<String?>(
        valueListenable: PublicOSMessages.whoMayWrite,
        builder: (context, now, _) {
          if (now == null || now.isEmpty) return const SizedBox.shrink();
          final l10n = context.l10n;
          Widget choice(String setting, String label, String subtitle) => _ChoiceRow(
                label: label,
                subtitle: subtitle,
                selected: (_reachTapped ?? now) == setting,
                onTap: () => _setReach(setting),
                tokens: tokens,
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Words(l10n.messagesWhoMayWrite, tokens: tokens, strong: true),
              choice(PublicOSMessages.onlyAccepted, l10n.messagesReachAccepted, l10n.messagesReachAcceptedSubtitle),
              choice(PublicOSMessages.everyone, l10n.messagesReachEveryone, l10n.messagesReachEveryoneSubtitle),
              choice(PublicOSMessages.noOne, l10n.messagesReachNoOne, l10n.messagesReachNoOneSubtitle),
              _Words(_reachFailed ? l10n.groupAnswerFailed : l10n.messagesReachNote, tokens: tokens, failed: _reachFailed),
              _ActionTile(
                icon: Icons.group_add_outlined,
                label: l10n.messagesInviters,
                subtitle: l10n.messagesInvitersSubtitle,
                tokens: tokens,
                onTap: () => showGroupInvitersSheet(context),
              ),
              _ActionTile(
                icon: Icons.person_off_outlined,
                label: l10n.messagesIgnored,
                subtitle: l10n.messagesIgnoredSubtitle,
                tokens: tokens,
                onTap: () => showIgnoredSheet(context),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                child: Divider(color: tokens.borderSubtle, height: 1),
              ),
            ],
          );
        },
      );

  Future<void> _persist(String key, bool value) async {
    final record = Record.asSettings(
      key: key,
      value: value.toString(),
      isExpired: false,
      isSystem: true,
    );
    await PublicOSSettings.setSetting(key, record);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceDeep,
        // DELTA(desktop): full radius + no drag handle — centered dialog.
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.borderSubtle, width: 1),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetHeader(
              title: context.l10n.messagesSettingsSheetTitle,
              tokens: tokens,
              onClose: () => Navigator.pop(context),
            ),
            // The rows scroll: they are taller than a small phone.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                  _reach(tokens),
                  _ActionTile(
                    icon: Icons.notifications_active_outlined,
                    label: context.l10n.messageSound,
                    subtitle: messageSoundName(context, _sound),
                    tokens: tokens,
                    onTap: () => showMessageSoundSheet(context, _sound, (s) {
                      if (mounted) setState(() => _sound = s);
                    }),
                  ),
                  _ToggleRow(
                    label: context.l10n.messagesSettingsSheetSendReceiptsLabel,
                    subtitle: context.l10n.messagesSettingsSheetSendReceiptsSubtitle,
                    value: _sendReceipts,
                    onChanged: _loading
                        ? null
                        : (v) {
                            setState(() => _sendReceipts = v);
                            _persist('read_receipt_send', v);
                          },
                    tokens: tokens,
                  ),
                  _ToggleRow(
                    label: context.l10n.messagesSettingsSheetShowReceiptsLabel,
                    subtitle: context.l10n.messagesSettingsSheetShowReceiptsSubtitle,
                    value: _showReceipts,
                    onChanged: _loading
                        ? null
                        : (v) {
                            setState(() => _showReceipts = v);
                            _persist('read_receipt_display', v);
                          },
                    tokens: tokens,
                  ),
                  _ToggleRow(
                    label: context.l10n.messagesSettingsSheetShowBannersLabel,
                    subtitle: context.l10n.messagesSettingsSheetShowBannersSubtitle,
                    value: _showContactBanners,
                    onChanged: _loading
                        ? null
                        : (v) {
                            setState(() => _showContactBanners = v);
                            _persist('messages_show_contact_banner', v);
                          },
                    tokens: tokens,
                  ),
                  _ToggleRow(
                    label: context.l10n.messagesSettingsSheetPaperMoneyLabel,
                    subtitle: context.l10n.messagesSettingsSheetPaperMoneySubtitle,
                    value: _paperMoneyCards,
                    onChanged: _loading
                        ? null
                        : (v) {
                            setState(() => _paperMoneyCards = v);
                            // The open chat's cards repaint at once.
                            MoneyCardPrefs.paper.value = v;
                            _persist(MoneyCardPrefs.key, v);
                          },
                    tokens: tokens,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                    child: Divider(color: tokens.borderSubtle, height: 1),
                  ),
                  _ActionTile(
                    icon: Icons.block_rounded,
                    label: context.l10n.messagesSettingsSheetBlockedConvosLabel,
                    subtitle: context.l10n.messagesSettingsSheetBlockedConvosSubtitle,
                    tokens: tokens,
                    onTap: () {
                      Navigator.pop(context);
                      // DELTA(desktop): denied list in a centered glass dialog.
                      showDialog(
                        context: context,
                        builder: (dialogCtx) => Dialog(
                          backgroundColor: Colors.transparent,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: DialogWidth.m,
                              maxHeight:
                                  MediaQuery.of(dialogCtx).size.height * 0.85,
                            ),
                            child: const DeniedConversationsSheet(),
                          ),
                        ),
                      );
                    },
                  ),
                  _ActionTile(
                    icon: Icons.sync_rounded,
                    label: context.l10n.historySyncAsk,
                    subtitle: context.l10n.historySyncAskSubtitle,
                    tokens: tokens,
                    onTap: () => askForHistory(context),
                  ),
                  _ActionTile(
                    icon: Icons.cloud_upload_outlined,
                    label: context.l10n.chatsBackupMake,
                    subtitle: context.l10n.messagesSettingsSheetSspBackupSubtitle,
                    tokens: tokens,
                    onTap: () => backUpChats(context),
                  ),
                  _ActionTile(
                    icon: Icons.cloud_download_outlined,
                    label: context.l10n.chatsBackupGet,
                    subtitle: context.l10n.chatsBackupGetSubtitle,
                    tokens: tokens,
                    onTap: () => getChatsBackup(context),
                  ),
                  const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final String title;
  final GlassTokens tokens;
  final VoidCallback onClose;
  const _SheetHeader({
    required this.title,
    required this.tokens,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                color: tokens.starkWhite,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, color: tokens.starkWhite),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

/// A title over some rows, or a remark under them.
class _Words extends StatelessWidget {
  final String text;
  final GlassTokens tokens;
  final bool strong, failed;
  const _Words(this.text, {required this.tokens, this.strong = false, this.failed = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, strong ? 2 : 8),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'SpaceGrotesk',
            color: failed ? tokens.softDanger : tokens.textDim,
            fontSize: 12,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
            height: 1.3,
          ),
        ),
      );
}

/// One of a few: exactly one of the group is [selected].
class _ChoiceRow extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final GlassTokens tokens;

  const _ChoiceRow({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                color: selected ? tokens.connectedAccent : tokens.textDim,
                size: 20,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        color: tokens.starkWhite,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        color: tokens.textDim,
                        fontSize: 12,
                        height: 1.3,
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
}

class _ToggleRow extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final GlassTokens tokens;

  const _ToggleRow({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    color: tokens.starkWhite,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'SpaceGrotesk',
                    color: tokens.textDim,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeColor: tokens.connectedAccent,
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final GlassTokens tokens;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              Icon(icon, color: tokens.starkWhite, size: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        color: tokens.starkWhite,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'SpaceGrotesk',
                        color: tokens.textDim,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: tokens.textDim),
            ],
          ),
        ),
      ),
    );
  }
}
