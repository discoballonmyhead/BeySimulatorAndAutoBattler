import '../core/vec2.dart';
import '../mechanics/keyword.dart';
import '../mechanics/status.dart';
import '../model/bey_build.dart';
import '../model/part_spec.dart';
import '../stats/stat_sheet.dart';
import 'events.dart';

/// One bey on the floor during a round. A split creates more units for the
/// same team slot ([rootUid] is shared).
class BeyUnit {
  BeyUnit({
    required this.uid,
    required this.side,
    required this.slot,
    required this.build,
    required this.stats,
    required this.movement,
    required this.spinDir,
    required this.hp,
    required this.spin,
    required this.pos,
    this.label,
    int? rootUid,
  }) : rootUid = rootUid ?? uid;

  final int uid;
  final int rootUid;

  /// 0 or 1.
  final int side;

  /// Index in the team (0..2).
  final int slot;
  final BeyBuild build;
  final StatSheet stats;

  /// Bit archetype: decides friction and drain.
  final Archetype movement;
  final SpinDir spinDir;
  final String? label;

  double hp;
  double spin;
  Vec2 pos;
  Vec2 vel = Vec2.zero;

  /// Drawn rotation (radians) and drive heading.
  double angle = 0;
  double driveAngle = 0;

  bool alive = true;

  /// Removed by a split (not knocked out).
  bool replaced = false;
  KoReason? ko;

  final List<KeywordInstance> keywords = [];
  final List<StatusInstance> statuses = [];

  /// X-Dash meter 0..1.
  double dashCharge = 0;

  /// Seconds left steering to the Xtreme line after an X-Dash.
  double dashSeek = 0;

  /// Seconds left of an Xtreme dash and its direction sign.
  double xtremeTime = 0;
  double xtremeSign = 1;
  bool wasInXtreme = false;

  /// One re-entry roll per pocket visit.
  bool pocketRolled = false;

  /// Spin at launch (for "share of spin spent").
  double launchSpin = 0;

  String get name => label ?? build.displayName;

  double get maxHp => stats[StatId.maxHp];
  double get maxSpin => stats[StatId.maxSpin];
  double get radius => stats[StatId.radiusMm];
  double get massKg => stats[StatId.massGrams] / 1000;

  double get hpShare => maxHp <= 0 ? 0 : (hp / maxHp).clamp(0.0, 1.0);
  double get spinShare => maxSpin <= 0 ? 0 : (spin / maxSpin).clamp(0.0, 1.0);

  /// Share of the launch spin already spent (0 at launch, 1 when stopped).
  double get spinSpent =>
      launchSpin <= 0 ? 0 : (1 - spin / launchSpin).clamp(0.0, 1.0);

  bool hasStatus(String id) => statuses.any((s) => s.def.id == id);

  bool get isSilenced => statuses.any((s) => s.def.blocksActives);
  bool get canDash => !statuses.any((s) => s.def.blocksDash);
  bool get canDrive => !statuses.any((s) => s.def.blocksDrive);

  T? keyword<T extends KeywordInstance>() {
    for (final k in keywords) {
      if (k is T) return k;
    }
    return null;
  }

  @override
  String toString() => '$name#$uid(s$side)';
}
