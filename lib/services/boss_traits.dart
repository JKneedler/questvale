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

// Run on every fight-rules pass (each reconcile and cast) for a living
// enemy with the trait; returns whether it changed anything shown.
typedef FightHook = Future<bool> Function(BossTraitContext context);

// Boss and mini-boss traits that the attack-effect kit can't say (vault:
// Zone Design, "Engine Hooks"): each is code keyed by the name zone data
// gives it. Filled in zone by zone (C8).
class BossTraits {
  // A break's "hook".
  static final Map<String, BreakHook> breakHooks = {
    ..._oldTuskBreaks,
    'callTheGlade': _callTheGlade,
  };

  // An enemy's trait reacting to a cast hit, by its trait id.
  static final Map<String, CastHitHook> castHitHooks = {
    'riled': _riled,
  };

  // An enemy's standing trait, kept in step with the fight, by trait id.
  static final Map<String, FightHook> fightHooks = {
    'pixieLight': _pixieLight,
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

// Crystal Spriggan (Verdant Hollow): Pixie light. It takes 50% less damage
// while any pixie lives (StatusEffectService.damageTakenMultiplier checks
// the living pixie on every hit; this keeps the marker, and so its chip,
// in step).
const verdantPixie = 'verdant-pixie';

Future<bool> _pixieLight(BossTraitContext context) async {
  final statuses = context.engine.combatService.statusEffectService;
  final lit = context.enemies.any((e) =>
      e.id != context.enemy.id &&
      e.currentHealth > 0 &&
      e.enemyDataId == verdantPixie);
  final has =
      await statuses.hasMarker(context.enemy.id, CombatMarkerType.pixieLight);
  if (lit == has) return false;
  if (lit) {
    await statuses.setMarker(context.enemy.id, CombatMarkerType.pixieLight,
        refId: verdantPixie);
  } else {
    await statuses.clearMarker(context.enemy.id, CombatMarkerType.pixieLight);
  }
  return true;
}

// Its break, Call the Glade: a Verdant Pixie into a fallen pixie's place
// (it pays nothing); if none has fallen, heals every enemy 6 (Living wood's
// block still applies).
const callTheGladeHeal = 6;

Future<void> _callTheGlade(
    BossTraitContext context, EnemyBreak enemyBreak) async {
  final fallen = context.enemies
      .any((e) => e.enemyDataId == verdantPixie && e.currentHealth <= 0);
  if (fallen) {
    await context.engine.summon(verdantPixie, 1, context.encounter,
        context.enemyDataFor, context.random, context.at);
    await _pixieLight(BossTraitContext(
        engine: context.engine,
        enemy: context.enemy,
        enemyData: context.enemyData,
        encounter: context.encounter,
        enemies: await context.engine.combatService.enemyRepository
            .getEnemiesByEncounterId(context.encounter.id),
        enemyDataFor: context.enemyDataFor,
        random: context.random,
        at: context.at));
  } else {
    await context.engine.healSide(context.enemy, context.encounter,
        callTheGladeHeal, context.enemyDataFor);
  }
}
