import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/account_resolve_field.dart';
import 'package:publicos_desktop/widgets/citizenship_claim_sheet.dart';
import 'package:publicos_desktop/widgets/domain_store_sheet.dart';
import 'package:publicos_desktop/widgets/network_access_sheets.dart';
import 'package:publicos_desktop/widgets/onboarding/friend_search.dart';
import 'package:publicos_desktop/widgets/onboarding/profile_kit.dart';
import 'package:publicos_desktop/widgets/onboarding/rules_scene.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_pieces.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_sheets.dart';
import 'package:publicos_desktop/widgets/onboarding/tour_view.dart';
import 'package:publicos_desktop/widgets/onboarding/whats_new.dart';
import 'package:publicos_desktop/widgets/phigital_bottom_sheet.dart';
import 'package:publicos_desktop/l10n/l10n_ext.dart';
import 'package:publicos_desktop/router.dart';

/// What the tour knows of the account, from the chain. Null is "not known",
/// never "no". Only [_OnboardingFlowState._refresh] fills it: a write waits for
/// its receipt and reads again, and nothing sets one of these by hand.
class _Chain {
  final BigInt? paidUntil, grace, vouches, threshold;
  final bool? compliant, citizen, bspLive, sspLive;
  final String? bspSlug, sspSlug;

  const _Chain({
    this.paidUntil,
    this.grace,
    this.vouches,
    this.threshold,
    this.compliant,
    this.citizen,
    this.bspLive,
    this.sspLive,
    this.bspSlug,
    this.sspSlug,
  });

  /// A read that failed doesn't erase what was known.
  _Chain merge(_Chain n) => _Chain(
        paidUntil: n.paidUntil ?? paidUntil,
        grace: n.grace ?? grace,
        vouches: n.vouches ?? vouches,
        threshold: n.threshold ?? threshold,
        compliant: n.compliant ?? compliant,
        citizen: n.citizen ?? citizen,
        bspLive: n.bspLive ?? bspLive,
        sspLive: n.sspLive ?? sspLive,
        bspSlug: n.bspSlug ?? bspSlug,
        sspSlug: n.sspSlug ?? sspSlug,
      );

  /// After a write: whether they are served has to be read again, and a read
  /// that fails must not leave the old answer standing.
  _Chain get unsure => _Chain(
        paidUntil: paidUntil,
        grace: grace,
        vouches: vouches,
        threshold: threshold,
        compliant: compliant,
        citizen: citizen,
        bspSlug: bspSlug,
        sspSlug: sspSlug,
      );

  /// A private with enough vouches to claim citizenship today.
  bool get canClaim =>
      citizen == false &&
      vouches != null &&
      threshold != null &&
      vouches! >= threshold!;
}

/// The welcome tour: [TourView] with the account behind it.
class OnboardingFlow extends StatefulWidget {
  /// Set once this tour was seen. Whoever saw an older one sees this one too.
  static const seenKey = 'onboarding_2';

  final VoidCallback onComplete;

  /// The replay from Settings: every page, and nothing is written.
  final bool previewMode;

  const OnboardingFlow({
    super.key,
    required this.onComplete,
    this.previewMode = false,
  });

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  static const _tag = 'Onboarding';

  /// Shown until the registry answers, and if it never does.
  static final _known = [for (final s in kAutoProviderSlugs) TourHost(s)];

  TourStep _step = TourStep.what;
  bool _busy = false, _failed = false;
  bool _subscribed = false, _before = false;

  _Chain _chain = const _Chain();
  Future<void>? _refreshing;

  List<TourHost> _bsps = _known;
  String? _ourBsp;
  TourHost _bsp = _known.first, _ssp = _known.first;

  /// The person picked a server, so ours no longer replaces it.
  bool _pickedSsp = false;

  /// The BSP they joined on this visit. A private who still owes a deposit has
  /// joined it all the same.
  String? _joinedBsp;

  /// The rules of [_ssp], null while they load.
  TourRules? _rules;
  bool _rulesRead = false;
  String? _price;

  /// Set while their SSP waits for a deposit: what a month costs, and what the
  /// MainSafe has.
  BigInt? _month;
  BigInt _wallet = BigInt.zero;

  Contact? _loaded;
  List<BigInt>? _kitIds;
  Map<int, String> _kit = const {};
  Future<void>? _kitReady;

  /// Whether there is anything on their profile already: then it is left as it
  /// is. Set before we fill it, see [_readOwn].
  bool? _own;
  bool _filled = false, _filling = false;
  bool _claimOffered = false, _resyncing = false;

  bool get _replay => widget.previewMode;
  String get _hex => PublicOS.myPublicosAddress ?? '';
  EthereumAddress? get _me =>
      _hex.isEmpty ? null : EthereumAddress.fromHex(_hex);
  Contact? get _self => AppStateNotifier.currentMyContact ?? _loaded;

  /// The BSP that already serves them, once it is on the line. Not while a press
  /// is running: the page only changes when that one ends.
  String? get _myBsp => !_busy &&
          (_chain.bspLive == true || _chain.bspSlug == _joinedBsp) &&
          _bsps.any((h) => h.slug == _chain.bspSlug)
      ? _chain.bspSlug
      : null;
  bool get _citizen => _chain.citizen ?? _self?.isCitizen ?? false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSelf());
    unawaited(_refresh());
    unawaited(_loadBsps());
    unawaited(_loadSsp());
    unawaited(_loadPrice());
  }

  // ── What is true ─────────────────────────────────────────────────────────

  Future<void> _loadSelf() async {
    final me = _me;
    if (me == null) return;
    try {
      final c = await PublicOSContacts.getContact(me);
      if (c != null && mounted) setState(() => _loaded = c);
    } catch (_) {}
  }

  /// Every chain fact, in one pass; calls made while it runs share it.
  Future<void> _refresh() => _refreshing ??= _read().whenComplete(() {
        _refreshing = null;
      });

  Future<void> _read() async {
    final me = _me;
    if (me == null) return;
    Future<T?> ask<T>(Future<T> Function() f) async {
      try {
        return await f().timeout(const Duration(seconds: 15));
      } catch (e) {
        Log.e(_tag, 'Read failed: $e');
        return null;
      }
    }

    final mgr = PublicOSBsp.subsManagerContract;
    final mem = PublicOSBsp.subsMemoryContract;
    final bspAxis = PublicOSTreasury.bspAxis,
        sspAxis = PublicOSTreasury.sspAxis;
    final r = await Future.wait<Object?>([
      ask(() => PublicOSTreasury.getDomainPaidUntil(me)),
      ask(PublicOSTreasury.getDomainEvictionGracePeriod),
      ask(() => PublicOSTreasury.isDomainCompliant(me)),
      ask(() => PublicOSAccounts.isCitizen(me)),
      ask(() => mgr.isActive((axis: bspAxis, a: me))),
      ask(() => mgr.isActive((axis: sspAxis, a: me))),
      ask(() => mem.slugOf((axis: bspAxis, a: me))),
      ask(() => mem.slugOf((axis: sspAxis, a: me))),
    ]);
    final citizen = r[3] as bool?;
    final claim = citizen == false
        ? await ask(() => PublicOSAccounts.getCitizenshipEligibility(me))
        : null;
    if (!mounted) return;
    setState(() {
      _chain = _chain.merge(_Chain(
        paidUntil: r[0] as BigInt?,
        grace: r[1] as BigInt?,
        compliant: r[2] as bool?,
        citizen: citizen,
        bspLive: r[4] as bool?,
        sspLive: r[5] as bool?,
        bspSlug: r[6] as String?,
        sspSlug: r[7] as String?,
        vouches: claim?.count,
        threshold: claim?.threshold,
      ));
      // Nothing left to pay for: a new citizen, or a server that serves them.
      if (_chain.citizen == true || _chain.sspLive == true) _month = null;
      // A name that ran out can't write anything, so the tour waits there.
      if (_chain.compliant == false &&
          !_replay &&
          !_busy &&
          (_step == TourStep.registry || _step == TourStep.lives)) {
        _step = TourStep.domain;
      }
    });
    _showOwnSsp();
    if (_chain.compliant == true) _kitReady ??= _loadKit(me);
    unawaited(_resyncSelf(me, citizen));
    unawaited(_offerClaim());
  }

  Future<void> _loadKit(EthereumAddress me) async {
    try {
      if (!_replay) {
        final own = await _readOwn(me);
        if (own != null && !isUntouched(own)) return;
        await PublicOSSoulbound.ensureKitMinted(me);
      }
      final ids = await PublicOSSoulbound.kitTokenIds(me);
      if (ids == null) return;
      _kitIds = ids;
      final art = await starterKitArt(ids);
      if (mounted) setState(() => _kit = art);
    } catch (e) {
      Log.e(_tag, 'Starter kit failed: $e');
    }
  }

  /// Their profile as the chain has it now, or null when it can't be read. A
  /// saved copy may lack records, and we would write over somebody's profile.
  Future<Contact?> _readOwn(EthereumAddress me) async {
    try {
      final c = await PublicOSContacts.fetchContact(me, requireRecords: true);
      if (mounted) setState(() => _own = !isUntouched(c));
      return c;
    } catch (e) {
      Log.e(_tag, 'Own profile not read: $e');
      return null;
    }
  }

  /// The saved contact's citizenship is what every picture is drawn from, and it
  /// is not read again on its own.
  Future<void> _resyncSelf(EthereumAddress me, bool? citizen) async {
    if (citizen == null || _resyncing || _self?.isCitizen == citizen) return;
    _resyncing = true;
    try {
      final fresh =
          await PublicOSContacts.fetchContact(me, forceMembership: true);
      AppStateNotifier.setMyContact(fresh);
      if (mounted) setState(() => _loaded = fresh);
    } catch (e) {
      Log.e(_tag, 'Own contact not refreshed: $e');
    } finally {
      _resyncing = false;
    }
  }

  // ── Servers ──────────────────────────────────────────────────────────────

  /// The device's country. The app's own language carries none.
  String? get _country => PlatformDispatcher.instance.locale.countryCode;

  Future<TourHost> _host(ProviderKind kind, ProviderEntry e) async {
    final (contact, door) = await (_person(e.owner), _door(kind, e.slug)).wait;
    return TourHost(
      e.slug,
      by: contact?.displayName ?? '',
      region: e.region,
      apiUrl: e.apiUrl,
      owner: contact,
      ownerAddress: e.owner.eip55With0x,
      door: door,
      charges: e.gatePaid == true,
    );
  }

  Future<Contact?> _person(EthereumAddress a) async {
    try {
      final saved = await PublicOSContacts.getContact(a);
      if (saved != null) return saved;
      final c = await PublicOSContacts.fetchContact(a, requireRecords: true);
      await PublicOSContacts.saveContact(c);
      return c;
    } catch (_) {
      return null;
    }
  }

  /// Whether a server takes this account. Not known reads as open: the
  /// transaction has the last word.
  Future<TourDoor> _door(ProviderKind kind, String slug) async {
    final me = _me;
    if (me == null) return TourDoor.open;
    final axis = kind == ProviderKind.bsp
        ? PublicOSTreasury.bspAxis
        : PublicOSTreasury.sspAxis;
    try {
      if (await PublicOSBsp.subsManagerContract
          .canJoin((axis: axis, slug: slug, a: me))) {
        return TourDoor.open;
      }
      final mem = PublicOSBsp.subsMemoryContract;
      // Their own is open to them, however full it is.
      if (await mem.slugOf((axis: axis, a: me)) == slug) return TourDoor.open;
      final p = await mem.policy((axis: axis, slug: slug));
      return p.inviteOnly ? TourDoor.invite : TourDoor.full;
    } catch (_) {
      return TourDoor.open;
    }
  }

  Future<List<ProviderEntry>> _directory(ProviderKind kind) async {
    try {
      return await fetchProviderDirectory(kind, 30);
    } catch (e) {
      Log.e(_tag, 'Directory read failed: $e');
      return const [];
    }
  }

  Future<void> _loadBsps() async {
    final dir = [...await _directory(ProviderKind.bsp)];
    if (dir.isEmpty) return;
    // Theirs, if they already have one, is always on the line.
    await _refresh();
    final slug = _chain.bspSlug ?? '';
    if (slug.isNotEmpty && !dir.any((e) => e.slug == slug)) {
      final e = await fetchProvider(ProviderKind.bsp, slug);
      if (e != null) dir.add(e);
    }
    final hosts =
        await Future.wait([for (final e in dir) _host(ProviderKind.bsp, e)]);
    if (!mounted) return;
    final theirs = hosts.any((h) => h.slug == _chain.bspSlug);
    setState(() {
      _ourBsp =
          theirs ? _chain.bspSlug : resolveAutoProvider(dir, _country)?.slug;
      if (!listEquals(
          [for (final h in hosts) h.slug], [for (final h in _bsps) h.slug])) {
        _bsp = hosts.first;
      }
      _bsps = hosts;
      _bsp = hosts.firstWhere((h) => h.slug == _bsp.slug, orElse: () => _bsp);
    });
  }

  Future<void> _loadSsp() async {
    await _refresh();
    if ((_chain.sspSlug ?? '').isNotEmpty) return;
    final e = resolveAutoProvider(await _directory(ProviderKind.ssp), _country);
    if (e == null) return;
    final h = await _host(ProviderKind.ssp, e);
    if (!mounted || _pickedSsp || (_chain.sspSlug ?? '').isNotEmpty) return;
    setState(() => _ssp = h);
  }

  /// The SSP they already have takes the place of the one we suggest, however
  /// late we learn of it. One that serves them also wins over a picked one.
  void _showOwnSsp() {
    final slug = _chain.sspSlug ?? '', live = _chain.sspLive == true;
    if (!mounted || _busy || _subscribed || slug.isEmpty) return;
    if (_pickedSsp && !live) return;
    final known = _ssp.slug == slug;
    if (known && !live) return;
    setState(() {
      if (!known) _ssp = TourHost(slug);
      if (live) _subscribed = _before = true;
      if (_step == TourStep.rules) _step = TourStep.subscribe;
    });
    if (!known) unawaited(_fillSsp(slug));
  }

  Future<void> _fillSsp(String slug) async {
    final e = await fetchProvider(ProviderKind.ssp, slug);
    if (e == null) return;
    final h = await _host(ProviderKind.ssp, e);
    if (mounted && _ssp.slug == slug) setState(() => _ssp = h);
  }

  Future<void> _loadRules() async {
    final slug = _ssp.slug;
    setState(() {
      _rules = null;
      _rulesRead = false;
    });
    TourRules r = (rules: null, status: SspRulesStatus.unreachable);
    try {
      final url = _ssp.apiUrl.isNotEmpty
          ? _ssp.apiUrl
          : (await fetchProvider(ProviderKind.ssp, slug))?.apiUrl ?? '';
      if (url.isNotEmpty) r = await PublicOSSsp.fetchRules(url);
    } catch (e) {
      Log.e(_tag, 'Rules not read: $e');
    }
    if (mounted && _ssp.slug == slug) setState(() => _rules = r);
  }

  Future<void> _loadPrice() async {
    try {
      final fee = await PublicOSTreasury.quoteSspSub(1);
      if (mounted) setState(() => _price = _ox(fee));
    } catch (_) {}
  }

  /// "0.6 OX".
  String _ox(BigInt wei) =>
      formatOx(wei).replaceFirst(RegExp(r'\.?0+(?= )'), '');

  /// By account name first; a server's own name finds it too.
  Future<TourFound?> _find(String q, bool bsp) async {
    final kind = bsp ? ProviderKind.bsp : ProviderKind.ssp;
    final (hex, named) = await (
      resolveAccountInput(q),
      fetchProvider(kind, q.toLowerCase()),
    ).wait;
    if (hex != null && RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(hex)) {
      final a = EthereumAddress.fromHex(hex);
      final (contact, slugs) = await (
        _person(a),
        bsp
            ? PublicOSBsp.bspRegistryMemoryContract.getBSPsByOwner((owner: a))
            : PublicOSBsp.socialServerRegistryMemoryContract
                .getSocialServersByOwner((owner: a)),
      ).wait;
      final entries =
          await Future.wait([for (final s in slugs) fetchProvider(kind, s)]);
      return TourFound(
        contact?.displayName ?? q,
        contact: contact,
        address: hex,
        hosts: await Future.wait([
          for (final e in entries)
            if (e != null) _host(kind, e),
        ]),
      );
    }
    if (named == null) return null;
    final h = await _host(kind, named);
    return TourFound(
      h.by.isEmpty ? h.slug : h.by,
      contact: h.owner,
      address: h.ownerAddress,
      hosts: [h],
    );
  }

  // ── What is pressed ──────────────────────────────────────────────────────

  void _go(TourStep s) {
    setState(() {
      _step = s;
      _failed = false;
    });
    if (s.index >= TourStep.profile.index && s.index <= TourStep.honest.index) {
      unawaited(_fill());
    }
  }

  /// One press at a time, and out only once.
  bool _pressing = false, _over = false;

  void _leave() {
    if (_over) return;
    _over = true;
    widget.onComplete();
  }

  Future<void> _next() async {
    if (_pressing) return;
    _pressing = true;
    try {
      await _press();
    } finally {
      _pressing = false;
    }
  }

  Future<void> _press() async {
    switch (_step) {
      case TourStep.what:
        _go(_chain.compliant == false && !_replay
            ? TourStep.domain
            : TourStep.registry);
      case TourStep.domain:
        await showDomainStoreSheet(context,
            showStatus: true, closeOnPaid: true);
        await _refresh();
        if (mounted && _chain.compliant == true) _go(TourStep.registry);
      case TourStep.lives when _myBsp != null:
        _go(TourStep.connected);
      case TourStep.lives:
        final host = _bsp;
        if (await _join(ProviderKind.bsp, host) && mounted) {
          // On the line for good, a friend's too, for when they come back to it.
          _ourBsp = _joinedBsp = host.slug;
          if (!_bsps.any((h) => h.slug == host.slug)) _bsps = [..._bsps, host];
          _go(TourStep.connected);
        }
      case TourStep.subscribe when !_subscribed:
        setState(() => _failed = false);
        if (!_replay && !await _clear(ProviderKind.ssp, _ssp)) return;
        if (!mounted) return;
        // Whoever is already signed up to it accepted them then.
        if (!_replay && _chain.sspSlug == _ssp.slug) return _joinSsp();
        _go(TourStep.rules);
        unawaited(_loadRules());
      case TourStep.rules:
        _go(TourStep.subscribe);
        await _joinSsp();
      case TourStep.honest:
        await _finish();
        if (!mounted) return;
        // The real gift comes after the tour, over the app.
        if (_citizen && _replay) {
          _go(TourStep.gift);
        } else {
          _leave();
        }
      case TourStep.gift:
        _leave();
      default:
        _go(TourStep.values[_step.index + 1]);
    }
  }

  Future<void> _joinSsp() async {
    if (await _join(ProviderKind.ssp, _ssp) && mounted) {
      setState(() => _subscribed = true);
    }
  }

  /// Whether [host] may be joined: we know who they are and which server they
  /// have, and joining would not swap a server of theirs that the page never
  /// showed. When it would, the page shows theirs instead.
  Future<bool> _clear(ProviderKind kind, TourHost host) async {
    final bsp = kind == ProviderKind.bsp;
    String? own() => bsp ? _chain.bspSlug : _chain.sspSlug;
    bool? live() => bsp ? _chain.bspLive : _chain.sspLive;
    bool known() =>
        _chain.citizen != null &&
        own() != null &&
        (own()!.isEmpty || live() != null);
    final shown = bsp ? _ourBsp : null;
    if (!known()) {
      await _work(() async {
        await _refresh();
        return known();
      });
      if (!mounted || !known()) return false;
    }
    final theirs = own()!;
    if (theirs.isEmpty || theirs == host.slug) return true;
    if (live() != true && (bsp ? shown == theirs : _pickedSsp)) return true;
    if (bsp) {
      await _loadBsps();
      if (mounted && _ourBsp != theirs) setState(() => _failed = true);
    } else {
      _showOwnSsp();
    }
    return false;
  }

  /// Subscribes to a server. The SSP's rules come before, and joining is
  /// accepting them. No deposit is asked for here: see [_loadFunds].
  Future<bool> _join(ProviderKind kind, TourHost host) async {
    if (_busy) return false;
    final bsp = kind == ProviderKind.bsp;
    setState(() => _failed = false);
    if (_replay) return _work(() async => true);

    if (!await _clear(kind, host) || !mounted) return false;
    if (host.slug == (bsp ? _chain.bspSlug : _chain.sspSlug) &&
        (bsp ? _chain.bspLive : _chain.sspLive) == true) {
      return _work(() async => true);
    }
    final axis = bsp ? PublicOSTreasury.bspAxis : PublicOSTreasury.sspAxis;
    return _work(() async {
      final tx =
          await PublicOSTreasury.subscribe(axis, host.slug, topUp: BigInt.zero);
      if (tx == null ||
          !await TxUtils.waitForReceipt(tx, label: 'Tour subscribe')) {
        return false;
      }
      // Moves to the new BSP if it answers.
      await PublicOS.upgradeRpcPostAuth();
      // One that was already on its way may have read before the receipt.
      await _refreshing;
      _chain = _chain.unsure;
      await _refresh();
      if (bsp || _chain.citizen == true) return true;
      // "You have your own place" is only said when it is so.
      return switch (_chain.sspLive) {
        true => true,
        false => await _loadFunds(),
        null => false,
      };
    });
  }

  /// Joining is free; a server with enough subscribers serves a private only
  /// from their deposit. Works out what a month costs and what could pay it, and
  /// answers whether it could.
  Future<bool> _loadFunds() async {
    try {
      var month = await PublicOSTreasury.quoteSspSub(1);
      if ((_chain.bspSlug ?? '').isNotEmpty) {
        month += await PublicOSTreasury.quoteBspSub(1);
      }
      final safe = await PublicOSSafe.getMainSafeAddress(_me!);
      final has = safe == null
          ? BigInt.zero
          : await PublicOSTreasury.getTokenBalance(
              EthereumAddress.fromHex(safe));
      if (!mounted) return false;
      setState(() {
        _month = month;
        _wallet = has;
      });
      return true;
    } catch (e) {
      Log.e(_tag, 'Funds not read: $e');
      return false;
    }
  }

  /// A month of their servers, or what they have: any amount works until it
  /// runs out.
  Future<void> _deposit() async {
    final month = _month, has = _wallet;
    if (_busy || month == null || has == BigInt.zero) return;
    final amount = has < month ? has : month;
    final l10n = context.l10n;
    final yes = await showPhigitalBottomSheet<bool>(
      context: context,
      wrapInChrome: false,
      builder: (_, __) => TourDepositSheet(
        title: l10n.onbProvSspTitle,
        name: _ssp.slug,
        region: regionName(l10n, _ssp.region),
        cost: amount,
        balance: has,
      ),
    );
    if (yes != true || !mounted) return;
    final ok = await _work(() async {
      final tx = await PublicOSTreasury.topUpBalance(amount);
      if (tx == null ||
          !await TxUtils.waitForReceipt(tx, label: 'Tour deposit')) {
        return false;
      }
      await _refreshing;
      await _refresh();
      return true;
    });
    if (ok && mounted) setState(() => _month = null);
  }

  /// Runs one press, long enough for its animation to be seen.
  Future<bool> _work(Future<bool> Function() f) async {
    setState(() => _busy = true);
    var ok = false;
    try {
      final r = await Future.wait<Object?>([
        // An answer that never comes is a failure: the page is not held for it.
        f().timeout(const Duration(seconds: 90)),
        Future.delayed(const Duration(milliseconds: 1400)),
      ]);
      ok = r.first == true;
    } catch (e) {
      Log.e(_tag, 'Step failed: $e');
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _failed = !ok;
      });
    }
    return ok;
  }

  /// A private may always go on without one; a citizen, once something failed,
  /// when no BSP takes them, or when they don't accept the SSP's rules.
  VoidCallback? get _skip {
    if (_busy || _replay) return null;
    return switch (_step) {
      // Not marked as seen: the tour is still there once the name is paid.
      TourStep.domain => _leave,
      TourStep.lives
          when _myBsp == null &&
              (!_citizen ||
                  _failed ||
                  _bsps.every((h) => h.door != TourDoor.open)) =>
        () => _askSkip(true),
      TourStep.rules => () => _askSkip(false),
      TourStep.subscribe when !_subscribed && (!_citizen || _failed) => () =>
          _askSkip(false),
      _ => null,
    };
  }

  Future<void> _askSkip(bool bsp) async {
    final l10n = context.l10n;
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => TourSkipDialog(
          missing: bsp ? l10n.onbProvBspTitle : l10n.onbProvSspTitle),
    );
    if (go == true && mounted) _go(bsp ? TourStep.place : TourStep.profile);
  }

  /// From every page, except while something is being sent. It only looks back:
  /// a server they joined stays theirs. The replay's first page goes back to
  /// Settings.
  VoidCallback? get _back {
    if (_busy) return null;
    final to = switch (_step) {
      TourStep.what => null,
      TourStep.domain => TourStep.what,
      TourStep.gift => TourStep.honest,
      TourStep.rules => TourStep.subscribe,
      // Whoever skipped the server never saw the page that says it worked.
      TourStep.place
          when !_replay && _chain.bspLive != true && _joinedBsp == null =>
        TourStep.lives,
      _ => TourStep.values[_step.index - 1],
    };
    if (to == null) return _replay ? _leave : null;
    return () {
      if (_pressing) return;
      _go(to);
    };
  }

  /// Dresses an untouched profile with the starter kit. Tried again on the next
  /// page if it did not go through.
  Future<void> _fill() async {
    if (_replay || _filled || _filling) return;
    _filling = true;
    try {
      await _kitReady;
      final me = _me, ids = _kitIds;
      if (me == null || ids == null) return;
      final contact = await _readOwn(me);
      if (contact == null) return;
      String? safe;
      try {
        safe = await PublicOSSafe.getMainSafeAddress(me);
      } catch (_) {}
      _filled = await fillUntouchedProfile(contact, ids, safe);
    } catch (e) {
      Log.e(_tag, 'Profile not filled: $e');
    } finally {
      _filling = false;
    }
  }

  Future<void> _finish() async {
    if (_replay) return;
    try {
      await PublicOSSettings.setSetting(
        OnboardingFlow.seenKey,
        Record.asSettings(
          key: OnboardingFlow.seenKey,
          value: 'true',
          isSystem: true,
          isExpired: false,
        ),
      );
    } catch (e) {
      Log.e(_tag, 'Could not store the completed flag: $e');
    }
    await WhatsNew.markSeen();
  }

  // ── Citizenship ──────────────────────────────────────────────────────────

  /// Offered once, as soon as we know; the link above the button stays.
  Future<void> _offerClaim() async {
    if (_replay || _claimOffered || !_chain.canClaim || !mounted) return;
    _claimOffered = true;
    await _claim();
  }

  Future<void> _claim() async {
    if (await showCitizenshipClaimSheet(context) && mounted) {
      // A citizen owes no deposit, whenever the next read arrives.
      setState(() => _month = null);
      await _refreshing;
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppStateNotifier.instance!,
        builder: (context, _) {
          final self = _self;
          if (self != null) _own ??= !isUntouched(self);
          final paid = _chain.paidUntil, back = _back;
          return PopScope(
            canPop: back == null && !_busy,
            onPopInvokedWithResult: (did, _) {
              if (!did) back?.call();
            },
            child: TourSelf(
              name: self?.displayName ?? '',
              contact: self,
              kitPicture: _own == true ? null : _kit[0],
              child: TourView(
                step: _step,
                citizen: _citizen,
                busy: _busy,
                failed: _failed,
                replay: _replay,
                rules: _rules,
                rulesRead: _rulesRead,
                onRulesRead: () => setState(() => _rulesRead = true),
                onRulesRetry: _loadRules,
                bsps: _bsps,
                ourBsp: _ourBsp,
                myBsp: _myBsp,
                bsp: _bsp,
                ssp: _ssp,
                subscribed: _subscribed,
                subscribedBefore: _before,
                price: _price,
                needs: _month == null ? null : _ox(_month!),
                onDeposit:
                    _month == null || _wallet == BigInt.zero ? null : _deposit,
                kit: _own == true && !_replay ? null : _kit,
                domainUntil: paid == null || paid == BigInt.zero
                    ? null
                    : MaterialLocalizations.of(context).formatMediumDate(
                        DateTime.fromMillisecondsSinceEpoch(
                            (paid + (_chain.grace ?? BigInt.zero)).toInt() *
                                1000)),
                find: _find,
                onBsp: (h) => setState(() => _bsp = h),
                onSsp: (h) => setState(() {
                  _ssp = h;
                  _pickedSsp = true;
                }),
                onNext: _next,
                onBack: back,
                onSkip: _skip,
                onClaim: !_replay && !_busy && _chain.canClaim ? _claim : null,
              ),
            ),
          );
        },
      );
}
