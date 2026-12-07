import '../engine/sim/events.dart';
import '../progression/progression_rules.dart';

/// Every word the arena shows, in one place so a host app can translate it
/// (replace [ArenaText.current] with its own subclass).
class ArenaText {
  const ArenaText();

  static ArenaText current = const ArenaText();

  String get title => 'Bey Arena';
  String get simulator => 'Simulator';
  String get simulatorSub => 'Pick beys and a stadium, then watch, step or skip.';
  String get quickBattle => 'Quick battle';
  String get quickBattleSub => 'Your team against a random one. You control the X-Dash.';
  String get yourTeam => 'Your team';
  String get yourTeamSub => 'Up to 3 beys. They fight one at a time.';
  String get sideA => 'Side A';
  String get sideB => 'Side B';
  String get you => 'You';
  String get opponent => 'Opponent';
  String get addBey => 'Add bey';
  String get pickBey => 'Pick a bey';
  String get blade => 'Blade';
  String get ratchet => 'Ratchet';
  String get bit => 'Bit';
  String get pickRatchet => 'Pick a ratchet';
  String get needsRatchet => 'Needs a ratchet';

  /// The ratchet is part of [part] (a blade like Hells Nether or a bit like
  /// Turbo), so the bey has no separate ratchet.
  String builtInto(String part) => 'Built into $part';
  String get mode => 'Mode';
  String get presets => 'Saved and stock combos';
  String get search => 'Search';
  String get done => 'Done';
  String get cancel => 'Cancel';
  String get stadium => 'Stadium';
  String get seed => 'Seed';
  String get ai => 'AI';
  String get start => 'Start';
  String get restart => 'Restart';
  String get play => 'Play';
  String get pause => 'Pause';
  String get step => 'Step';
  String get plusSecond => '+1 s';
  String get skipToEnd => 'Skip to end';
  String get speed => 'Speed';
  String get log => 'Log';
  String get stats => 'Stats';
  String get launch => 'LAUNCH';
  String get xDash => 'X-DASH';
  String get leave => 'Leave';
  String get again => 'Again';
  String get youWin => 'You win!';
  String get youLose => 'You lose';
  String get draw => 'Draw';
  String get loading => 'Loading…';
  String get noParts => 'No parts yet. Sync the parts catalog first.';
  String get needBeys => 'Each side needs at least one bey.';
  String get battleMissing => 'This battle has no teams. Start it from the arena.';
  String get backToArena => 'Back to the arena';
  String get filledFromDefaults => 'Filled from defaults';
  String get keywords => 'Mechanics';
  String get hp => 'HP';
  String get spin => 'Spin';
  String round(int n) => 'Round $n';

  // ── progression ──────────────────────────────────────────────────────
  String get battle => 'Battle';
  String get battleSub => 'Your team against a CPU team near your level. Earn XP and coins.';
  String get roster => 'Your beys';
  String get rosterSub => 'Levels, mastery, parts and skills.';
  String get shop => 'Shop';
  String get shopSub => 'Ratchets and bits for coins, tokens or gems.';
  String get summon => 'Summon';
  String get summonSub => 'Spirits for new beys, mastery and XP.';
  String get freeTeam => 'Free team';
  String get freeTeamSub => 'Any parts, no rewards. For testing combos.';
  String get team => 'Team';
  String get teamEmpty => 'No beys in your team. Add some from Your beys.';
  String get inTeam => 'In team';
  String get addToTeam => 'Add to team';
  String get removeFromTeam => 'Remove from team';
  String get teamFull => 'A team has up to 3 beys.';
  String get locked => 'Locked';
  String get owned => 'Owned';
  String get unlock => 'Unlock';
  String get mastery => 'Mastery';
  String get raiseMastery => 'Raise mastery';
  String get masteryMaxed => 'Mastery is maxed';
  String get feed => 'Feed spirits';
  String get skills => 'Skills';
  String get noSkills => 'This bey has no skill tree yet.';
  String get parts => 'Parts';
  String get ratchets => 'Ratchets';
  String get bits => 'Bits';
  String get buy => 'Buy';
  String get pity => 'Pity';
  String get summonOne => 'Summon ×1';
  String get summonTen => 'Summon ×10';
  String get youGot => 'You got';
  String get ok => 'OK';
  String get rename => 'Rename';
  String get name => 'Name';
  String get save => 'Save';
  String get reset => 'Start over';
  String get resetAsk => 'This deletes your game progress on this device. Continue?';
  String get testMode => 'Test mode: progress stays on this device.';
  String get maxLevel => 'Max level';
  String get noBit => 'Pick a bit to battle with this bey.';
  String get missingParts => 'Some beys in your team are missing parts.';
  String get loadFailed => 'Could not load the game.';
  String get retry => 'Retry';
  String get pay => 'Pay';
  String level(int n) => 'Level $n';
  String beyLevel(int n) => 'Lv $n';
  String masteryN(int n) => 'Mastery $n';
  String xpOf(int into, int need) => '$into / $need XP';
  String spirits(int n) => '$n spirits';
  String needSpirits(int have, int need) => '$have / $need spirits';
  String unlocksAt(int level) => 'Level $level';
  String pityLeft(int left) => 'Epic within $left';
  String record(int w, int l) => '$w W · $l L';
  /// One line for a reward list.
  String grant(Grant g, {required String Function(String id) part, required String Function(String id) currencyName}) =>
      switch (g) {
        XpGrant(:final amount, :final bladeId) =>
          bladeId == null ? '+$amount XP' : '${part(bladeId)}: +$amount XP',
        LevelUpGrant(:final level, :final bladeId, :final bracket) => bladeId == null
            ? 'Level $level!${bracket == null ? '' : ' You are now $bracket.'}'
            : '${part(bladeId)} reached level $level',
        CurrencyGrant(:final currency, :final amount) => '+$amount ${currencyName(currency)}',
        BladeUnlockedGrant(:final bladeId) => 'New bey: ${part(bladeId)}',
        SpiritsGrant(:final bladeId, :final amount, :final rarity) =>
          '${this.rarity(rarity.name)}: ${part(bladeId)} ×$amount ${amount == 1 ? 'spirit' : 'spirits'}',
        PartGrant(:final partId) => 'Got ${part(partId)}',
        MasteryGrant(:final bladeId, :final mastery) => '${part(bladeId)}: mastery $mastery',
        NodeGrant(:final bladeId) => '${part(bladeId)}: new skill',
      };

  String rarity(String r) => switch (r) {
        'common' => 'Common',
        'rare' => 'Rare',
        'epic' => 'Epic',
        _ => r,
      };
  String sideWins(int side) => side == 0 ? 'Side A wins' : 'Side B wins';

  String finish(KoReason r) => switch (r) {
        KoReason.burst => 'Burst',
        KoReason.spin => 'Spin',
        KoReason.over => 'Over',
        KoReason.xtreme => 'Xtreme',
        KoReason.time => 'Time',
      };

  /// One line for the event log, or null for events the log skips.
  String? describe(ArenaEvent e) {
    String t(double s) => s.toStringAsFixed(1);
    return switch (e) {
      RoundStarted(:final round, :final units) =>
        '${this.round(round)}: ${units.where((u) => u.side == 0).map((u) => u.name).join(', ')} vs '
            '${units.where((u) => u.side == 1).map((u) => u.name).join(', ')}',
      HitEvent(:final attacker, :final defender, :final damage, :final pierce, :final xtreme) =>
        '${t(e.time)}  ${attacker.name} hits ${defender.name} for ${damage.round()}'
            '${pierce ? ' · pierce' : ''}${xtreme ? ' · Xtreme' : ''}',
      KnockedOut(:final unit, :final reason) => '${t(e.time)}  ${unit.name}: ${finish(reason)} finish',
      AbilityCast(:final unit, :final keywordId) => '${t(e.time)}  ${unit.name} uses ${keywordLabel(keywordId)}',
      KeywordTriggered(:final unit, :final keywordId, :final detail) =>
        '${t(e.time)}  ${unit.name}: ${keywordLabel(keywordId)}${detail == null ? '' : ' ($detail)'}',
      StatusApplied(:final unit, :final statusId) => '${t(e.time)}  ${unit.name} is $statusId',
      XtremeGrab(:final unit, :final fromDash) =>
        '${t(e.time)}  ${unit.name} rides the Xtreme line${fromDash ? ' (X-Dash)' : ''}',
      XDashUsed(:final unit) => '${t(e.time)}  ${unit.name} X-Dash!',
      PocketSaved(:final unit) => '${t(e.time)}  ${unit.name} bounces out of a pocket',
      UnitSplit(:final parent, :final children) =>
        '${t(e.time)}  ${parent.name} splits into ${children.length}',
      RoundEnded(:final winnerSide) =>
        winnerSide == null ? '${t(e.time)}  Double knock-out' : '${t(e.time)}  ${sideWins(winnerSide)} the round',
      MatchEnded(:final winnerSide) => winnerSide == null ? 'Match: draw' : 'Match: ${sideWins(winnerSide)}',
      WallHit() => null,
    };
  }

  String keywordLabel(String id) => switch (id) {
        'dynamic_stat' => 'gimmick shift',
        'dual_mode' => 'mode',
        'split' => 'split',
        'low_profile' => 'low profile',
        'burst_guard' => 'burst guard',
        'burst_breaker' => 'burst breaker',
        'smash' => 'Smash',
        'spin_steal' => 'Spin Steal',
        'haste' => 'Haste',
        'jolt' => 'Jolt',
        'regen' => 'regen',
        _ => id.replaceAll('_', ' '),
      };
}
