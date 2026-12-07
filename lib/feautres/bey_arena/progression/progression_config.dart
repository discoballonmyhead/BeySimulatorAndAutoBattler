import 'dart:convert';

import '../engine/model/part_spec.dart';
import 'level_curve.dart';

/// One currency of the multi-coin economy.
class CurrencyDef {
  const CurrencyDef(this.id, this.name);
  final String id;
  final String name;
}

/// A cost in one or more currencies (all must be paid), e.g. {coins: 200}.
typedef Cost = Map<String, int>;

enum BladeRarity {
  common,
  rare,
  epic;

  static BladeRarity parse(Object? v) =>
      BladeRarity.values.firstWhere((r) => r.name == '$v', orElse: () => BladeRarity.common);
}

class BannerDef {
  const BannerDef({
    required this.id,
    required this.name,
    required this.cost,
    required this.cost10,
    this.weights = const {BladeRarity.common: 70, BladeRarity.rare: 25, BladeRarity.epic: 5},
    this.pityEvery = 30,
    this.spirits = const {BladeRarity.common: 1, BladeRarity.rare: 3, BladeRarity.epic: 8},
  });

  final String id;
  final String name;
  final Cost cost;
  final Cost cost10;
  final Map<BladeRarity, int> weights;

  /// An epic at the latest on this pull since the last epic.
  final int pityEvery;

  /// Spirits per drop by rarity.
  final Map<BladeRarity, int> spirits;

  factory BannerDef.fromJson(Map<String, Object?> j) {
    Map<BladeRarity, int> rmap(Object? v, Map<BladeRarity, int> d) {
      if (v is! Map) return d;
      return {for (final r in BladeRarity.values) if (v[r.name] is num) r: (v[r.name] as num).toInt()};
    }

    return BannerDef(
      id: '${j['id']}',
      name: '${j['name'] ?? j['id']}',
      cost: _cost(j['cost']),
      cost10: _cost(j['cost10']),
      weights: rmap(j['weights'], const {BladeRarity.common: 70, BladeRarity.rare: 25, BladeRarity.epic: 5}),
      pityEvery: (j['pityEvery'] as num?)?.toInt() ?? 30,
      spirits: rmap(j['spirits'], const {BladeRarity.common: 1, BladeRarity.rare: 3, BladeRarity.epic: 8}),
    );
  }
}

Cost _cost(Object? v) => v is Map
    ? {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()}
    : const {};

/// Battle rewards (game XP, bey XP, currencies).
class RewardRules {
  const RewardRules({
    this.winXp = 60,
    this.lossXp = 25,
    this.koXp = 10,
    this.beyXpShare = 1.0,
    this.win = const {'coins': 80, 'tokens': 1},
    this.loss = const {'coins': 30},
  });

  final int winXp;
  final int lossXp;

  /// Extra XP per opponent bey knocked out.
  final int koXp;

  /// Share of the player XP each bey that fought receives.
  final double beyXpShare;
  final Cost win;
  final Cost loss;

  factory RewardRules.fromJson(Map<String, Object?> j) => RewardRules(
        winXp: (j['winXp'] as num?)?.toInt() ?? 60,
        lossXp: (j['lossXp'] as num?)?.toInt() ?? 25,
        koXp: (j['koXp'] as num?)?.toInt() ?? 10,
        beyXpShare: (j['beyXpShare'] as num?)?.toDouble() ?? 1.0,
        win: j['win'] == null ? const {'coins': 80, 'tokens': 1} : _cost(j['win']),
        loss: j['loss'] == null ? const {'coins': 30} : _cost(j['loss']),
      );
}

/// Shop prices for ratchets and bits (CX breakdown parts are not sold).
class ShopRules {
  const ShopRules({
    this.ratchet = const [{'coins': 150}, {'tokens': 3}],
    this.bit = const [{'coins': 200}, {'gems': 15}],
    this.archetypeFactor = const {
      Archetype.attack: 1.1,
      Archetype.defense: 1.0,
      Archetype.stamina: 1.0,
      Archetype.balance: 1.05,
      Archetype.unknown: 1.0,
    },
    this.maxUnlockLevel = 20,
  });

  /// Alternative prices (pay any one).
  final List<Cost> ratchet;
  final List<Cost> bit;
  final Map<Archetype, double> archetypeFactor;

  /// Parts unlock in the shop spread between level 1 and this.
  final int maxUnlockLevel;

  factory ShopRules.fromJson(Map<String, Object?> j) {
    List<Cost> list(Object? v, List<Cost> d) =>
        v is List ? [for (final c in v) _cost(c)] : d;
    return ShopRules(
      ratchet: list(j['ratchet'], const [{'coins': 150}, {'tokens': 3}]),
      bit: list(j['bit'], const [{'coins': 200}, {'gems': 15}]),
      maxUnlockLevel: (j['maxUnlockLevel'] as num?)?.toInt() ?? 20,
    );
  }
}

class ProgressionConfig {
  ProgressionConfig({
    LevelCurve? playerCurve,
    LevelCurve? beyCurve,
    this.currencies = const [
      CurrencyDef('coins', 'Coins'),
      CurrencyDef('gems', 'Gems'),
      CurrencyDef('tokens', 'Battle tokens'),
    ],
    this.startingWallet = const {'coins': 500, 'gems': 60},
    this.starterBlades = 3,
    this.starterRatchets = 2,
    this.starterBits = 3,
    this.unlockEveryLevels = 3,
    this.unlockSpirits = 10,
    this.spiritXp = 40,
    this.masteryCosts = const [
      {'spirits': 5, 'coins': 100},
      {'spirits': 10, 'coins': 200},
      {'spirits': 15, 'coins': 300},
      {'spirits': 20, 'coins': 450},
      {'spirits': 30, 'coins': 600},
      {'spirits': 40, 'coins': 800},
      {'spirits': 55, 'coins': 1000},
      {'spirits': 70, 'coins': 1300},
      {'spirits': 90, 'coins': 1600},
      {'spirits': 120, 'coins': 2000},
    ],
    this.banners = const [
      BannerDef(id: 'standard', name: 'Spirit Summon', cost: {'gems': 10}, cost10: {'gems': 90}),
    ],
    this.rewards = const RewardRules(),
    this.shop = const ShopRules(),
    this.rarityByName = const {},
  })  : playerCurve = playerCurve ??
            LevelCurve.generate(
              levels: 50,
              first: 100,
              generator: const CurveGenerator(constant: 40, ratio: 1.04),
              brackets: const [
                LevelBracket(1, 9, 'Rookie'),
                LevelBracket(10, 19, 'Blader'),
                LevelBracket(20, 34, 'Ace'),
                LevelBracket(35, 49, 'Champion'),
                LevelBracket(50, 50, 'Legend'),
              ],
              rewards: const {
                5: {'coins': 300},
                10: {'gems': 30},
                15: {'coins': 600},
                20: {'gems': 50},
                30: {'gems': 80},
                40: {'gems': 100},
                50: {'gems': 200},
              },
            ),
        beyCurve = beyCurve ??
            LevelCurve.generate(levels: 30, first: 80, generator: const CurveGenerator(constant: 30, ratio: 1.03));

  final LevelCurve playerCurve;
  final LevelCurve beyCurve;
  final List<CurrencyDef> currencies;
  final Cost startingWallet;
  final int starterBlades;
  final int starterRatchets;
  final int starterBits;

  /// A random locked blade unlocks every this many player levels.
  final int unlockEveryLevels;

  /// Spirits needed to unlock a locked blade in the crafter.
  final int unlockSpirits;

  /// Bey XP per spirit fed in the crafter.
  final int spiritXp;

  /// Mastery n+1 costs masteryCosts[n] ("spirits" = that blade's spirits).
  final List<Cost> masteryCosts;
  final List<BannerDef> banners;
  final RewardRules rewards;
  final ShopRules shop;

  /// Lower-case name fragment -> rarity (otherwise a stable hash decides).
  final Map<String, BladeRarity> rarityByName;

  int get maxMastery => masteryCosts.length;

  String currencyName(String id) =>
      currencies.where((c) => c.id == id).map((c) => c.name).firstOrNull ?? (id == 'spirits' ? 'Spirits' : id);

  factory ProgressionConfig.fromJsonString(String s) =>
      ProgressionConfig.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));

  factory ProgressionConfig.fromJson(Map<String, Object?> j) {
    Map<String, Object?>? m(String k) => j[k] is Map ? Map<String, Object?>.from(j[k] as Map) : null;
    final d = ProgressionConfig();
    return ProgressionConfig(
      playerCurve: m('playerCurve') == null ? null : LevelCurve.fromJson(m('playerCurve')!),
      beyCurve: m('beyCurve') == null ? null : LevelCurve.fromJson(m('beyCurve')!),
      currencies: j['currencies'] is List
          ? [
              for (final c in j['currencies'] as List)
                if (c is Map) CurrencyDef('${c['id']}', '${c['name'] ?? c['id']}'),
            ]
          : d.currencies,
      startingWallet: j['startingWallet'] == null ? d.startingWallet : _cost(j['startingWallet']),
      starterBlades: (j['starterBlades'] as num?)?.toInt() ?? d.starterBlades,
      starterRatchets: (j['starterRatchets'] as num?)?.toInt() ?? d.starterRatchets,
      starterBits: (j['starterBits'] as num?)?.toInt() ?? d.starterBits,
      unlockEveryLevels: (j['unlockEveryLevels'] as num?)?.toInt() ?? d.unlockEveryLevels,
      unlockSpirits: (j['unlockSpirits'] as num?)?.toInt() ?? d.unlockSpirits,
      spiritXp: (j['spiritXp'] as num?)?.toInt() ?? d.spiritXp,
      masteryCosts: j['masteryCosts'] is List ? [for (final c in j['masteryCosts'] as List) _cost(c)] : d.masteryCosts,
      banners: j['banners'] is List
          ? [for (final b in j['banners'] as List) if (b is Map) BannerDef.fromJson(Map<String, Object?>.from(b))]
          : d.banners,
      rewards: m('rewards') == null ? d.rewards : RewardRules.fromJson(m('rewards')!),
      shop: m('shop') == null ? d.shop : ShopRules.fromJson(m('shop')!),
      rarityByName: m('rarityByName') == null
          ? const {}
          : {for (final e in m('rarityByName')!.entries) e.key.toLowerCase(): BladeRarity.parse(e.value)},
    );
  }
}
