import 'dart:math';
import 'dart:ui';

import 'package:publicos_core/publicos_core.dart';
import 'package:publicos_desktop/widgets/profile/content_card.dart';
import 'package:publicos_desktop/widgets/profile/profile_grid.dart';

/// The starter (soulbound) kit on a profile: its art, and the records the
/// welcome tour dresses an untouched profile with.

/// The kit's five pieces, in the contract's own order.
const int _kPfp = 0,
    _kBanner = 1,
    _kHorizontal = 2,
    _kVertical = 3,
    _kSquare = 4;

const int _kKitCols = ProfileGridGeometry.columns; // 4
const int _kKitRows = 4;

/// Shape decides the piece: the wide and tall ones are drawn to stretch along
/// their own axis only.
int _pieceFor(int w, int h) =>
    w > 1 ? _kHorizontal : (h > 1 ? _kVertical : _kSquare);

NftAvatarRef _ref(BigInt id) => NftAvatarRef(
      chain: PublicOS.CHAIN_ID,
      standard: 'erc721',
      contract: PublicOSSoulbound.kitContractAddress,
      tokenId: id.toString(),
    );

/// The art of each piece, as far as it resolves.
Future<Map<int, String>> starterKitArt(List<BigInt> ids) async {
  final all = await Future.wait([
    for (var i = 0; i < ids.length; i++)
      PublicOSContacts.resolveNftAvatarData(_ref(ids[i]))
          .then((m) => m?['image'] as String?)
          .catchError((_) => null),
  ]);
  return {
    for (var i = 0; i < all.length; i++)
      if (all[i] != null) i: all[i]!,
  };
}

/// Whether nobody has touched this profile: no picture, no banner, no record of
/// any kind. One is enough to make it theirs. An emptied record is not one.
bool isUntouched(Contact c) =>
    !c.records.any((r) => r.value.isNotEmpty && !r.isExpired);

/// Dresses an untouched profile: picture, banner and cards, in one transaction.
/// A profile with anything on it is left alone. Answers whether there is
/// nothing left to do.
Future<bool> fillUntouchedProfile(
    Contact contact, List<BigInt> ids, String? mainSafe) async {
  if (!isUntouched(contact)) return true;
  return PublicOSContacts.setMultipleRecords([
    Record.asSettings(
      key: 'profile.avatar.nft',
      value: _ref(ids[_kPfp]).encode(),
      isSystem: true,
    ),
    Record.asSettings(
      key: 'profile.banner.nft',
      value: _ref(ids[_kBanner]).encode(),
      isSystem: true,
    ),
    ..._cards(ids, mainSafe),
  ]);
}

/// The grid places by rank, so the order of the list is the arrangement.
List<Record> _cards(List<BigInt> ids, String? mainSafe) {
  final rng = Random();
  String? rank;
  var kit = 0;
  return [
    for (final s in _randomLayout(rng, _rollPrefills(rng, mainSafe)))
      if (s.prefill case final p?)
        p.copyWith(rank: rank = keyBetween(rank, null))
      else
        Record.asProfile(
          key: 'card.kit_${kit++}',
          value: _ref(ids[s.offset]).encode(),
          expiration: Record.never,
          width: s.w,
          height: s.h,
          noTitle: true,
          rank: rank = keyBetween(rank, null),
          customMetadataAttributes: {
            'cardKind': 'nft',
            'name': 'NFT #${ids[s.offset]}',
            'isImageRecord': true,
          },
        ),
  ];
}

/// The cards that are not kit art: one that opens the PublicOS profile, and,
/// once the MainSafe is known, one that pays it.
List<Record> _rollPrefills(Random rng, String? mainSafe) {
  final copy = _prefillCopy();
  T pick<T>(List<T> options) => options[rng.nextInt(options.length)];
  final img = pick(_kPrefillImages);
  final os = pick([
    (w: 1, h: 1),
    (w: 1, h: 2),
    if (img.wide) (w: 2, h: 1),
    (w: 2, h: 2),
  ]);
  final tip = pick([(w: 1, h: 1), (w: 2, h: 1)]);
  final withImage = rng.nextBool();
  return [
    _prefillCard(
      'os',
      w: os.w,
      h: os.h,
      line: copy[img.line]!,
      image: img.url,
      link: 'https://publicos.dev/publicosAddress/$_kPublicosOrgAddress',
    ),
    if (mainSafe != null && CardTip.isAddress(mainSafe))
      _prefillCard(
        'tip',
        w: tip.w,
        h: tip.h,
        line: copy['tip']!,
        image: withImage ? _kTipImage : null,
        color: withImage ? null : _kTipColor,
        tip: CardTip(
            to: mainSafe, chainId: PublicOS.CHAIN_ID, token: CardTip.ox),
      ),
  ];
}

/// One card in a kit arrangement: which piece supplies the art, and the
/// footprint it takes on the profile grid.
///
/// **No position.** The grid packs by rank, so the *order* of a list of these
/// is the arrangement — storing coordinates too would give two sources of
/// truth for where a card sits, and the records only carry one of them.
///
/// [prefill] is set for the prefill's own content cards (PublicOS ·
/// tip): the record IS the card, footprint
/// included, and [offset] is unused (-1). Null for every kit tile.
typedef _CardSpec = ({int offset, int w, int h, Record? prefill});

/// A random arrangement of the kit that tiles the 4×4 block exactly.
///
/// **Every tile is 1×N or N×1 — never 2×2 or larger**. That is not
/// only taste: each kit has one horizontal, one vertical and (at least) one
/// square piece, and a chunky block has no art that fits it. Shape and art are
/// chosen together here, so a horizontal SVG never lands in a tall slot.
///
/// **Identical under both collections.** It picks footprints; [source] turns
/// each footprint into an offset. Tier 2's nine squares therefore need no
/// second algorithm — the pool is simply longer.
///
/// Fills the first free cell each pass, taking a random legal footprint from
/// it. Filling the *first* free cell is what guarantees termination and a
/// gapless tiling: every cell becomes "first free" eventually, and a piece
/// only ever extends right or down from it into cells already known free.
///
/// **Starts from [occupied]**, which may already hold the prefill's special
/// cards (see [_randomLayout]); the kit fills every cell still free. Returns
/// each tile with its top-left cell, because the caller interleaves them with
/// the specials by position before ranking.
List<({int r, int c, _CardSpec spec})> _randomKitTiles(
    Random rng, List<List<bool>> occupied) {
  final out = <({int r, int c, _CardSpec spec})>[];

  // How many of each direction the layout already carries. Drives the decay
  // below, and counted separately so the two directions never suppress one
  // another.
  var usedHorizontal = 0;
  var usedVertical = 0;

  while (true) {
    int? fr;
    int? fc;
    outer:
    for (var r = 0; r < _kKitRows; r++) {
      for (var c = 0; c < _kKitCols; c++) {
        if (!occupied[r][c]) {
          fr = r;
          fc = c;
          break outer;
        }
      }
    }
    if (fr == null || fc == null) break;

    var maxW = 0;
    while (fc + maxW < _kKitCols && !occupied[fr][fc + maxW]) {
      maxW++;
    }
    var maxH = 0;
    while (fr + maxH < _kKitRows && !occupied[fr + maxH][fc]) {
      maxH++;
    }

    // ── Pick a SHAPE CLASS first, then a size inside it ──
    //
    // Choosing uniformly over every candidate footprint was quietly biased
    // toward bars, and not by a little: at a fresh 4x4 corner the options are
    // one square, three widths and three heights, so the square came up
    // **1 time in 7** even though it is one of only three shapes. A multi-cell
    // shape was winning simply because it has more sizes to offer.
    //
    // Picking the class first removes that entirely — square, horizontal and
    // vertical compete as three things, not as one against six.
    //
    // **Then each direction decays as it gets used**: the
    // first bar is full weight, a second is worth half, a third a third. The
    // two directions count separately, so a layout that already has a long
    // horizontal still happily takes a vertical — it is the *repetition* of a
    // direction that gets discouraged, not the mixing of them. The square never
    // decays, which is what makes it the thing a crowded grid falls back to.
    final options = <({int cls, double weight})>[
      (cls: 0, weight: 1.0), // square — always available, never decays
      if (maxW >= 2) (cls: 1, weight: 1.0 / (1 + usedHorizontal)),
      if (maxH >= 2) (cls: 2, weight: 1.0 / (1 + usedVertical)),
    ];

    final total = options.fold<double>(0, (a, o) => a + o.weight);
    var roll = rng.nextDouble() * total;
    var cls = options.first.cls;
    for (final o in options) {
      roll -= o.weight;
      if (roll <= 0) {
        cls = o.cls;
        break;
      }
    }

    // Size is uniform WITHIN the class — the weighting is about which shape,
    // not about how long it is.
    final ({int w, int h}) shape;
    switch (cls) {
      case 1:
        shape = (w: 2 + rng.nextInt(maxW - 1), h: 1);
        usedHorizontal++;
      case 2:
        shape = (w: 1, h: 2 + rng.nextInt(maxH - 1));
        usedVertical++;
      default:
        shape = (w: 1, h: 1);
    }
    final _CardSpec pick = (
      offset: _pieceFor(shape.w, shape.h),
      w: shape.w,
      h: shape.h,
      prefill: null,
    );
    for (var dr = 0; dr < pick.h; dr++) {
      for (var dc = 0; dc < pick.w; dc++) {
        occupied[fr + dr][fc + dc] = true;
      }
    }
    out.add((r: fr, c: fc, spec: pick));
  }
  return out;
}

/// A random profile: the prefill's special cards dropped at random spots,
/// then the kit filling every cell left.
///
/// **Biggest special first**, each at a random position where it fits. The
/// kit always closes the gaps — a 1×1 fits any hole — so the result tiles the
/// 4×4 exactly. Three big specials can box each other out, so a failed
/// placement re-rolls the whole layout; with no specials it never fails.
///
/// 🔑 **Ranks follow the row-major order of each tile's top-left cell**, specials
/// and kit interleaved. The grid packs by rank (first free cell, monotonic
/// cursor), and for a gapless tiling that order reproduces the drawn layout
/// exactly.
List<_CardSpec> _randomLayout(Random rng, List<Record> prefills) {
  final bySize = [...prefills]
    ..sort((a, b) => (b.width * b.height).compareTo(a.width * a.height));
  for (var attempt = 0; attempt < 50; attempt++) {
    final occupied = List.generate(
      _kKitRows,
      (_) => List.filled(_kKitCols, false),
    );
    final placed = <({int r, int c, _CardSpec spec})>[];
    var ok = true;
    for (final p in bySize) {
      final w = p.width.clamp(1, _kKitCols);
      final h = p.height.clamp(1, _kKitRows);
      final spots = <({int r, int c})>[];
      for (var r = 0; r + h <= _kKitRows; r++) {
        for (var c = 0; c + w <= _kKitCols; c++) {
          var free = true;
          for (var dr = 0; dr < h && free; dr++) {
            for (var dc = 0; dc < w; dc++) {
              if (occupied[r + dr][c + dc]) {
                free = false;
                break;
              }
            }
          }
          if (free) spots.add((r: r, c: c));
        }
      }
      if (spots.isEmpty) {
        ok = false;
        break;
      }
      final at = spots[rng.nextInt(spots.length)];
      for (var dr = 0; dr < h; dr++) {
        for (var dc = 0; dc < w; dc++) {
          occupied[at.r + dr][at.c + dc] = true;
        }
      }
      placed
          .add((r: at.r, c: at.c, spec: (offset: -1, w: w, h: h, prefill: p)));
    }
    if (!ok) continue;
    placed.addAll(_randomKitTiles(rng, occupied));
    placed.sort(
        (a, b) => (a.r * _kKitCols + a.c).compareTo(b.r * _kKitCols + b.c));
    return [for (final t in placed) t.spec];
  }
  // Fifty failed placements means the specials cannot share one grid; drop
  // them rather than write nothing.
  return _randomLayout(rng, const []);
}

// ════════════════════════════════════════════════════════════════════════════
//  THE PREFILL'S SPECIAL CARDS
// ════════════════════════════════════════════════════════════════════════════
//
// The kit alone shows one thing a profile can do. Up to two content cards
// join it to teach the rest:
// a PublicOS card (an image + one line) that opens the publicos org, and a tip
// card that pays the user's MainSafe. Each is ONE line, a verb + an emoji, in
// the card's body: the body has no link-glyph reserve, so the line survives a
// 1-wide card (the title's 30 px both-side reserve cut it to two letters).

/// The `publicos` org — where the PublicOS card goes.
///
/// ⚠️ ROOT-ORG COUPLED, like `feeds_settings_sheet.dart`'s copy of the same
/// address: an account is a CREATE-deployed Blueprint, so this dies with every
/// genesis. Re-point on any reset:
/// `MR.getModuleAddress(keccak256("PUBLICOS_ROOT_ORG"))`.
const String _kPublicosOrgAddress =
    '0x814f894Eb8F1B36b615baeCB7c4a35eBACa739bD';

/// The tip card's image — a tip card's art — or, half
/// the time, its plain teal.
const String _kTipImage =
    'https://feeds.publicos.dev/media/accec038.1790456629.jpg';
const Color _kTipColor = Color(0xFF0F766E);

/// The five PublicOS cards: an image and the line it carries.
///
/// Deleting them from the server breaks this card on every profile that has it. Square art with the subject in the
/// centre, so it survives a 1×1, 1×2, 2×1 or 2×2 crop — except the astronaut,
/// whose head and feet a 2×1 cuts ([wide] false).
const List<({String url, String line, bool wide})> _kPrefillImages = [
  (
    url: 'https://feeds.publicos.dev/media/a6d42d73.1791064909.jpg',
    line: 'explore', // astronaut
    wide: false,
  ),
  (
    url: 'https://feeds.publicos.dev/media/3f77a74d.1791064911.jpg',
    line: 'discover', // earth cutaway
    wide: true,
  ),
  (
    url: 'https://feeds.publicos.dev/media/a7fd97c6.1791064912.jpg',
    line: 'hi', // scattered planets
    wide: true,
  ),
  (
    url: 'https://feeds.publicos.dev/media/c39aef61.1791064914.jpg',
    line: 'join', // solar system
    wide: true,
  ),
  (
    url: 'https://feeds.publicos.dev/media/36686070.1791064915.jpg',
    line: 'build', // domed city
    wide: true,
  ),
];

/// Every line, in every language the prefill speaks.
///
/// **Hardcoded on purpose, not in the .arb files**: the app ships en + es only
/// and Flutter resolves every other locale to en, but these cards are written
/// to chain in the language of the *device*: the languages covering most
/// people, English for the rest. Chinese and Hindi were left out deliberately.
/// Everything outside es and en is a machine translation awaiting a native read.
const Map<String, Map<String, String>> _kPrefillCopy = {
  'en': {
    'tip': 'Tips 🪙',
    'explore': 'Explore 🔭',
    'discover': 'Discover 🌍',
    'hi': 'Say hi 👋',
    'join': 'Join 🚀',
    'build': 'Build 🛠️',
  },
  'es': {
    'tip': 'Propinas 🪙',
    'explore': 'Explora 🔭',
    'discover': 'Descubre 🌍',
    'hi': 'Saluda 👋',
    'join': 'Únete 🚀',
    'build': 'Construye 🛠️',
  },
  'pt': {
    'tip': 'Gorjetas 🪙',
    'explore': 'Explore 🔭',
    'discover': 'Descubra 🌍',
    'hi': 'Diga oi 👋',
    'join': 'Participe 🚀',
    'build': 'Construa 🛠️',
  },
  'fr': {
    'tip': 'Pourboires 🪙',
    'explore': 'Explore 🔭',
    'discover': 'Découvre 🌍',
    'hi': 'Dis bonjour 👋',
    'join': 'Rejoins-nous 🚀',
    'build': 'Construis 🛠️',
  },
  'de': {
    'tip': 'Trinkgeld 🪙',
    'explore': 'Erkunde 🔭',
    'discover': 'Entdecke 🌍',
    'hi': 'Sag hallo 👋',
    'join': 'Mach mit 🚀',
    'build': 'Bau mit 🛠️',
  },
  'ru': {
    'tip': 'Чаевые 🪙',
    'explore': 'Исследуй 🔭',
    'discover': 'Открывай 🌍',
    'hi': 'Привет! 👋',
    'join': 'Вступай 🚀',
    'build': 'Создавай 🛠️',
  },
  'ja': {
    'tip': 'チップ 🪙',
    'explore': '探検しよう 🔭',
    'discover': '発見しよう 🌍',
    'hi': 'あいさつしよう 👋',
    'join': '参加しよう 🚀',
    'build': 'つくろう 🛠️',
  },
  'ar': {
    'tip': 'إكراميات 🪙',
    'explore': 'استكشف 🔭',
    'discover': 'اكتشف 🌍',
    'hi': 'قل مرحبًا 👋',
    'join': 'انضم 🚀',
    'build': 'ابنِ 🛠️',
  },
  'id': {
    'tip': 'Tip 🪙',
    'explore': 'Jelajahi 🔭',
    'discover': 'Temukan 🌍',
    'hi': 'Sapa 👋',
    'join': 'Gabung 🚀',
    'build': 'Bangun 🛠️',
  },
  'vi': {
    'tip': 'Tiền tip 🪙',
    'explore': 'Khám phá 🔭',
    'discover': 'Tìm hiểu 🌍',
    'hi': 'Chào nhé 👋',
    'join': 'Tham gia 🚀',
    'build': 'Xây dựng 🛠️',
  },
  'tr': {
    'tip': 'Bahşiş 🪙',
    'explore': 'Keşfet 🔭',
    'discover': 'Bul 🌍',
    'hi': 'Selam ver 👋',
    'join': 'Katıl 🚀',
    'build': 'İnşa et 🛠️',
  },
};

/// The prefill's language: the **device's**, when the table has it; English
/// otherwise. Read off the platform, not the app — the app's own locale is
/// only ever en or es. Malay reads the Indonesian lines; pt-PT reads pt-BR's.
Map<String, String> _prefillCopy() {
  var code = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
  if (code == 'ms') code = 'id';
  return _kPrefillCopy[code] ?? _kPrefillCopy['en']!;
}

/// One prefill card, as the content-card editor would write it: one line in
/// the body, no title, never expiring. [kind] becomes the key
/// (`card.prefill_<kind>`), so a reshuffle overwrites it in place.
Record _prefillCard(
  String kind, {
  required int w,
  required int h,
  required String line,
  String? image,
  CardGradient? gradient,
  Color? color,
  String? link,
  CardTip? tip,
}) =>
    ContentCard(
      body: line,
      image: image,
      gradient: gradient,
      color: color,
      link: link,
      tip: tip,
      width: w,
      height: h,
    ).toRecord(id: 'prefill_$kind');
