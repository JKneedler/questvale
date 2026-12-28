import 'dart:math';

import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// What a boss-specific rule gets to work with when it fires.
class BossTraitContext {
  final EnemyAttackSchedulingService engine;
  final Enemy enemy;
  final EnemyData enemyData;
  final Encounter encounter;
  // Every enemy in the fight as it stands, fallen included.
  final List<Enemy> enemies;
  final EnemyData? Function(Enemy enemy) enemyDataFor;
  final Random random;
  final DateTime at;

  const BossTraitContext({
    required this.engine,
    required this.enemy,
    required this.enemyData,
    required this.encounter,
    required this.enemies,
    required this.enemyDataFor,
    required this.random,
    required this.at,
  });
}

typedef BreakHook = Future<void> Function(
    BossTraitContext context, EnemyBreak enemyBreak);

// After one of the player's casts hit the enemy (its castHits marker
// already counts it).
typedef CastHitHook = Future<void> Function(BossTraitContext context);

// Boss and mini-boss traits that the attack-effect kit can't say (vault:
// Zone Design, "Engine Hooks"): each is code keyed by the name zone data
// gives it. Filled in zone by zone (C8).
class BossTraits {
  // A break's "hook".
  static final Map<String, BreakHook> breakHooks = {
    ..._oldTuskBreaks,
  };

  // An enemy's trait reacting to a cast hit, by its trait id.
  static final Map<String, CastHitHook> castHitHooks = {
    'riled': _riled,
  };
}

const _oldTuskBreaks = <String, BreakHook>{};

// Old Tusk (Fieldlands): Riled. After 3 of your casts hit it since its
// last attack, a pending Gore becomes Charge, shown at once. Never a
// special or the Ultimate; gaps untouched.
const riledHits = 3;

Future<void> _riled(BossTraitContext context) async {
  final hits = (await context.engine.combatService.statusEffectService
              .getMarker(context.enemy.id, CombatMarkerType.castHits))
          ?.stacks ??
      0;
  if (hits < riledHits) return;
  final timer = await context.engine.scheduledTimerRepository
      .getTimerForOwner(context.enemy.id, ScheduledTimerKind.enemyMove);
  if (timer?.payload != 'Gore') return;
  await context.engine.queueMove(context.enemy.id, context.enemyData, 'Charge');
}
