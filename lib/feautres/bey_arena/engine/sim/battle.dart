import 'dart:math' as math;

import '../config/arena_config.dart';
import '../core/rng.dart';
import '../core/vec2.dart';
import '../mechanics/builtin_keywords.dart';
import '../mechanics/keyword.dart';
import '../mechanics/keyword_spec.dart';
import '../mechanics/status.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stadium/stadium.dart';
import '../stats/stat_sheet.dart';
import 'events.dart';
import 'resolver.dart';
import 'unit.dart';

// =============================================================================
// ONE ROUND
// Fixed-step simulation of the active beys until one side has nobody left.
// Pure Dart; renderers read [units] and drain [takeEvents] every frame.
// =============================================================================

/// What to launch for one side in a round.
class RoundEntry {
  const RoundEntry({required this.build, required this.slot, this.hp, this.spin});
  final BeyBuild build;
  final int slot;

  /// Carried HP from an earlier round (null = full).
  final double? hp;

  /// Carried spin when relaunches don't restore it (null = full).
  final double? spin;
}

class ArenaBattle implements BattleContext {
  ArenaBattle({
    required this.config,
    required this.stadium,
    required List<RoundEntry> sideA,
    required List<RoundEntry> sideB,
    required int seed,
    this.round = 1,
    Set<int> aiSides = const {1},
  })  : rng = ArenaRng(seed),
        _ai = Set.of(aiSides) {
    registerBuiltinKeywords();
    final resolver = BeyResolver(config);
    final spawns = stadium.spawns;
    var n = 0;
    for (final (side, entries) in [(0, sideA), (1, sideB)]) {
      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        final r = resolver.resolve(e.build);
        final spawn = spawns[(side + 2 * i) % spawns.length];
        final u = _makeUnit(r, side, e.slot, spawn, e.hp);
        if (e.spin != null) u.spin = e.spin!.clamp(1.0, u.spin);
        n++;
        _units.add(u);
        for (final k in r.keywords) {
          _attach(u, k);
        }
      }
    }
    for (final u in _units) {
      _launch(u);
    }
    _refreshStats();
    for (final u in _units.toList()) {
      for (final k in u.keywords.toList()) {
        k.onRoundStart(this);
      }
    }
    emit(RoundStarted(0, round, List.unmodifiable(_units)));
    assert(n == _units.length);
  }

  @override
  final ArenaConfig config;
  @override
  final StadiumSpec stadium;
  @override
  final ArenaRng rng;
  final int round;
  final Set<int> _ai;

  final List<BeyUnit> _units = [];
  final List<ArenaEvent> _events = [];
  int _nextUid = 1;
  double _time = 0;
  bool _over = false;
  int? _winner;
  final Set<int> _dashRequests = {};
  final Map<int, double> _lastPairHit = {};

  @override
  double get time => _time;
  bool get isOver => _over;

  /// Winning side when over; null = double knock-out.
  int? get winnerSide => _winner;

  @override
  Iterable<BeyUnit> get units => _units;

  Iterable<BeyUnit> get alive => _units.where((u) => u.alive);

  /// Events since the last call.
  List<ArenaEvent> takeEvents() {
    final out = List<ArenaEvent>.of(_events);
    _events.clear();
    return out;
  }

  /// Player input: use the X-Dash for [side] at the next step.
  void requestDash(int side) => _dashRequests.add(side);

  /// X-Dash meter for the side's first living unit (0..1).
  double dashChargeOf(int side) {
    for (final u in alive) {
      if (u.side == side) return u.dashCharge;
    }
    return 0;
  }

  // ── setup ────────────────────────────────────────────────────────────────

  BeyUnit _makeUnit(ResolvedBey r, int side, int slot, Vec2 spawn, double? hp,
      {String? label, int? rootUid, Map<StatId, double> mult = const {}}) {
    final base = Map<StatId, double>.of(r.base);
    mult.forEach((k, v) => base[k] = (base[k] ?? 0) * v);
    final stats = StatSheet(base);
    final b = r.build;
    final u = BeyUnit(
      uid: _nextUid++,
      side: side,
      slot: slot,
      build: b,
      stats: stats,
      movement: b.bit.archetype,
      spinDir: b.spin == SpinDir.unknown ? SpinDir.right : b.spin,
      hp: math.min(hp ?? stats[StatId.maxHp], stats[StatId.maxHp]),
      spin: stats[StatId.maxSpin],
      pos: spawn,
      label: label,
      rootUid: rootUid,
    );
    return u;
  }

  void _launch(BeyUnit u) {
    final toCentre = (-u.pos).normalized;
    final aim = toCentre.rotate(rng.range(-0.6, 0.6));
    u.vel = aim * config.physics.launchSpeed * rng.range(0.8, 1.1);
    u.driveAngle = u.vel.angle;
    u.launchSpin = u.spin;
  }

  KeywordInstance? _attach(BeyUnit u, KeywordSpec spec) {
    final k = KeywordRegistry.instance.create(spec);
    if (k == null) return null;
    k.unit = u;
    u.keywords.add(k);
    k.onAttach(this);
    return k;
  }

  @override
  KeywordInstance? attachKeyword(BeyUnit unit, KeywordSpec spec) => _attach(unit, spec);

  // ── context API ──────────────────────────────────────────────────────────

  @override
  void emit(ArenaEvent e) => _events.add(e);

  @override
  Iterable<BeyUnit> opponentsOf(BeyUnit u) =>
      _units.where((o) => o.alive && o.side != u.side);

  @override
  BeyUnit? nearestOpponent(BeyUnit u) {
    BeyUnit? best;
    var d = double.infinity;
    for (final o in opponentsOf(u)) {
      final dd = (o.pos - u.pos).length2;
      if (dd < d) {
        d = dd;
        best = o;
      }
    }
    return best;
  }

  @override
  void applyStatus(BeyUnit target, String statusId, double seconds,
      {BeyUnit? source, int stacks = 1}) {
    final def = StatusRegistry.instance[statusId];
    if (def == null || !target.alive || seconds <= 0) return;
    final existing = target.statuses.where((s) => s.def.id == statusId).firstOrNull;
    if (existing == null) {
      target.statuses.add(StatusInstance(def, seconds,
          stacks: stacks.clamp(1, def.maxStacks), sourceUid: source?.uid));
    } else {
      switch (def.stackMode) {
        case StackMode.refresh:
          existing.remaining = seconds;
        case StackMode.stack:
          existing.stacks = (existing.stacks + stacks).clamp(1, def.maxStacks);
          existing.remaining = seconds;
        case StackMode.longest:
          existing.remaining = math.max(existing.remaining, seconds);
      }
    }
    emit(StatusApplied(_time, target, statusId, seconds));
  }

  @override
  void dealDamage(BeyUnit target, double amount,
      {BeyUnit? source, bool pierce = false, String? cause}) {
    if (!target.alive || amount <= 0) return;
    final guard = pierce ? 0.0 : _guard(target);
    target.hp -= amount * (1 - guard) * target.stats[StatId.damageTaken];
    if (target.hp <= 0) _knockOut(target, KoReason.burst, by: source);
  }

  @override
  List<BeyUnit> split(BeyUnit unit, List<SplitChild> children) {
    if (!unit.alive) return const [];
    final resolved = ResolvedBey(unit.build, {
      for (final id in StatId.values) id: unit.stats.base(id),
    }, const [], const []);
    final side = unit.vel.length > 1 ? unit.vel.normalized.perp : const Vec2(0, 1);
    final out = <BeyUnit>[];
    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final offset = side * (unit.radius * (i == 0 ? 1.1 : -1.1));
      final child = _makeUnit(resolved, unit.side, unit.slot, unit.pos + offset,
          null,
          label: '${unit.name} ${c.label ?? (i + 1)}',
          rootUid: unit.rootUid,
          mult: c.multipliers);
      child.hp = math.max(1, unit.hp * c.hpShare);
      child.spin = math.min(unit.spin, child.stats[StatId.maxSpin]);
      child.launchSpin = unit.launchSpin;
      child.vel = unit.vel + offset.normalized * 350;
      child.driveAngle = unit.driveAngle + (i == 0 ? 0.6 : -0.6);
      child.dashCharge = unit.dashCharge;
      for (final k in unit.keywords) {
        if (k.inheritOnSplit) _attach(child, k.spec);
      }
      for (final s in unit.statuses) {
        child.statuses.add(StatusInstance(s.def, s.remaining, stacks: s.stacks, sourceUid: s.sourceUid));
      }
      out.add(child);
    }
    unit.alive = false;
    unit.replaced = true;
    _units.addAll(out);
    for (final c in out) {
      c.stats.beginTick();
      c.stats.recompute();
    }
    emit(UnitSplit(_time, unit, out));
    return out;
  }

  // ── step ─────────────────────────────────────────────────────────────────

  /// Advances one fixed step. Returns true while the round goes on.
  bool step() {
    if (_over) return false;
    final dt = config.physics.dt;
    _time += dt;

    _refreshStats();
    for (final u in _units.toList()) {
      if (!u.alive) continue;
      for (final k in u.keywords.toList()) {
        k.onTick(this, dt);
      }
      _tickStatuses(u, dt);
    }
    _handleDashInputs();
    for (final u in _units) {
      if (u.alive) _move(u, dt);
    }
    _collide();
    for (final u in _units) {
      if (u.alive) _boundary(u);
    }
    _checkTime();
    _checkEnd();
    return !_over;
  }

  /// Runs to the end (for tests and servers). Returns the winning side.
  int? runToEnd({int maxSteps = 1 << 20}) {
    var n = 0;
    while (step() && n++ < maxSteps) {}
    return _winner;
  }

  void _refreshStats() {
    for (final u in _units) {
      if (!u.alive) continue;
      u.stats.beginTick();
      for (final k in u.keywords) {
        k.modifyStats(u.stats, this);
      }
      for (final s in u.statuses) {
        s.def.modify?.call(u.stats, s.stacks);
      }
      u.stats.recompute();
      if (u.hp > u.maxHp) u.hp = u.maxHp;
    }
  }

  void _tickStatuses(BeyUnit u, double dt) {
    for (final s in u.statuses) {
      s.remaining -= dt;
      if (s.def.regenPerSecPerStack > 0) {
        u.hp = math.min(u.maxHp, u.hp + s.def.regenPerSecPerStack * s.stacks * dt);
      }
    }
    u.statuses.removeWhere((s) => s.remaining <= 0);
    final regen = u.stats[StatId.regenPerSec];
    if (regen > 0) u.hp = math.min(u.maxHp, u.hp + regen * dt);
  }

  void _handleDashInputs() {
    // AI sides dash when charged, now and then.
    for (final side in _ai) {
      final u = alive.where((x) => x.side == side).firstOrNull;
      if (u != null && u.dashCharge >= 1 && rng.chance(0.015)) _dashRequests.add(side);
    }
    for (final side in _dashRequests) {
      for (final u in alive.where((x) => x.side == side)) {
        if (u.dashCharge < 1 || !u.canDash) continue;
        u.dashCharge = 0;
        u.dashSeek = config.xtreme.dashSeekTime;
        emit(XDashUsed(_time, u));
      }
    }
    _dashRequests.clear();
  }

  double _norm(double v) => v / config.combat.statRef;

  double _guard(BeyUnit u) {
    final g = config.combat.guardMax *
            (_norm(u.stats[StatId.defense]).clamp(0.0, 1.5) / 1.5) *
            (0.5 + 0.5 * u.spinShare) +
        u.stats[StatId.guard];
    return g.clamp(0.0, 0.85);
  }

  double _ratio(double a, double d) {
    final c = config.combat;
    final r = math.pow((a + 1) / (d + 1), c.ratioExponent).toDouble();
    return r.clamp(c.ratioMin, c.ratioMax);
  }

  void _move(BeyUnit u, double dt) {
    final p = config.physics;
    final c = config.combat;
    final x = config.xtreme;

    // Spin drain (faster in sudden death).
    final sd = _time > config.match.suddenDeathAfter
        ? 1 + (_time - config.match.suddenDeathAfter) * config.match.suddenDeathDrainPerSec
        : 1.0;
    final relief = 1 - c.spinDrainStaminaRelief * (_norm(u.stats[StatId.stamina]).clamp(0.0, 1.5) / 1.5);
    final drain = c.spinDrainBase *
        (c.spinDrainByArchetype[u.movement] ?? 1) *
        relief *
        u.stats[StatId.spinDrain] *
        sd;
    u.spin -= drain * dt;
    if (u.spin <= 0) {
      u.spin = 0;
      _knockOut(u, KoReason.spin);
      return;
    }

    // X-Dash meter.
    u.dashCharge = math.min(1, u.dashCharge + x.dashChargePerSec * u.stats[StatId.dashCharge] * dt);

    var a = stadium.slopeAccel(u.pos, p.bowlPull);

    // Self-propulsion from the bit: a heading that curls with the spin.
    final dashNorm = u.stats[StatId.dash] / p.dashRef;
    if (u.canDrive) {
      u.driveAngle += p.driveCurl * u.spinDir.sign * dt * (0.5 + dashNorm);
      final drive = p.driveBase * dashNorm * math.sqrt(u.spinShare) * u.stats[StatId.drive];
      var heading = Vec2.polar(1, u.driveAngle);
      final seek = p.seek[u.movement] ?? 0;
      final target = nearestOpponent(u);
      if (seek != 0 && target != null) {
        heading = (heading + (target.pos - u.pos).normalized * seek).normalized;
      }
      a = a + heading * math.max(drive, 0.35 * p.driveBase * seek.clamp(0.0, 1.0) * math.sqrt(u.spinShare));
    }

    // Wobble at low spin.
    if (u.spinShare < p.wobbleBelow) {
      final k = (1 - u.spinShare / p.wobbleBelow) * p.wobbleAccel;
      a = a + Vec2.polar(k, rng.range(0, 2 * math.pi));
    }

    // Dash: steer to the Xtreme line.
    if (u.dashSeek > 0) {
      u.dashSeek -= dt;
      final target = stadium.nearestXtreme(u.pos) ??
          u.pos.normalized * (stadium.radiusMm * 0.9);
      final want = (target - u.pos).normalized * x.dashSpeed;
      u.vel = u.vel + (want - u.vel) * math.min(1, 8 * dt);
    }

    // Tip friction and air drag.
    final speed = u.vel.length;
    if (speed > 0) {
      final mu = (p.friction[u.movement] ?? 200) * u.stats[StatId.friction];
      final fr = math.min(speed / dt, mu);
      a = a - u.vel / speed * fr;
      a = a - u.vel * (p.airDrag * speed);
    }

    u.vel = (u.vel + a * dt).clampLength(p.maxSpeed);

    // Xtreme dash keeps it riding the rail.
    final inX = stadium.inXtreme(u.pos, margin: u.radius);
    if (u.xtremeTime > 0) {
      u.xtremeTime -= dt;
      final t = stadium.railTangent(u.pos, u.xtremeSign);
      final inward = -u.pos.normalized * 120;
      u.vel = t * x.boostSpeed + inward;
      if (!inX && u.dashSeek <= 0) u.xtremeTime = math.min(u.xtremeTime, 0.15);
      if (u.xtremeTime <= 0) {
        // The rail lets go toward the middle.
        final inwardDir = (-u.pos).normalized;
        final along = t;
        final dir = (along * math.cos(x.releaseAngle) + inwardDir * math.sin(x.releaseAngle)).normalized;
        u.vel = dir * (x.boostSpeed * x.releaseSpeed);
      }
    } else if (inX && !u.wasInXtreme) {
      _tryGrab(u);
    }
    u.wasInXtreme = inX;

    u.pos = u.pos + u.vel * dt;
    u.angle += u.spinDir.sign * (8 + 40 * u.spinShare) * dt;
  }

  void _tryGrab(BeyUnit u) {
    final x = config.xtreme;
    final t = stadium.railTangent(u.pos, 1);
    final along = u.vel.dot(t);
    final fromDash = u.dashSeek > 0;
    final chance = x.grabBase +
        x.grabPerDash * (u.stats[StatId.dash] / config.physics.dashRef).clamp(0.0, 1.5) +
        u.stats[StatId.xtremeGrab];
    if (fromDash || (along.abs() >= x.minSpeed && rng.chance(chance))) {
      u.xtremeTime = x.maxDuration;
      u.xtremeSign = along >= 0 ? 1 : -1;
      u.dashSeek = 0;
      emit(XtremeGrab(_time, u, fromDash: fromDash));
    }
  }

  void _boundary(BeyUnit u) {
    // Walls.
    for (final w in stadium.walls) {
      final c = w.closest(u.pos);
      final d = u.pos - c;
      final dist = d.length;
      if (dist >= u.radius || dist < 1e-9) continue;
      // Only push back when the bey is on the platform side.
      final n = stadium.onPlatform(u.pos) ? d / dist : -(d / dist);
      u.pos = c + n * u.radius;
      final vn = u.vel.dot(n);
      if (vn < 0) {
        u.vel = u.vel - n * ((1 + config.physics.wallRestitution) * vn);
        if (-vn > 600) emit(WallHit(_time, u, -vn));
      }
    }
    if (stadium.onPlatform(u.pos)) {
      u.pocketRolled = false;
      return;
    }
    final pocket = stadium.pocketAt(u.pos);
    final outward = u.vel.dot(u.pos.normalized);
    if (pocket == null || u.xtremeTime > 0 || outward < config.xtreme.pocketMinSpeed && !u.pocketRolled) {
      // Slipped past the edge without a pocket: put it back.
      final edge = stadium.platform.closestOnOutline(u.pos);
      final inward = (-edge).normalized;
      u.pos = edge + inward * (u.radius * 0.5);
      u.vel = u.vel - inward * (1.5 * u.vel.dot(inward));
      return;
    }
    if (!u.pocketRolled) {
      u.pocketRolled = true;
      final x = config.xtreme;
      final chance = x.reentryBase +
          x.reentryPerBurstRes * _norm(u.stats[StatId.burstRes]).clamp(0.0, 1.0);
      if (u.xtremeTime <= 0 && rng.chance(chance)) {
        final edge = stadium.platform.closestOnOutline(u.pos);
        final inward = (-edge).normalized;
        u.pos = edge + inward * (u.radius * 1.2);
        u.vel = inward * (u.vel.length * 0.4);
        emit(PocketSaved(_time, u));
        return;
      }
    }
    _knockOut(u, pocket.kind == PocketKind.xtreme ? KoReason.xtreme : KoReason.over);
  }

  void _collide() {
    final list = _units.where((u) => u.alive).toList();
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        final a = list[i], b = list[j];
        if (!a.alive || !b.alive) continue;
        final d = b.pos - a.pos;
        final dist = d.length;
        final minD = a.radius + b.radius;
        if (dist >= minD || dist < 1e-9) continue;
        final n = d / dist;
        final ma = a.massKg, mb = b.massKg;
        final overlap = minD - dist;
        a.pos = a.pos - n * (overlap * mb / (ma + mb));
        b.pos = b.pos + n * (overlap * ma / (ma + mb));
        final vn = (a.vel - b.vel).dot(n); // mm/s, > 0 when closing
        if (vn <= 0) continue;
        final e = config.physics.beyRestitution;
        final j0 = (1 + e) * (vn / 1000) / (1 / ma + 1 / mb); // N·s
        a.vel = a.vel - n * (j0 / ma * 1000);
        b.vel = b.vel + n * (j0 / mb * 1000);
        if (a.side == b.side) continue; // split halves just bounce
        if (j0 < config.combat.minImpulse) continue;
        final key = a.uid < b.uid ? a.uid * 65536 + b.uid : b.uid * 65536 + a.uid;
        final last = _lastPairHit[key];
        if (last != null && _time - last < config.combat.pairHitCooldown) continue;
        _lastPairHit[key] = _time;
        final sa = a.vel.dot(n) + j0 / ma * 1000; // speed toward b before
        final sb = -(b.vel.dot(n) - j0 / mb * 1000);
        final attacker = sa >= sb ? a : b;
        final defender = identical(attacker, a) ? b : a;
        _hit(attacker, defender, j0);
      }
    }
  }

  void _hit(BeyUnit att, BeyUnit def, double impulse) {
    final c = config.combat;
    final x = config.xtreme;
    final xtreme = att.xtremeTime > 0;
    final opposite = att.spinDir != def.spinDir;
    var dmg = impulse *
        c.damagePerImpulse *
        _ratio(att.stats[StatId.attack], def.stats[StatId.defense]) *
        (xtreme ? x.hitMultiplier : 1) *
        (opposite ? c.counterSpinDamage : 1) *
        att.stats[StatId.damageDealt] *
        def.stats[StatId.damageTaken];
    final recoil = impulse *
        c.damagePerImpulse *
        c.recoilShare *
        _ratio(def.stats[StatId.defense], att.stats[StatId.defense]) *
        att.stats[StatId.damageTaken];
    final spinLoss = impulse *
        c.spinPerImpulse *
        _ratio(att.stats[StatId.attack], def.stats[StatId.stamina]) *
        (opposite ? 1 : c.sameSpinDrain);
    final h = HitContext(
      attacker: att,
      defender: def,
      impulse: impulse,
      damage: dmg,
      recoil: recoil,
      defenderSpinLoss: spinLoss,
      attackerSpinLoss: spinLoss * 0.4,
      xtreme: xtreme,
    );
    for (final k in [...att.keywords, ...def.keywords]) {
      k.onBeforeHit(h, this);
    }
    dmg = h.damage * (h.pierce ? 1 : 1 - _guard(def));
    final rec = h.recoil * (1 - _guard(att));
    def.hp -= dmg;
    att.hp -= rec;
    def.spin = math.max(0, def.spin - h.defenderSpinLoss);
    att.spin = math.max(0, att.spin - h.attackerSpinLoss);
    def.dashCharge = math.min(1, def.dashCharge + x.dashChargePerHit);
    att.dashCharge = math.min(1, att.dashCharge + x.dashChargePerHit * 0.5);
    emit(HitEvent(_time, att, def,
        damage: dmg, recoil: rec, impulse: impulse, pierce: h.pierce, xtreme: xtreme));
    h.applyToDefender.forEach((id, s) => applyStatus(def, id, s, source: att));
    for (final k in [...att.keywords, ...def.keywords]) {
      k.onAfterHit(h, this);
    }
    _burstCheck(def, impulse, h, att);
    if (att.alive && att.hp <= 0) _knockOut(att, KoReason.burst, by: def);
  }

  /// The burst threshold for [u] (HP share below which burst rolls start).
  double burstThreshold(BeyUnit u, [double delta = 0]) {
    final b = config.burst;
    final dn = _norm(u.stats[StatId.defense]);
    final t = ((dn - b.defenseForMinFrom) / (b.defenseForMinTo - b.defenseForMinFrom)).clamp(0.0, 1.0);
    final base = b.threshold - t * (b.threshold - b.minThreshold);
    return (base + u.stats[StatId.burstThreshold] + delta).clamp(0.05, b.maxThreshold);
  }

  void _burstCheck(BeyUnit def, double impulse, HitContext h, BeyUnit att) {
    if (!def.alive) return;
    if (def.hp <= 0) {
      _knockOut(def, KoReason.burst, by: att);
      return;
    }
    final b = config.burst;
    final thr = burstThreshold(def, h.burstThresholdDelta);
    final share = def.hpShare;
    if (share >= thr) return;
    final depth = math.pow((thr - share) / thr, b.curve).toDouble();
    final strength = (impulse / b.refImpulse).clamp(0.0, 1.5);
    final res = 1 - b.resistanceWeight * _norm(def.stats[StatId.burstRes]).clamp(0.0, 1.0);
    final chance = b.maxChance * depth * strength * res * def.stats[StatId.burstChance] * h.burstChanceMultiplier;
    if (rng.chance(chance)) _knockOut(def, KoReason.burst, by: att);
  }

  void _knockOut(BeyUnit u, KoReason reason, {BeyUnit? by}) {
    if (!u.alive) return;
    u.alive = false;
    u.ko = reason;
    if (reason == KoReason.burst) u.hp = math.min(u.hp, 0);
    for (final k in u.keywords) {
      k.onKnockedOut(this);
    }
    emit(KnockedOut(_time, u, reason, by: by));
  }

  void _checkTime() {
    if (_time < config.match.hardTimeLimit) return;
    // Safety stop: lower HP share loses.
    final sides = <int, double>{};
    for (final u in alive) {
      sides[u.side] = math.max(sides[u.side] ?? 0, u.hpShare);
    }
    if (sides.length < 2) return;
    final loser = (sides[0]! <= sides[1]!) ? 0 : 1;
    for (final u in alive.where((u) => u.side == loser).toList()) {
      _knockOut(u, KoReason.time);
    }
  }

  void _checkEnd() {
    final a = alive.any((u) => u.side == 0);
    final b = alive.any((u) => u.side == 1);
    if (a && b) return;
    _over = true;
    _winner = a ? 0 : (b ? 1 : null);
    emit(RoundEnded(_time, round, _winner));
  }
}
