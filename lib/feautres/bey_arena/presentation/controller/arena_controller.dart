import 'package:flutter/foundation.dart';

import '../../engine/config/arena_config.dart';
import '../../engine/core/vec2.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/sim/battle.dart';
import '../../engine/sim/events.dart';
import '../../engine/sim/match.dart';
import '../../engine/sim/unit.dart';
import '../../engine/stadium/stadium.dart';

enum FlashKind { hit, pierce, xtreme, burst, out }

/// A short visual effect at a point of the stadium (millimetres).
class ArenaFlash {
  ArenaFlash(this.pos, this.kind, this.size);
  final Vec2 pos;
  final FlashKind kind;
  final double size;
  double age = 0;
  double get life => kind == FlashKind.burst || kind == FlashKind.out ? 0.9 : 0.35;
  double get t => (age / life).clamp(0.0, 1.0);
}

/// Runs a match in real time for a screen: play, pause, speed, step, skip.
/// Driven by a Ticker in ArenaView (or by tests calling [advance]).
class ArenaController extends ChangeNotifier {
  ArenaController({
    required this.config,
    required this.stadium,
    required List<BeyBuild> teamA,
    required List<BeyBuild> teamB,
    int seed = 1,
    Set<int> aiSides = const {1},
    this.maxLog = 400,
    this.onEvent,
  })  : _teamA = List.of(teamA),
        _teamB = List.of(teamB),
        _seed = seed,
        _ai = Set.of(aiSides) {
    _match = _newMatch();
  }

  final ArenaConfig config;
  final StadiumSpec stadium;
  final int maxLog;

  /// For sounds, haptics or analytics.
  final void Function(ArenaEvent e)? onEvent;

  List<BeyBuild> _teamA, _teamB;
  int _seed;
  Set<int> _ai;
  late ArenaMatch _match;

  bool _playing = false;
  double _speed = 1;
  double _acc = 0;
  Duration? _last;
  final List<ArenaEvent> log = [];
  final List<ArenaFlash> flashes = [];

  ArenaMatch get match => _match;
  ArenaBattle? get battle => _match.battle;
  bool get playing => _playing;
  double get speed => _speed;
  int get seed => _seed;
  Set<int> get aiSides => _ai;
  List<BeyBuild> get teamA => _teamA;
  List<BeyBuild> get teamB => _teamB;
  bool get isOver => _match.isOver;
  int? get winnerSide => _match.winnerSide;
  double get roundTime => battle?.time ?? 0;

  Iterable<BeyUnit> get units => battle?.units ?? const [];
  Iterable<BeyUnit> get alive => units.where((u) => u.alive);

  ArenaMatch _newMatch() {
    final m = ArenaMatch(
      config: config,
      stadium: stadium,
      teamA: _teamA,
      teamB: _teamB,
      seed: _seed,
      aiSides: _ai,
    );
    m.startRound();
    return m;
  }

  void play() {
    if (_match.isOver) return;
    _playing = true;
    notifyListeners();
  }

  void pause() {
    _playing = false;
    notifyListeners();
  }

  void togglePlay() => _playing ? pause() : play();

  set speed(double v) {
    _speed = v.clamp(0.1, 8.0);
    notifyListeners();
  }

  /// Ticker callback ([elapsed] since the ticker started).
  void onTick(Duration elapsed) {
    final last = _last;
    _last = elapsed;
    if (last == null) return;
    var dt = (elapsed - last).inMicroseconds / 1e6;
    if (dt > 0.1) dt = 0.1; // the app was in the background
    advance(dt);
  }

  /// Advances [realSeconds] of wall time (times [speed]) when playing, and
  /// ages the effects either way.
  void advance(double realSeconds) {
    var changed = _ageFlashes(realSeconds);
    if (_playing) {
      _acc += realSeconds * _speed;
      final step = config.physics.dt;
      var n = 0;
      while (_acc >= step && n < 1200) {
        _acc -= step;
        n++;
        if (!_match.step()) {
          _playing = false;
          break;
        }
      }
      _collect();
      changed = true;
    }
    if (changed) notifyListeners();
  }

  /// One simulation step (1/tickRate s), paused.
  void stepOnce([int steps = 1]) {
    for (var i = 0; i < steps && _match.step(); i++) {}
    _collect();
    notifyListeners();
  }

  void stepSeconds(double s) => stepOnce((s / config.physics.dt).round());

  void skipToEnd() {
    _playing = false;
    var guard = 0;
    while (_match.step() && guard++ < 5000000) {
      if (guard % 2000 == 0) _collect(flashes: false);
    }
    _collect(flashes: false);
    flashes.clear();
    notifyListeners();
  }

  void requestDash(int side) => _match.requestDash(side);

  /// New match; any argument left out keeps its current value.
  void restart({int? seed, List<BeyBuild>? teamA, List<BeyBuild>? teamB, Set<int>? aiSides}) {
    _seed = seed ?? _seed;
    _teamA = teamA ?? _teamA;
    _teamB = teamB ?? _teamB;
    _ai = aiSides ?? _ai;
    _playing = false;
    _acc = 0;
    log.clear();
    flashes.clear();
    _match = _newMatch();
    _collect();
    notifyListeners();
  }

  void _collect({bool flashes = true}) {
    final events = _match.takeEvents();
    if (events.isEmpty) return;
    for (final e in events) {
      onEvent?.call(e);
      if (e is WallHit) continue;
      log.add(e);
      if (!flashes) continue;
      switch (e) {
        case HitEvent(:final attacker, :final defender, :final damage, :final pierce, :final xtreme):
          final mid = (attacker.pos + defender.pos) * 0.5;
          final kind = xtreme ? FlashKind.xtreme : (pierce ? FlashKind.pierce : FlashKind.hit);
          this.flashes.add(ArenaFlash(mid, kind, (damage / 40).clamp(0.6, 3.0)));
        case KnockedOut(:final unit, :final reason):
          this.flashes.add(ArenaFlash(unit.pos, reason == KoReason.burst ? FlashKind.burst : FlashKind.out, 2.5));
        default:
      }
    }
    if (log.length > maxLog) log.removeRange(0, log.length - maxLog);
  }

  bool _ageFlashes(double dt) {
    if (flashes.isEmpty) return false;
    for (final f in flashes) {
      f.age += dt;
    }
    flashes.removeWhere((f) => f.age >= f.life);
    return true;
  }
}
