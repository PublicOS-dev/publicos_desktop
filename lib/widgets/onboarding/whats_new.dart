import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';
import 'package:publicos_desktop/widgets/constellation_background.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pages.dart';

/// "What's new": shown once to an account that already took the welcome tour,
/// the first time it opens a version with something to tell. One change per
/// page. A new account gets the tour instead, and never this.
///
/// For the next one: change [version], the pages and `assets/whats_new/`.
class WhatsNew extends StatefulWidget {
  final VoidCallback onComplete;

  /// Off when the host draws the background itself.
  final bool drawBackground;

  const WhatsNew({
    super.key,
    required this.onComplete,
    this.drawBackground = true,
  });

  static const version = '1.0.1';
  static const _setting = 'whats_new_seen';

  /// Whether this account still has it to see. A failed read says no: it is
  /// news, not a step.
  static Future<bool> pending() async {
    try {
      return (await PublicOSSettings.getSetting(_setting))?.value != version;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markSeen() async {
    try {
      await PublicOSSettings.setSetting(
        _setting,
        Record.asSettings(
          key: _setting,
          value: version,
          isSystem: true,
          isExpired: false,
        ),
      );
    } catch (e) {
      Log.e('WhatsNew', 'Could not store the version seen: $e');
    }
  }

  @override
  State<WhatsNew> createState() => _WhatsNewState();
}

class _WhatsNewState extends State<WhatsNew> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await WhatsNew.markSeen();
    if (mounted) widget.onComplete();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    final l10n = context.l10n;
    final lang = Localizations.localeOf(context).languageCode == 'es'
        ? 'es'
        : 'en';
    final pages = [
      MessagesTourPage(intro: l10n.whatsNewMoved),
      const ChatsTourPage(),
      _ShotPage(shot: '$lang/requests', body: l10n.whatsNewRequests),
      _ShotPage(shot: '$lang/rooms', body: l10n.whatsNewRooms),
      _ShotPage(shot: '$lang/stickers', body: l10n.whatsNewStickers),
      _ShotPage(shot: '$lang/pictures', body: l10n.whatsNewPictures),
    ];
    final last = _page == pages.length - 1;
    return Scaffold(
      backgroundColor:
          widget.drawBackground ? tokens.background : Colors.transparent,
      body: Stack(
        children: [
          if (widget.drawBackground)
            const Positioned.fill(child: ConstellationBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(kTourPageHPad, 12, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.whatsNewTitle,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: tokens.starkWhite,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _finish,
                        tooltip:
                            MaterialLocalizations.of(context).closeButtonTooltip,
                        icon: Icon(Icons.close_rounded, color: tokens.textDim),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _controller,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      for (final p in pages)
                        LayoutBuilder(
                          builder: (context, box) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints:
                                  BoxConstraints(minHeight: box.maxHeight),
                              child: p is _ShotPage
                                  ? _ShotPage(
                                      shot: p.shot,
                                      body: p.body,
                                      height: box.maxHeight * 0.62)
                                  : p,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: SizedBox(
                    width: double.infinity,
                    child: TourButton(
                      label: last ? l10n.onbDone : l10n.onbContinue,
                      onTap: last
                          ? _finish
                          : () => _controller.nextPage(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOutCubic,
                              ),
                      solid: last,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _page ? 28 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: tokens.starkWhite
                              .withValues(alpha: i == _page ? 1 : 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A piece of the app as it looks, and the words under it.
class _ShotPage extends StatelessWidget {
  final String shot;
  final String body;
  final double height;

  const _ShotPage({required this.shot, required this.body, this.height = 0});

  @override
  Widget build(BuildContext context) {
    final tokens = GlassTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kTourPageHPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: height,
            child: Center(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/whats_new/$shot.webp',
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          richTourBody(
            body,
            TextStyle(fontSize: 14, color: tokens.textDim, height: 1.6),
            tokens.starkWhite,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
