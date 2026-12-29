// One thing that happened in a fight (vault: Combat Feedback, "Combat
// Events"): a hit, a tick, a heal, a miss, a class-resource change, a
// status or marker gained or ended, a trick sprung, a reaction. Floating
// numbers, the "While you were away" recap and the combat log all read
// these. They're temporary working data: one fight's worth, on this device
// only, deleted when the fight ends (CombatEventRepository).
//
// Everything in lib/combat_events/ is self-contained; the game only calls
// CombatEvents.record(...) at the points where those things happen.
import 'package:equatable/equatable.dart';

// Stored by index: only ever append.
enum CombatEventKind {
  // HP removed from an enemy or the player (amount), with what a shield
  // soaked (absorbed). A blocked hit is a damage event of 0 with
  // CombatEventFlag.blocked.
  damage,
  // HP restored to the player (amount actually healed).
  heal,
  // An enemy's attack missed the player (Smoke and Mirrors).
  miss,
  // A class resource changed: detail is a CombatResource index, amount is
  // signed (+25 Shadow, −40 Rage).
  resource,
  // A status appeared on its owner (detail = StatusEffectType index,
  // amount = stacks).
  statusGained,
  // A status left its owner (detail = StatusEffectType index).
  statusEnded,
  // A marker appeared on its owner (detail = CombatMarkerType index,
  // amount = stacks).
  markerGained,
  // A marker left its owner (detail = CombatMarkerType index).
  markerEnded,
  // A Rogue trick rigged on targetId was sprung by actorId's attack
  // (detail = RogueTrick code).
  trickSprung,
  // A Thermal Shock reaction on targetId (detail = the StatusEffectType
  // spent, amount = the MoteElement banked, flagged fizzled if the bank
  // was full).
  reaction,
  // A redirect had nowhere to go (Mirror with no other enemy alive).
  fizzled,
  // A boss's break fired (appended by C8): actor = the boss.
  breakFired,
}

// Where a damage or heal event came from, for the recap's split. Stored by
// index: only ever append.
enum CombatEventCause {
  // A skill's cast hit (skillId names it).
  cast,
  // Self-firing damage with no more specific cause.
  selfFiring,
  // A damage-over-time tick (detail = the StatusEffectType ticking).
  tick,
  // An enemy's attack on the player.
  enemyAttack,
  // The Warrior striking back (Retaliate, Unbreakable, Payback…).
  retaliation,
  // Damage Reflection off the player's gear.
  reflection,
  // A Rogue trick going off (Tripwire).
  trick,
  // An enemy's attack turned onto an enemy (Mirror, Turncoat, Backfire,
  // Puppet Master, Spring).
  redirect,
  // A Freeze shattering (Shatter, Absolute Zero).
  shatter,
  // A field's repeat hit (Whiteout).
  field,
  // Damage a reaction dealt (Thermal Overload).
  reaction,
  // A burst of a status (Black Death's Poison, detonations).
  burst,
  // Lifesteal healing.
  lifesteal,
  // A skill's own heal (Reckless Swing, Bloodstorm, Second Wind).
  skillHeal,
  // HP the player paid themselves (Bloodletting).
  selfDamage,
  // A last stand (Unyielding, Undying Rage).
  lastStand,
  // A zone's own event (Cragspire's Rockfall; detail unused). Not an
  // enemy attack. Appended by C8.
  zoneEvent,
  // A Health Flask sip (C3). Appended.
  flask,
}

// A class resource a resource event moved. Stored by index: only append.
enum CombatResource { rage, shadow, fireMote, iceMote }

// Bit flags on an event.
class CombatEventFlag {
  CombatEventFlag._();
  static const crit = 1;
  static const killed = 2;
  static const blocked = 4;
  static const executed = 8;
  static const countered = 16;
  static const shieldBroke = 32;
  static const fizzled = 64;
}

class CombatEvent extends Equatable {
  // Autoincrement row id; null until saved. Orders events within a fight.
  final int? id;
  // The character whose fight this is.
  final String characterId;
  // When it happened in game time (a reconcile stamps attacks and ticks
  // with when they were due, not when the app noticed).
  final DateTime at;
  final CombatEventKind kind;
  final CombatEventCause? cause;
  // Who did it and to whom: an enemy id or the character id.
  final String? actorId;
  final String? targetId;
  // The skill behind it, if any.
  final String? skillId;
  final int amount;
  // What a shield soaked off a damage event.
  final int absorbed;
  // DamageType index of a damage event.
  final int? damageType;
  final int flags;
  // Kind-specific: a StatusEffectType, CombatMarkerType, CombatResource or
  // RogueTrick index/code.
  final int? detail;
  // Whether it has been shown (played live as a number, or in a recap).
  final bool seen;

  const CombatEvent({
    this.id,
    required this.characterId,
    required this.at,
    required this.kind,
    this.cause,
    this.actorId,
    this.targetId,
    this.skillId,
    this.amount = 0,
    this.absorbed = 0,
    this.damageType,
    this.flags = 0,
    this.detail,
    this.seen = false,
  });

  bool has(int flag) => flags & flag != 0;
  bool get isCrit => has(CombatEventFlag.crit);
  bool get killed => has(CombatEventFlag.killed);
  bool get blocked => has(CombatEventFlag.blocked);
  bool get executed => has(CombatEventFlag.executed);

  static const tableName = 'CombatEvents';
  static const idColumn = 'id';
  static const characterIdColumn = 'characterId';
  static const atColumn = 'at';
  static const kindColumn = 'kind';
  static const causeColumn = 'cause';
  static const actorIdColumn = 'actorId';
  static const targetIdColumn = 'targetId';
  static const skillIdColumn = 'skillId';
  static const amountColumn = 'amount';
  static const absorbedColumn = 'absorbed';
  static const damageTypeColumn = 'damageType';
  static const flagsColumn = 'flags';
  static const detailColumn = 'detail';
  static const seenColumn = 'seen';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName (
      $idColumn INTEGER PRIMARY KEY AUTOINCREMENT,
      $characterIdColumn VARCHAR NOT NULL,
      $atColumn INTEGER NOT NULL,
      $kindColumn INTEGER NOT NULL,
      $causeColumn INTEGER,
      $actorIdColumn VARCHAR,
      $targetIdColumn VARCHAR,
      $skillIdColumn VARCHAR,
      $amountColumn INTEGER NOT NULL DEFAULT 0,
      $absorbedColumn INTEGER NOT NULL DEFAULT 0,
      $damageTypeColumn INTEGER,
      $flagsColumn INTEGER NOT NULL DEFAULT 0,
      $detailColumn INTEGER,
      $seenColumn INTEGER NOT NULL DEFAULT 0
    )''';

  Map<String, Object?> toMap() => {
        if (id != null) idColumn: id,
        characterIdColumn: characterId,
        atColumn: at.millisecondsSinceEpoch,
        kindColumn: kind.index,
        causeColumn: cause?.index,
        actorIdColumn: actorId,
        targetIdColumn: targetId,
        skillIdColumn: skillId,
        amountColumn: amount,
        absorbedColumn: absorbed,
        damageTypeColumn: damageType,
        flagsColumn: flags,
        detailColumn: detail,
        seenColumn: seen ? 1 : 0,
      };

  static CombatEvent fromMap(Map<String, Object?> map) {
    final cause = map[causeColumn] as int?;
    return CombatEvent(
      id: map[idColumn] as int?,
      characterId: map[characterIdColumn] as String,
      at: DateTime.fromMillisecondsSinceEpoch(map[atColumn] as int),
      kind: CombatEventKind.values[map[kindColumn] as int],
      cause: cause == null ? null : CombatEventCause.values[cause],
      actorId: map[actorIdColumn] as String?,
      targetId: map[targetIdColumn] as String?,
      skillId: map[skillIdColumn] as String?,
      amount: map[amountColumn] as int,
      absorbed: map[absorbedColumn] as int,
      damageType: map[damageTypeColumn] as int?,
      flags: map[flagsColumn] as int,
      detail: map[detailColumn] as int?,
      seen: (map[seenColumn] as int) == 1,
    );
  }

  @override
  List<Object?> get props => [
        id,
        characterId,
        at,
        kind,
        cause,
        actorId,
        targetId,
        skillId,
        amount,
        absorbed,
        damageType,
        flags,
        detail,
        seen,
      ];

  @override
  String toString() =>
      'CombatEvent(${kind.name}${cause == null ? '' : '/${cause!.name}'} '
      '$actorId→$targetId amount:$amount absorbed:$absorbed '
      'type:$damageType flags:$flags detail:$detail skill:$skillId)';
}
