import '../config/arena_config.dart';
import '../model/bey_build.dart';
import '../stadium/stadium.dart';
import 'battle.dart';
import 'events.dart';

/// A team slot between rounds.
class TeamSlot {
  TeamSlot(this.build);
  final BeyBuild build;

  /// HP carried to the next round (null = full).
  double? hp;

  /// Spin carried when relaunches don't restore it.
  double? spin;
  bool out = false;
  KoReason? lastKo;
}

/// Pokémon-style match: up to 3 beys a side, one at a time; the loser of a
/// round is out, the winner stays in with its HP; ends when a side has no
/// beys left.
class ArenaMatch {
  ArenaMatch({
    required this.config,
    required this.stadium,
    required List<BeyBuild> teamA,
    required List<BeyBuild> teamB,
    required this.seed,
    this.aiSides = const {1},
  })  : teams = [
          teamA.take(config.match.maxBeysPerSide).map(TeamSlot.new).toList(),
          teamB.take(config.match.maxBeysPerSide).map(TeamSlot.new).toList(),
        ] {
    if (teams[0].isEmpty || teams[1].isEmpty) {
      throw ArgumentError('Each side needs at least one bey.');
    }
  }

  final ArenaConfig config;
  final StadiumSpec stadium;
  final int seed;
  final Set<int> aiSides;
  final List<List<TeamSlot>> teams;

  ArenaBattle? _battle;
  int _round = 0;
  bool _over = false;
  int? _winner;
  final List<ArenaEvent> _pending = [];

  ArenaBattle? get battle => _battle;
  int get round => _round;
  bool get isOver => _over;
  int? get winnerSide => _winner;

  /// The slot index each side has on the floor (null when none).
  int? activeSlot(int side) {
    for (var i = 0; i < teams[side].length; i++) {
      if (!teams[side][i].out) return i;
    }
    return null;
  }

  /// Starts the next round if none is running. Returns false when the
  /// match is over.
  bool startRound() {
    if (_over) return false;
    if (_battle != null && !_battle!.isOver) return true;
    final a = activeSlot(0), b = activeSlot(1);
    if (a == null || b == null) {
      _finish();
      return false;
    }
    _round++;
    _battle = ArenaBattle(
      config: config,
      stadium: stadium,
      sideA: [_entry(0, a)],
      sideB: [_entry(1, b)],
      seed: (seed * 31 + _round * 7919) & 0x7FFFFFFF,
      round: _round,
      aiSides: aiSides,
    );
    return true;
  }

  RoundEntry _entry(int side, int slot) {
    final t = teams[side][slot];
    return RoundEntry(
      build: t.build,
      slot: slot,
      hp: t.hp,
      spin: config.match.relaunchRestoresSpin ? null : t.spin,
    );
  }

  /// One fixed step. Starts rounds by itself; returns false when over.
  bool step() {
    if (_over) return false;
    if (_battle == null || _battle!.isOver) {
      if (!startRound()) return false;
    }
    final b = _battle!;
    b.step();
    _pending.addAll(b.takeEvents());
    if (b.isOver) _closeRound(b);
    return !_over;
  }

  void requestDash(int side) => _battle?.requestDash(side);

  List<ArenaEvent> takeEvents() {
    final out = List<ArenaEvent>.of(_pending);
    _pending.clear();
    return out;
  }

  /// Runs everything (tests, servers, the simulator's "skip").
  int? runToEnd({int maxSteps = 1 << 22}) {
    var n = 0;
    while (step() && n++ < maxSteps) {}
    return _winner;
  }

  void _closeRound(ArenaBattle b) {
    for (final side in [0, 1]) {
      final slot = activeSlot(side);
      if (slot == null) continue;
      final units = b.units.where((u) => u.side == side && u.slot == slot && !u.replaced);
      final alive = units.where((u) => u.alive).toList();
      final t = teams[side][slot];
      if (alive.isEmpty) {
        t.out = true;
        t.lastKo = units.map((u) => u.ko).whereType<KoReason>().lastOrNull;
        t.hp = 0;
      } else {
        t.hp = alive.fold<double>(0, (s, u) => s + u.hp);
        t.spin = alive.fold<double>(0, (s, u) => s > u.spin ? s : u.spin);
      }
    }
    if (activeSlot(0) == null || activeSlot(1) == null) _finish();
  }

  void _finish() {
    if (_over) return;
    _over = true;
    final a = activeSlot(0) != null, b = activeSlot(1) != null;
    _winner = a ? 0 : (b ? 1 : null);
    _pending.add(MatchEnded(_battle?.time ?? 0, _winner));
  }
}
