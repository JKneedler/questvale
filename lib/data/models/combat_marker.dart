import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

// Markers (vault: Status Effects, Four Kinds of Combat Effect, B10): no
// clock, at most one of each per holder, set by one event and cleared by
// another. Status rules (Status Duration gear, Tenacity, cleanses) never
// touch them.
enum CombatMarkerType {
  // Warrior: set by an enemy's attack that hits, spent by a cast hit
  // (stacks to 2–3 at Warrior Tier 5). Not clearedByOwnAttack: reconcile
  // clears it as the attack starts, so the same attack can leave a new one.
  open,
  // Rogue: set by a trick skill, sprung by the enemy's attack. Stacks
  // hold which trick it is (RogueTrick.code), not a count: one trick per
  // enemy, and rigging again replaces it.
  rigged,
  // Set by a push-back; cleared when the enemy attacks. While Staggered
  // the enemy can't be pushed back again.
  staggered,
  // Set when a Freeze ends; cleared when the enemy attacks. While Thawed
  // the enemy can't be Frozen again.
  thawed,
  // Rogue: ripens up to 8, burst by a Rogue hit.
  dormantToxin,
  // Mage (Ice Spike's Mastery, Lingering Cold; appended by C10): set when
  // the Mastered Ice Spike Freezes an enemy, so its first attack after the
  // Freeze ends is weakened. Stacks hold the weakening in percent (50–80);
  // cleared when the enemy attacks.
  lingeringCold,
  // Mage (Absolute Zero, Tier 5): set on each enemy it Freezes. When that
  // Freeze ends the enemy shatters for stacks (raw Ice damage per hour it
  // was Frozen) × hours. Cleared by the shatter.
  absoluteZero,
  // Mage (Rime Eternal, Tier 5 passive): set when the Mage Freezes an
  // enemy; when the Freeze ends the enemy is left Slowed (charged).
  rimeEternal,
  // Warrior (Goad, Provoke's Mastery; appended by C7): the pulled attack
  // is weakened by stacks %. Rage still counts its full size. Cleared when
  // the enemy attacks.
  goaded,
  // Warrior (Relentless, Heavy Blow's Mastery), on the player: the next
  // Heavy Blow after a kill reset deals +stacks % damage. Spent by it.
  relentless,
  // Warrior (Challenger's Mark, Challenge's Mastery): when this enemy's
  // hit lands the Warrior gains Challenger's Mark (stacks = its +%).
  // Cleared when the enemy attacks.
  challengerMark,
  // Warrior (Deadline, Hold the Line's Mastery): this attack was lined up
  // with the others; when it hits it gives +stacks % Rage. Cleared when the
  // enemy attacks.
  deadline,
  // Warrior (Undying Rage, Tier 5 passive), on the player: Unyielding has
  // saved the Warrior in this fight. Player markers clear with the fight.
  undyingSpent,
  // Warrior (Payback, Unbreakable's Mastery), on the player: stacks = the
  // damage the stance's Shield absorbed so far.
  payback,
  // Warrior (Call to Arms, Tier 5): this pulled attack gives double Rage
  // and leaves a double Opening. Cleared when the enemy attacks.
  rallied;

  // Markers a class can spend: they work on the charged idea (present =
  // charged; spending removes one stack).
  bool get isChargeLike =>
      this == CombatMarkerType.open || this == CombatMarkerType.rigged;

  // Cleared whenever the holder makes an attack, however that attack
  // turns out (B10: redirected, missed or forced attacks still count).
  bool get clearedByOwnAttack =>
      this == CombatMarkerType.staggered ||
      this == CombatMarkerType.thawed ||
      this == CombatMarkerType.lingeringCold ||
      this == CombatMarkerType.goaded ||
      this == CombatMarkerType.challengerMark ||
      this == CombatMarkerType.deadline ||
      this == CombatMarkerType.rallied;

  // The most stacks a marker holds by default.
  int get maxStacks {
    switch (this) {
      case CombatMarkerType.dormantToxin:
        return 8;
      case CombatMarkerType.rigged:
        return RogueTrick.maxCode;
      // Ironclad Opening leaves 2; Master of the Field (Tier 5) up to 3.
      case CombatMarkerType.open:
        return 3;
      case CombatMarkerType.lingeringCold:
      case CombatMarkerType.goaded:
      case CombatMarkerType.relentless:
      case CombatMarkerType.challengerMark:
      case CombatMarkerType.deadline:
        return 100;
      case CombatMarkerType.absoluteZero:
      case CombatMarkerType.payback:
        return 1 << 30;
      default:
        return 1;
    }
  }

  String get label => const {
        CombatMarkerType.open: 'Open',
        CombatMarkerType.rigged: 'Rigged',
        CombatMarkerType.staggered: 'Staggered',
        CombatMarkerType.thawed: 'Thawed',
        CombatMarkerType.dormantToxin: 'Dormant Toxin',
        CombatMarkerType.lingeringCold: 'Lingering Cold',
        CombatMarkerType.absoluteZero: 'Absolute Zero',
        CombatMarkerType.rimeEternal: 'Rime',
        CombatMarkerType.goaded: 'Goaded',
        CombatMarkerType.relentless: 'Relentless',
        CombatMarkerType.challengerMark: 'Marked',
        CombatMarkerType.deadline: 'Deadline',
        CombatMarkerType.undyingSpent: 'Undying',
        CombatMarkerType.payback: 'Payback',
        CombatMarkerType.rallied: 'Rallied',
      }[this]!;
}

// The Rogue's tricks (vault: Rogue skill tree, Tricks). A Rigged marker
// stores its trick's [code] in its stacks. [damageReduction] is what a
// partial trick takes off the rigged enemy's attack (step 0 of the hit
// order, pooled); 0 for the tricks that turn the attack instead. Appended
// only (codes are saved).
enum RogueTrick {
  // The attack lands at half damage and the enemy takes Physical damage.
  tripwire(1, 'Tripwire', 0.5);

  final int code;
  final String label;
  final double damageReduction;

  const RogueTrick(this.code, this.label, this.damageReduction);

  // Room for later flags beside the code (Overflow's re-arm, Double
  // Cross's free Tripwire).
  static const maxCode = 1023;

  static RogueTrick? fromStacks(int stacks) =>
      RogueTrick.values.firstWhereOrNull((t) => t.code == stacks % 100);
}

// One marker on one holder (an enemy, or the player: the Rogue can rig
// themselves). Keyed by (ownerId, markerType), like a status instance.
class CombatMarker extends Equatable {
  static const tableName = 'CombatMarkers';

  static const ownerIdColumnName = 'ownerId';
  static const markerTypeColumnName = 'markerType';
  static const stacksColumnName = 'stacks';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName (
      $ownerIdColumnName VARCHAR NOT NULL,
      $markerTypeColumnName INTEGER NOT NULL,
      $stacksColumnName INTEGER NOT NULL DEFAULT 1,
      PRIMARY KEY ($ownerIdColumnName, $markerTypeColumnName)
    );
  ''';

  final String ownerId;
  final CombatMarkerType markerType;
  // How many: Open's stacks at Warrior Tier 5, Dormant Toxin's ripeness.
  final int stacks;

  const CombatMarker({
    required this.ownerId,
    required this.markerType,
    this.stacks = 1,
  });

  Map<String, Object?> toMap() => {
        ownerIdColumnName: ownerId,
        markerTypeColumnName: markerType.index,
        stacksColumnName: stacks,
      };

  factory CombatMarker.fromMap(Map<String, Object?> map) => CombatMarker(
        ownerId: map[ownerIdColumnName] as String,
        markerType: CombatMarkerType.values[map[markerTypeColumnName] as int],
        stacks: map[stacksColumnName] as int,
      );

  CombatMarker copyWith({int? stacks}) => CombatMarker(
      ownerId: ownerId, markerType: markerType, stacks: stacks ?? this.stacks);

  @override
  List<Object?> get props => [ownerId, markerType, stacks];
}
