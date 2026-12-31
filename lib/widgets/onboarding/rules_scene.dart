import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/phigital_loading_widget.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// What a server says when asked for its rules.
typedef TourRules = ({SspRules? rules, SspRulesStatus status});

/// The SSP's rules and privacy notice, before joining it. Nothing is signed:
/// joining is accepting them. It says when the end was reached, and the button
/// waits for that. A server without rules, or one that doesn't answer, is said
/// so, and the person still decides.
class RulesScene extends StatefulWidget {
  final TourHost host;

  /// Null while they are on their way.
  final TourRules? answer;
  final VoidCallback onRead, onRetry;
  const RulesScene({
    super.key,
    required this.host,
    required this.answer,
    required this.onRead,
    required this.onRetry,
  });
  @override
  State<RulesScene> createState() => _RulesSceneState();
}

class _RulesSceneState extends State<RulesScene> {
  final _scroll = ScrollController();
  bool _read = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_look);
    _lookSoon();
  }

  @override
  void didUpdateWidget(RulesScene old) {
    super.didUpdateWidget(old);
    if (old.answer != widget.answer) _lookSoon();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Rules short enough to need no scrolling are read once they are seen.
  void _lookSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _look();
      });

  void _look() {
    if (_read || widget.answer?.rules == null || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.pixels < p.maxScrollExtent - 12) return;
    _read = true;
    widget.onRead();
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    final answer = widget.answer, rules = answer?.rules;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            w.tourRulesTitle,
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w800, color: t.starkWhite),
          ),
          const SizedBox(height: 14),
          TourGlass(
            child: HostRow(
              title: widget.host.slug,
              sub: widget.host.line(w),
              face: widget.host.face(),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: answer == null
                  ? const Center(child: PhigitalLoadingWidget(size: 48))
                  : rules == null
                      ? _none(w.tourRulesMissing, w.tourRulesUnreachable,
                          w.operatorAgreementRetry, answer.status, t)
                      : _text(rules, t),
            ),
          ),
        ],
      ),
    );
  }

  Widget _none(String missing, String silent, String again, SspRulesStatus s,
      GlassTokens t) {
    final off = s == SspRulesStatus.unreachable;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          children: [
            Icon(off ? Icons.cloud_off_rounded : Icons.hourglass_empty_rounded,
                size: 36, color: t.textDim),
            const SizedBox(height: 16),
            TourBody(off ? silent : missing, align: TextAlign.center),
            if (off)
              TextButton(
                onPressed: widget.onRetry,
                child: Text(
                  again,
                  style: TextStyle(
                    color: t.connectedAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Straight on the page; it fades where there is more of it.
  Widget _text(SspRules rules, GlassTokens t) {
    final w = context.l10n;
    final lang = Localizations.localeOf(context).languageCode;
    final heading = TextStyle(
        fontSize: 16, fontWeight: FontWeight.w700, color: t.starkWhite);
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent
        ],
        stops: [0, .04, .9, 1],
      ).createShader(r),
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.only(top: 14, bottom: 44),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TourBody('**${w.tourRulesAccept}**'),
            const SizedBox(height: 8),
            Text(
              w.netServerRulesVersion(
                  rules.version.toString(), rules.effectiveFrom),
              style: TextStyle(fontSize: 13, color: t.textDim),
            ),
            const SizedBox(height: 20),
            TourBody(rules.rulesFor(lang)),
            const SizedBox(height: 26),
            Text(w.netServerPrivacyTitle, style: heading),
            const SizedBox(height: 8),
            TourBody(rules.privacyFor(lang)),
          ],
        ),
      ),
    );
  }
}
