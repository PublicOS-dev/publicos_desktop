import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:publicos_desktop/widgets/current_background.dart';
import 'package:publicos_desktop/widgets/onboarding/friend_search.dart';
import 'package:publicos_desktop/widgets/onboarding/gift_screen.dart';
import 'package:publicos_desktop/widgets/onboarding/last_scenes.dart';
import 'package:publicos_desktop/widgets/onboarding/messages_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/place_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/registry_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/rules_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/run_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/ssp_scenes.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pages.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/theme/glass_tokens.dart';

/// The pages of the welcome tour. [domain] only shows to an account whose name
/// has run out, [rules] before joining an SSP, and [gift] in the replay: the
/// real one is offered over the app, see `offerGift`.
enum TourStep {
  what,
  registry,
  lives,
  connected,
  place,
  messages,
  run,
  subscribe,
  profile,
  around,
  honest,
  domain,
  gift,
  rules,
}

/// The welcome tour as it looks. It knows nothing of the chain: whoever holds
/// it says what is true and does what is pressed.
class TourView extends StatelessWidget {
  final TourStep step;
  final bool citizen;

  /// A transaction is on its way.
  final bool busy;

  /// The last one failed.
  final bool failed;

  final List<TourHost> bsps;
  final String? ourBsp;

  /// The BSP they are already subscribed to, when it serves them.
  final String? myBsp;
  final TourHost bsp, ssp;

  /// The SSP is theirs, and was before they got here.
  final bool subscribed, subscribedBefore;
  final String? price, needs;

  /// See [ProfileScene.kit].
  final Map<int, String>? kit;

  /// When the name stops being kept for them.
  final String? domainUntil;
  final bool replay;

  /// The SSP's rules, null while they load, and whether they were read.
  final TourRules? rules;
  final bool rulesRead;
  final VoidCallback? onRulesRead, onRulesRetry;

  final TourFind find;
  final ValueChanged<TourHost> onBsp, onSsp;
  final VoidCallback onNext;
  final VoidCallback? onBack, onSkip, onClaim, onDeposit;

  const TourView({
    super.key,
    required this.step,
    required this.citizen,
    required this.bsps,
    required this.bsp,
    required this.ssp,
    required this.find,
    required this.onBsp,
    required this.onSsp,
    required this.onNext,
    this.onBack,
    this.onSkip,
    this.onClaim,
    this.onDeposit,
    this.ourBsp,
    this.myBsp,
    this.busy = false,
    this.failed = false,
    this.subscribed = false,
    this.subscribedBefore = false,
    this.price,
    this.needs,
    this.kit,
    this.domainUntil,
    this.replay = false,
    this.rules,
    this.rulesRead = false,
    this.onRulesRead,
    this.onRulesRetry,
  });

  static final _dots = TourStep.honest.index + 1;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // A window is read from further away than a phone.
    return MediaQuery(
      data: mq.size.width < 900
          ? mq
          : mq.copyWith(textScaler: _Bigger(mq.textScaler)),
      child: _page(),
    );
  }

  Widget _page() => Scaffold(
        backgroundColor: CurrentBackground.ground,
        // The page makes room for the keyboard itself; the background stays.
        resizeToAvoidBottomInset: false,
        body: CurrentBackground(
          energy: step == TourStep.what
              ? 1
              : (step.index <= TourStep.connected.index ? .35 : .15),
          child: _SwipeBack(
            onBack: onBack,
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    child: step == TourStep.gift
                        ? GiftScreen(
                            key: const ValueKey('gift'),
                            preview: replay,
                            onBack: onBack,
                            onClose: onNext,
                          )
                        : KeyedSubtree(
                            key: const ValueKey('tour'),
                            child: Builder(builder: _tour),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _tour(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    final typing = MediaQuery.viewInsetsOf(context).bottom;
    final short = MediaQuery.sizeOf(context).height < 700;
    final closed =
        step == TourStep.lives && myBsp == null && bsp.door != TourDoor.open;
    // The rules are read before they are accepted.
    final wait = step == TourStep.rules &&
        (rules == null || (rules!.rules != null && !rulesRead));
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _Fades(
                show: onBack != null,
                child: IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: onBack,
                  icon: Icon(Icons.arrow_back_rounded, color: t.starkWhite),
                ),
              ),
              _Fades(
                show: onSkip != null,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: TextButton(
                    onPressed: onSkip,
                    child: Text(w.onbProvSkip, style: _link(t, failed)),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
            child: _TourPage(
                typing: typing > 0,
                whole: step == TourStep.rules,
                child: _scene())),
        if (typing > 0)
          SizedBox(height: typing)
        else ...[
          TourGrow(
            show: failed,
            ms: 300,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(kPad, 10, kPad, 0),
              child: Text(
                w.tourFailed,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 14, height: 1.4, color: t.fallbackAccent),
              ),
            ),
          ),
          TourGrow(
            show: onClaim != null,
            ms: 300,
            child: TextButton(
              onPressed: onClaim,
              child: Text(w.onbClaimCitizenship, style: _link(t, true)),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPad),
            child: SizedBox(
              width: double.infinity,
              child: TourButton(
                label: _label(w, closed),
                solid: switch (step) {
                  TourStep.lives => !busy && !closed && myBsp == null,
                  TourStep.honest || TourStep.domain => !busy && !closed,
                  TourStep.subscribe => !busy && !subscribed,
                  TourStep.rules => !wait,
                  _ => false,
                },
                onTap: busy || closed || wait ? null : onNext,
              ),
            ),
          ),
          SizedBox(height: short ? 14 : 22),
          SizedBox(
            height: 8,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (step.index < _dots)
                  for (var i = 0; i < _dots; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == step.index ? 28 : 8,
                      decoration: BoxDecoration(
                        color: t.starkWhite
                            .withValues(alpha: i == step.index ? 1 : .22),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
              ],
            ),
          ),
          SizedBox(height: short ? 14 : 22),
        ],
      ],
    );
  }

  TextStyle _link(GlassTokens t, bool strong) => TextStyle(
        color: strong ? t.fallbackAccent : t.textDim,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 2,
      );

  String _label(AppLocalizations w, bool closed) => switch (step) {
        TourStep.lives when closed => w.tourFullButton,
        TourStep.lives when myBsp != null => w.tourGo,
        TourStep.lives => busy ? w.tourConnecting : w.tourConnect,
        TourStep.subscribe when !subscribed =>
          busy ? w.tourSubscribing : w.tourSubscribe,
        TourStep.domain => w.tourDomainGo,
        TourStep.rules when rules == null => w.tourRulesLoading,
        TourStep.rules when rules!.rules == null => w.tourRulesAnyway,
        TourStep.rules => rulesRead ? w.tourRulesJoin : w.tourRulesRead,
        TourStep.honest => replay ? w.onbDone : w.tourEnter,
        _ => w.tourGo,
      };

  Widget _scene() => switch (step) {
        // One scene through four pages, so it moves instead of changing.
        TourStep.what ||
        TourStep.registry ||
        TourStep.lives ||
        TourStep.connected =>
          RegistryScene(
            key: const ValueKey('registry'),
            moment: step.index,
            busy: busy,
            hosts: bsps,
            ours: ourBsp,
            mine: myBsp,
            onAt: onBsp,
            find: find,
          ),
        TourStep.place =>
          PlaceScene(key: const ValueKey('place'), citizen: citizen),
        TourStep.messages => const MessagesScene(key: ValueKey('messages')),
        TourStep.run => RunScene(
            key: const ValueKey('run'),
            citizen: citizen,
            subscribed: subscribed,
          ),
        TourStep.subscribe => SubscribeScene(
            key: const ValueKey('subscribe'),
            citizen: citizen,
            host: ssp,
            busy: busy,
            done: subscribed,
            before: subscribedBefore,
            price: price,
            needs: needs,
            onDeposit: busy ? null : onDeposit,
            find: find,
            onPick: onSsp,
          ),
        TourStep.profile =>
          ProfileScene(key: const ValueKey('profile'), kit: kit),
        TourStep.around => const AroundScene(key: ValueKey('around')),
        TourStep.honest =>
          HonestScene(key: const ValueKey('honest'), citizen: citizen),
        TourStep.domain => _DomainScene(
            key: const ValueKey('domain'),
            until: domainUntil,
          ),
        TourStep.rules => RulesScene(
            key: const ValueKey('rules'),
            host: ssp,
            answer: rules,
            onRead: onRulesRead ?? () {},
            onRetry: onRulesRetry ?? () {},
          ),
        TourStep.gift => const SizedBox.shrink(key: ValueKey('none')),
      };
}

/// A swipe to the right goes back, from anywhere on the page. The line of BSPs
/// keeps its own drag, and Android its own gesture at the edges.
class _SwipeBack extends StatefulWidget {
  final VoidCallback? onBack;
  final Widget child;
  const _SwipeBack({required this.onBack, required this.child});
  @override
  State<_SwipeBack> createState() => _SwipeBackState();
}

class _SwipeBackState extends State<_SwipeBack> {
  double _dx = 0;
  bool _ours = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        // Not a mouse: a window has the arrow.
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.trackpad,
        },
        onHorizontalDragStart: (d) {
          final edge = MediaQuery.systemGestureInsetsOf(context),
              x = d.globalPosition.dx;
          _dx = 0;
          _ours = x >= edge.left &&
              x <= MediaQuery.sizeOf(context).width - edge.right;
        },
        onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final fast = (d.primaryVelocity ?? 0) > 500 && _dx > 20;
          if (!_ours || !(fast || _dx > 90)) return;
          FocusManager.instance.primaryFocus?.unfocus();
          widget.onBack?.call();
        },
        child: widget.child,
      );
}

/// Every letter two points larger, on top of what the system asks for.
class _Bigger extends TextScaler {
  final TextScaler from;
  const _Bigger(this.from);
  @override
  double scale(double fontSize) => from.scale(fontSize) + 2;
  @override
  double get textScaleFactor => scale(14) / 14;
  @override
  bool operator ==(Object other) => other is _Bigger && other.from == from;
  @override
  int get hashCode => from.hashCode;
}

/// Holds one page: as large as it fits, scrolling only when it has to.
class _TourPage extends StatefulWidget {
  final bool typing;

  /// It fills the page and scrolls by itself.
  final bool whole;
  final Widget child;
  const _TourPage(
      {required this.typing, required this.whole, required this.child});
  @override
  State<_TourPage> createState() => _TourPageState();
}

class _TourPageState extends State<_TourPage> {
  bool _hold = false;

  @override
  void didUpdateWidget(_TourPage old) {
    super.didUpdateWidget(old);
    if (old.child.key != widget.child.key) _hold = false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<TourHold>(
        onNotification: (n) {
          if (n.on != _hold) setState(() => _hold = n.on);
          return true;
        },
        child: LayoutBuilder(
          builder: (context, box) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 550),
            switchInCurve: const Interval(.35, 1, curve: Curves.easeOutCubic),
            switchOutCurve: const Interval(.5, 1, curve: Curves.easeIn),
            child: widget.whole
                ? widget.child
                : SingleChildScrollView(
                    key: widget.child.key,
                    child: TourFit(
                      height: box.maxHeight,
                      hold: _hold || widget.typing,
                      child: widget.child,
                    ),
                  ),
          ),
        ),
      );
}

class _Fades extends StatelessWidget {
  final bool show;
  final Widget child;
  const _Fades({required this.show, required this.child});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !show,
        child: ExcludeSemantics(
          excluding: !show,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 250),
            opacity: show ? 1 : 0,
            child: child,
          ),
        ),
      );
}

/// A private account whose name ran out: nothing else works until it is paid.
class _DomainScene extends StatelessWidget {
  final String? until;
  const _DomainScene({super.key, required this.until});

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context), w = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TourGlass(
            child: HostRow(
              title: TourSelf.of(context).name,
              sub: until == null ? '' : w.tourDomainUntil(until!),
              face: const TourFace(TourFace.you),
              trailing: Icon(Icons.schedule_rounded, color: t.fallbackAccent),
            ),
          ),
          const SizedBox(height: 26),
          SizedBox(width: double.infinity, child: TourBody(w.tourDomain)),
        ],
      ),
    );
  }
}
