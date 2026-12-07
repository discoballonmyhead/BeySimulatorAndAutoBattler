import 'dart:math' as math;

import '../config/arena_config.dart';
import '../mechanics/keyword_spec.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stats/stat_sheet.dart';

/// Turns a [BeyBuild] into base stats and keyword specs. Missing part data
/// comes from [ArenaConfig.defaults]. Dual-mode stats use the chosen mode;
/// dynamic stats start at their first value and get a `dynamic_stat`
/// keyword.
class ResolvedBey {
  const ResolvedBey(this.build, this.base, this.keywords, this.filledIn);

  final BeyBuild build;
  final Map<StatId, double> base;
  final List<KeywordSpec> keywords;

  /// "part:stat" entries that came from config defaults (for debug views).
  final List<String> filledIn;
}

class BeyResolver {
  const BeyResolver(this.config);

  final ArenaConfig config;

  double _norm(double v) => v / config.combat.statRef;

  ResolvedBey resolve(BeyBuild b) {
    final filled = <String>[];
    final totals = {for (final s in PartStat.values) s: 0.0};
    final keywords = <KeywordSpec>[];

    for (final part in b.parts) {
      final arch = part.archetype;
      for (final s in PartStat.values) {
        final v = part.stat(s);
        double value;
        if (!v.isKnown) {
          value = config.defaults.stat(part.kind, arch, s);
          filled.add('${part.kind.name}:${s.name}');
        } else {
          switch (v.mode) {
            case StatPairMode.single:
              value = v.first!;
            case StatPairMode.dynamic:
              value = v.first!;
              final already = part.keywords.any((k) =>
                  k.id == 'dynamic_stat' && k.str('stat', '') == s.name);
              if (!already && v.second != null) {
                keywords.add(KeywordSpec('dynamic_stat', {
                  'stat': s.name,
                  'from': v.first,
                  'to': v.second,
                  'at': 0.75,
                  'part': part.id,
                }));
              }
            case StatPairMode.dualMode:
              final mode = b.modeOf(part.kind);
              value = (mode == 0 ? v.first : (v.second ?? v.first))!;
          }
        }
        if (s == PartStat.height) continue;
        totals[s] = totals[s]! + value;
      }
      for (final k in part.keywords) {
        if (k.id == 'dual_mode') {
          keywords.add(k.withParams({'mode': b.modeOf(part.kind), 'part': part.id}));
        } else {
          keywords.add(k);
        }
      }
      if (part.hasDualMode && !part.keywords.any((k) => k.id == 'dual_mode')) {
        keywords.add(KeywordSpec('dual_mode', {
          'mode': b.modeOf(part.kind),
          'part': part.id,
          if (part.modeLabels.isNotEmpty) 'labels': part.modeLabels,
        }));
      }
    }

    // A bey that takes a ratchet but has none (old save, empty catalog)
    // still battles as blade + ratchet + bit: the default ratchet fills in.
    if (b.missingRatchet) {
      for (final s in PartStat.values) {
        if (s == PartStat.height) continue;
        totals[s] = totals[s]! + config.defaults.stat(PartKind.ratchet, Archetype.unknown, s);
        filled.add('ratchet:${s.name}');
      }
    }

    // Height: the ratchet's height when known, else the parts' height stats
    // (the carrier's, for a built-in ratchet), else the default ratchet
    // height.
    final r = b.ratchet;
    double height;
    if (r?.heightMm != null) {
      height = r!.heightMm!;
    } else {
      final known = b.parts
          .map((p) => p.stat(PartStat.height))
          .where((v) => v.isKnown)
          .map((v) => v.first!)
          .fold<double>(0, (a, v) => a + v);
      height = known > 0
          ? known
          : config.defaults.stat(PartKind.ratchet, r?.archetype ?? Archetype.unknown, PartStat.height);
    }

    var mass = 0.0;
    for (final p in b.parts) {
      if (p.massGrams == null || p.massGrams! <= 0) {
        filled.add('${p.kind.name}:mass');
        mass += config.defaults.mass(p.kind);
      } else {
        mass += p.massGrams!;
      }
    }
    // No ratchet part: a built-in ratchet weighs in with its carrier (blade
    // or bit), so add the default ratchet mass only when the carrier's own
    // mass is unknown. A missing ratchet always gets the default.
    final carrier = b.ratchetCarrier;
    if (b.ratchet == null &&
        (carrier == null || carrier.massGrams == null || carrier.massGrams! <= 0)) {
      mass += config.defaults.mass(PartKind.ratchet);
      if (carrier == null) filled.add('ratchet:mass');
    }

    final c = config.combat;
    final lvl = math.max(0, b.level - 1);
    final statLevel = 1 + c.levelStatPerLevel * lvl + 0.01 * b.mastery;
    final hpLevel = 1 + c.levelHpPerLevel * lvl + 0.01 * b.mastery;
    double bonus(StatId id) => 1 + (b.statBonus[id] ?? 0);

    final atk = totals[PartStat.attack]! * statLevel * bonus(StatId.attack);
    final def = totals[PartStat.defense]! * statLevel * bonus(StatId.defense);
    final sta = totals[PartStat.stamina]! * statLevel * bonus(StatId.stamina);
    final bur = totals[PartStat.burstRes]! * statLevel * bonus(StatId.burstRes);
    final dash = totals[PartStat.dash]! * bonus(StatId.dash);

    final maxHp = c.hpBase *
        (1 + c.hpPerDefense * _norm(def) + c.hpPerBurstRes * _norm(bur)) *
        hpLevel *
        bonus(StatId.maxHp);
    final maxSpin = c.spinBase * (1 + c.spinPerStamina * _norm(sta)) * bonus(StatId.maxSpin);

    keywords.addAll(b.extraKeywords);

    return ResolvedBey(
      b,
      {
        StatId.maxHp: maxHp,
        StatId.attack: atk,
        StatId.defense: def,
        StatId.stamina: sta,
        StatId.burstRes: bur,
        StatId.dash: dash,
        StatId.height: height,
        StatId.massGrams: mass,
        StatId.radiusMm: config.physics.beyRadiusMm,
        StatId.maxSpin: maxSpin,
      },
      keywords,
      filled,
    );
  }
}
