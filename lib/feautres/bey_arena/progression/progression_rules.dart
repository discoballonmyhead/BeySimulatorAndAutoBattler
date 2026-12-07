import 'dart:math' as math;

import '../engine/core/rng.dart';
import '../engine/mechanics/keyword_spec.dart';
import '../engine/model/bey_build.dart';
import '../engine/model/part_spec.dart';
import 'arena_profile.dart';
import 'progression_config.dart';
import 'skill_tree.dart';

/// Something a player received or reached, for reward screens.
sealed class Grant {
  const Grant();
}

class XpGrant extends Grant {
  const XpGrant(this.amount, {this.bladeId});
  final int amount;
  final String? bladeId;
}

class LevelUpGrant extends Grant {
  const LevelUpGrant(this.level, {this.bladeId, this.bracket});
  final int level;
  final String? bladeId;
  final String? bracket;
}

class CurrencyGrant extends Grant {
  const CurrencyGrant(this.currency, this.amount);
  final String currency;
  final int amount;
}

class BladeUnlockedGrant extends Grant {
  const BladeUnlockedGrant(this.bladeId);
  final String bladeId;
}

class SpiritsGrant extends Grant {
  const SpiritsGrant(this.bladeId, this.amount, this.rarity);
  final String bladeId;
  final int amount;
  final BladeRarity rarity;
}

class PartGrant extends Grant {
  const PartGrant(this.partId);
  final String partId;
}

class MasteryGrant extends Grant {
  const MasteryGrant(this.bladeId, this.mastery);
  final String bladeId;
  final int mastery;
}

class NodeGrant extends Grant {
  const NodeGrant(this.bladeId, this.nodeId);
  final String bladeId;
  final String nodeId;
}

/// The outcome of a rule: the new profile, or an error (profile unchanged).
class RuleResult {
  const RuleResult(this.profile, {this.error, this.grants = const []});
  final ArenaProfile profile;
  final String? error;
  final List<Grant> grants;
  bool get ok => error == null;
}

/// A shop entry (ratchets and bits only).
class ShopItem {
  const ShopItem({required this.part, required this.prices, required this.unlockLevel});
  final PartSpec part;

  /// Pay any one of these.
  final List<Cost> prices;
  final int unlockLevel;
}

/// What a finished battle reports for rewards.
class BattleSummary {
  const BattleSummary({required this.won, required this.draw, required this.knockOuts, required this.fought});
  final bool won;
  final bool draw;

  /// Opponent beys knocked out.
  final int knockOuts;

  /// The player's blade ids that took part.
  final List<String> fought;
}

/// All progression rules, as pure functions on [ArenaProfile]. The test app
/// runs them locally; the main app's server can run the same ones.
class ArenaRules {
  ArenaRules(this.config, this.trees);

  final ProgressionConfig config;
  final SkillTreeCatalog trees;

  int playerLevel(ArenaProfile p) => config.playerCurve.levelOf(p.xp);
  int beyLevel(OwnedBey b) => config.beyCurve.levelOf(b.xp);

  static int _hash(String s) {
    var h = 0x811C9DC5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  BladeRarity rarityOf(PartSpec blade) {
    final n = blade.name.toLowerCase();
    for (final e in config.rarityByName.entries) {
      if (n.contains(e.key)) return e.value;
    }
    final h = _hash(blade.id) % 100;
    return h < 60 ? BladeRarity.common : (h < 90 ? BladeRarity.rare : BladeRarity.epic);
  }

  bool _canPay(ArenaProfile p, Cost cost, {String? bladeId}) => cost.entries.every((e) =>
      e.key == 'spirits' ? (p.spirits[bladeId] ?? 0) >= e.value : p.coins(e.key) >= e.value);

  void _pay(ArenaProfile p, Cost cost, {String? bladeId}) {
    for (final e in cost.entries) {
      if (e.key == 'spirits') {
        p.spirits[bladeId!] = (p.spirits[bladeId] ?? 0) - e.value;
      } else {
        p.wallet[e.key] = p.coins(e.key) - e.value;
      }
    }
  }

  String _costText(Cost c) => c.entries.map((e) => '${e.value} ${config.currencyName(e.key)}').join(' + ');

  // ── new player ───────────────────────────────────────────────────────────

  /// Starter blades (one per archetype where possible), a few ratchets and
  /// bits, the starting wallet and a team.
  ArenaProfile newProfile({
    required String playerId,
    required int seed,
    required List<PartSpec> blades,
    required List<PartSpec> ratchets,
    required List<PartSpec> bits,
  }) {
    final rng = ArenaRng(seed);
    final p = ArenaProfile(playerId: playerId, rngState: seed, wallet: Map.of(config.startingWallet));
    List<PartSpec> pickSpread(List<PartSpec> pool, int n) {
      final out = <PartSpec>[];
      for (final a in [Archetype.attack, Archetype.defense, Archetype.stamina, Archetype.balance]) {
        if (out.length >= n) break;
        final of = pool.where((x) => x.archetype == a && !out.contains(x)).toList();
        if (of.isNotEmpty) out.add(of[rng.nextInt(of.length)]);
      }
      final rest = pool.where((x) => !out.contains(x)).toList();
      while (out.length < n && rest.isNotEmpty) {
        out.add(rest.removeAt(rng.nextInt(rest.length)));
      }
      return out;
    }

    final starterBlades = pickSpread(blades.where((b) => rarityOf(b) == BladeRarity.common).toList(), config.starterBlades);
    if (starterBlades.length < config.starterBlades) {
      starterBlades.addAll(pickSpread(blades.where((b) => !starterBlades.contains(b)).toList(),
          config.starterBlades - starterBlades.length));
    }
    final starterRatchets = pickSpread(ratchets, config.starterRatchets);
    final starterBits = pickSpread(bits, config.starterBits);
    p.parts.addAll([...starterRatchets.map((r) => r.id), ...starterBits.map((b) => b.id)]);
    for (final b in starterBlades) {
      final fits = starterBits.where((x) => !PartSpec.conflict(b, x)).toList();
      final bit = fits.where((x) => x.archetype == b.archetype).firstOrNull ?? fits.firstOrNull;
      final builtIn = b.integratedRatchet || (bit?.integratedRatchet ?? false);
      p.roster[b.id] = OwnedBey(
        bladeId: b.id,
        ratchetId: builtIn || starterRatchets.isEmpty ? null : starterRatchets.first.id,
        bitId: bit?.id,
      );
    }
    p.team.addAll(starterBlades.map((b) => b.id).take(3));
    p.rngState = rng.state;
    return p;
  }

  // ── XP and levels ────────────────────────────────────────────────────────

  /// Player XP with level-up rewards and level unlocks of random blades.
  RuleResult addPlayerXp(ArenaProfile profile, int amount, {List<PartSpec> blades = const []}) {
    final p = profile.copy();
    final grants = <Grant>[];
    final curve = config.playerCurve;
    final before = curve.levelOf(p.xp);
    p.xp = curve.capXp(p.xp + math.max(0, amount));
    final after = curve.levelOf(p.xp);
    if (amount > 0) grants.add(XpGrant(amount));
    final rng = ArenaRng(p.rngState);
    for (var l = before + 1; l <= after; l++) {
      grants.add(LevelUpGrant(l, bracket: curve.bracketOf(l) != curve.bracketOf(l - 1) ? curve.bracketOf(l) : null));
      if (p.claimedLevels.add(l)) {
        final reward = curve.rewards[l];
        if (reward != null) {
          for (final e in reward.entries) {
            p.wallet[e.key] = p.coins(e.key) + e.value;
            grants.add(CurrencyGrant(e.key, e.value));
          }
        }
        if (config.unlockEveryLevels > 0 && l % config.unlockEveryLevels == 0) {
          final locked = blades.where((b) => !p.roster.containsKey(b.id)).toList();
          if (locked.isNotEmpty) {
            final pick = locked[rng.nextInt(locked.length)];
            p.roster[pick.id] = _owned(p, pick);
            grants.add(BladeUnlockedGrant(pick.id));
          }
        }
      }
    }
    p.rngState = rng.state;
    return RuleResult(p, grants: grants);
  }

  OwnedBey _owned(ArenaProfile p, PartSpec blade) => OwnedBey(bladeId: blade.id);

  void _addBeyXp(ArenaProfile p, String bladeId, int amount, List<Grant> grants) {
    final b = p.roster[bladeId];
    if (b == null || amount <= 0) return;
    final curve = config.beyCurve;
    final before = curve.levelOf(b.xp);
    b.xp = curve.capXp(b.xp + amount);
    final after = curve.levelOf(b.xp);
    grants.add(XpGrant(amount, bladeId: bladeId));
    for (var l = before + 1; l <= after; l++) {
      grants.add(LevelUpGrant(l, bladeId: bladeId));
    }
  }

  // ── battles ──────────────────────────────────────────────────────────────

  RuleResult applyBattle(ArenaProfile profile, BattleSummary s, {List<PartSpec> blades = const []}) {
    final r = config.rewards;
    final xp = (s.won ? r.winXp : r.lossXp) + r.koXp * s.knockOuts;
    final step = addPlayerXp(profile, xp, blades: blades);
    final p = step.profile;
    final grants = [...step.grants];
    final cash = s.won ? r.win : r.loss;
    for (final e in cash.entries) {
      p.wallet[e.key] = p.coins(e.key) + e.value;
      grants.add(CurrencyGrant(e.key, e.value));
    }
    if (s.won) {
      p.wins++;
    } else if (!s.draw) {
      p.losses++;
    }
    for (final id in s.fought.toSet()) {
      _addBeyXp(p, id, (xp * r.beyXpShare).round(), grants);
    }
    return RuleResult(p, grants: grants);
  }

  // ── shop ─────────────────────────────────────────────────────────────────

  List<ShopItem> shopItems(List<PartSpec> ratchets, List<PartSpec> bits) {
    final s = config.shop;
    ShopItem item(PartSpec part, List<Cost> base) {
      final f = s.archetypeFactor[part.archetype] ?? 1.0;
      final int unlock = 1 + _hash('shop:${part.id}') % math.max(1, s.maxUnlockLevel).toInt();
      return ShopItem(
        part: part,
        prices: [for (final c in base) {for (final e in c.entries) e.key: (e.value * f).round()}],
        unlockLevel: unlock,
      );
    }

    final items = [
      for (final r in ratchets) item(r, s.ratchet),
      for (final b in bits) item(b, s.bit),
    ];
    items.sort((a, b) => a.unlockLevel != b.unlockLevel
        ? a.unlockLevel.compareTo(b.unlockLevel)
        : a.part.name.compareTo(b.part.name));
    return items;
  }

  RuleResult buy(ArenaProfile profile, ShopItem item, int priceIndex) {
    if (profile.parts.contains(item.part.id)) return RuleResult(profile, error: 'You already have ${item.part.name}.');
    if (playerLevel(profile) < item.unlockLevel) {
      return RuleResult(profile, error: 'Unlocks at level ${item.unlockLevel}.');
    }
    if (priceIndex < 0 || priceIndex >= item.prices.length) return RuleResult(profile, error: 'Pick a price.');
    final cost = item.prices[priceIndex];
    if (!_canPay(profile, cost)) return RuleResult(profile, error: 'Not enough for ${_costText(cost)}.');
    final p = profile.copy();
    _pay(p, cost);
    p.parts.add(item.part.id);
    return RuleResult(p, grants: [PartGrant(item.part.id)]);
  }

  // ── summons ──────────────────────────────────────────────────────────────

  /// [count] is 1 or 10 (10 uses the banner's 10-pull price).
  RuleResult summon(ArenaProfile profile, BannerDef banner, int count, List<PartSpec> blades) {
    if (blades.isEmpty) return RuleResult(profile, error: 'No blades to summon.');
    final cost = count >= 10 && banner.cost10.isNotEmpty
        ? banner.cost10
        : {for (final e in banner.cost.entries) e.key: e.value * count};
    if (!_canPay(profile, cost)) return RuleResult(profile, error: 'Not enough for ${_costText(cost)}.');
    final p = profile.copy();
    _pay(p, cost);
    final rng = ArenaRng(p.rngState);
    final byRarity = <BladeRarity, List<PartSpec>>{};
    for (final b in blades) {
      byRarity.putIfAbsent(rarityOf(b), () => []).add(b);
    }
    final total = banner.weights.values.fold<int>(0, (a, b) => a + b);
    final grants = <Grant>[];
    for (var i = 0; i < count; i++) {
      final pity = (p.pity[banner.id] ?? 0) + 1;
      BladeRarity rarity;
      if (pity >= banner.pityEvery) {
        rarity = BladeRarity.epic;
      } else {
        var roll = rng.nextInt(math.max(1, total));
        rarity = BladeRarity.common;
        for (final r in BladeRarity.values) {
          final w = banner.weights[r] ?? 0;
          if (roll < w) {
            rarity = r;
            break;
          }
          roll -= w;
        }
      }
      final pool = byRarity[rarity] ?? blades;
      final blade = pool[rng.nextInt(pool.length)];
      final n = banner.spirits[rarity] ?? 1;
      p.spirits[blade.id] = (p.spirits[blade.id] ?? 0) + n;
      p.pity[banner.id] = rarity == BladeRarity.epic ? 0 : pity;
      grants.add(SpiritsGrant(blade.id, n, rarity));
    }
    p.rngState = rng.state;
    return RuleResult(p, grants: grants);
  }

  // ── spirit crafter ───────────────────────────────────────────────────────

  RuleResult unlockBlade(ArenaProfile profile, PartSpec blade) {
    if (profile.roster.containsKey(blade.id)) return RuleResult(profile, error: 'Already unlocked.');
    final need = config.unlockSpirits;
    if ((profile.spirits[blade.id] ?? 0) < need) {
      return RuleResult(profile, error: 'Needs $need spirits of ${blade.name}.');
    }
    final p = profile.copy();
    p.spirits[blade.id] = (p.spirits[blade.id] ?? 0) - need;
    p.roster[blade.id] = _owned(p, blade);
    return RuleResult(p, grants: [BladeUnlockedGrant(blade.id)]);
  }

  Cost? nextMasteryCost(OwnedBey b) =>
      b.mastery >= config.maxMastery ? null : config.masteryCosts[b.mastery];

  RuleResult raiseMastery(ArenaProfile profile, String bladeId) {
    final b = profile.roster[bladeId];
    if (b == null) return RuleResult(profile, error: 'Unlock this bey first.');
    final cost = nextMasteryCost(b);
    if (cost == null) return RuleResult(profile, error: 'Mastery is maxed.');
    if (!_canPay(profile, cost, bladeId: bladeId)) return RuleResult(profile, error: 'Needs ${_costText(cost)}.');
    final p = profile.copy();
    _pay(p, cost, bladeId: bladeId);
    final o = p.roster[bladeId]!;
    o.mastery++;
    return RuleResult(p, grants: [MasteryGrant(bladeId, o.mastery)]);
  }

  /// Turns spirits into bey XP.
  RuleResult feedSpirits(ArenaProfile profile, String bladeId, int count) {
    final b = profile.roster[bladeId];
    if (b == null) return RuleResult(profile, error: 'Unlock this bey first.');
    if (count <= 0 || (profile.spirits[bladeId] ?? 0) < count) return RuleResult(profile, error: 'Not enough spirits.');
    if (b.xp >= config.beyCurve.maxXp) return RuleResult(profile, error: 'This bey is at its top level.');
    final p = profile.copy();
    p.spirits[bladeId] = (p.spirits[bladeId] ?? 0) - count;
    final grants = <Grant>[];
    _addBeyXp(p, bladeId, count * config.spiritXp, grants);
    return RuleResult(p, grants: grants);
  }

  // ── skill tree ───────────────────────────────────────────────────────────

  /// Why [node] can't be unlocked yet (null when it can, payment aside).
  String? nodeBlocker(ArenaProfile p, OwnedBey b, SkillTree tree, SkillNode node) {
    if (b.nodes.contains(node.id)) return 'Unlocked';
    for (final r in node.requires) {
      if (!b.nodes.contains(r)) return 'Needs ${tree.node(r)?.name ?? r}';
    }
    if (b.mastery < node.minMastery) return 'Needs mastery ${node.minMastery}';
    if (beyLevel(b) < node.minLevel) return 'Needs bey level ${node.minLevel}';
    return null;
  }

  RuleResult unlockNode(ArenaProfile profile, PartSpec blade, String nodeId, int costIndex) {
    final b = profile.roster[blade.id];
    if (b == null) return RuleResult(profile, error: 'Unlock this bey first.');
    final tree = trees.treeFor(blade);
    final node = tree.node(nodeId);
    if (node == null) return RuleResult(profile, error: 'Unknown skill.');
    final block = nodeBlocker(profile, b, tree, node);
    if (block != null) return RuleResult(profile, error: block);
    final cost = node.costs.isEmpty ? const <String, int>{} : node.costs[costIndex.clamp(0, node.costs.length - 1)];
    if (!_canPay(profile, cost, bladeId: blade.id)) return RuleResult(profile, error: 'Needs ${_costText(cost)}.');
    final p = profile.copy();
    _pay(p, cost, bladeId: blade.id);
    p.roster[blade.id]!.nodes.add(nodeId);
    return RuleResult(p, grants: [NodeGrant(blade.id, nodeId)]);
  }

  // ── equipment and team ───────────────────────────────────────────────────

  /// [parts] (all part specs by id) enables the ratchet checks:
  /// - a bey is blade + ratchet + bit, unless the blade or the bit has the
  ///   ratchet built in;
  /// - a built-in blade never keeps a ratchet;
  /// - a built-in bit sets the ratchet aside (kept, not used), so it comes
  ///   back when a normal bit goes on again;
  /// - a normal bey can't drop its ratchet, and one that has none gets the
  ///   first ratchet the player owns.
  RuleResult equip(ArenaProfile profile, String bladeId,
      {String? ratchetId,
      bool clearRatchet = false,
      String? bitId,
      Map<PartKind, int>? modes,
      Map<String, PartSpec> parts = const {}}) {
    if (!profile.roster.containsKey(bladeId)) return RuleResult(profile, error: 'Unlock this bey first.');
    if (ratchetId != null && !profile.parts.contains(ratchetId)) return RuleResult(profile, error: 'You don\'t own that ratchet.');
    if (bitId != null && !profile.parts.contains(bitId)) return RuleResult(profile, error: 'You don\'t own that bit.');
    final blade = parts[bladeId];
    final newBit = parts[bitId ?? profile.roster[bladeId]!.bitId ?? ''];
    if (bitId != null && PartSpec.conflict(blade, newBit)) {
      return RuleResult(profile, error: 'Both parts have a built-in ratchet.');
    }
    final carrier = PartSpec.carrier(blade, newBit);
    if (ratchetId != null && carrier != null) {
      return RuleResult(profile, error: 'The ratchet is built into ${carrier.name}.');
    }
    // Specs known and no built-in ratchet: the bey needs one.
    final needsRatchet = blade != null && newBit != null && carrier == null;
    if (clearRatchet && needsRatchet) return RuleResult(profile, error: 'This bey needs a ratchet.');
    final p = profile.copy();
    final b = p.roster[bladeId]!;
    if (clearRatchet || (blade?.integratedRatchet ?? false)) b.ratchetId = null;
    if (ratchetId != null) b.ratchetId = ratchetId;
    if (bitId != null) b.bitId = bitId;
    if (needsRatchet && (b.ratchetId == null || !p.parts.contains(b.ratchetId))) {
      b.ratchetId = p.parts.where((id) => parts[id]?.kind == PartKind.ratchet).firstOrNull;
    }
    if (modes != null) {
      b.modes
        ..clear()
        ..addAll(modes);
    }
    return RuleResult(p);
  }

  /// True when the bey's blade and bit need a separate ratchet and it has
  /// none (or one that isn't in the catalog any more).
  bool missingRatchet(OwnedBey o, Map<String, PartSpec> parts) {
    final blade = parts[o.bladeId];
    final bit = o.bitId == null ? null : parts[o.bitId!];
    if (blade == null || bit == null || PartSpec.carrier(blade, bit) != null) return false;
    return o.ratchetId == null || parts[o.ratchetId!]?.kind != PartKind.ratchet;
  }

  RuleResult setTeam(ArenaProfile profile, List<String> bladeIds) {
    final ids = bladeIds.where(profile.roster.containsKey).toSet().take(3).toList();
    final p = profile.copy();
    p.team
      ..clear()
      ..addAll(ids);
    return RuleResult(p);
  }

  // ── building beys for battle ─────────────────────────────────────────────

  /// The owned bey as an engine build. Null when its blade or bit is
  /// missing, or it takes a ratchet and has none ([missingRatchet]).
  BeyBuild? buildOwned(OwnedBey o, Map<String, PartSpec> parts) {
    if (missingRatchet(o, parts)) return null;
    final blade = parts[o.bladeId];
    final bit = o.bitId == null ? null : parts[o.bitId!];
    if (blade == null || bit == null || PartSpec.conflict(blade, bit)) return null;
    final builtIn = PartSpec.carrier(blade, bit) != null;
    final tree = trees.treeFor(blade);
    final extra = <KeywordSpec>[
      for (final id in o.nodes)
        if (tree.node(id) case final n?) n.keyword,
    ];
    return BeyBuild(
      id: 'owned:${o.bladeId}',
      blade: blade,
      ratchet: builtIn || o.ratchetId == null ? null : parts[o.ratchetId!],
      bit: bit,
      modes: Map.of(o.modes),
      level: beyLevel(o),
      mastery: o.mastery,
      extraKeywords: extra,
    );
  }
}
