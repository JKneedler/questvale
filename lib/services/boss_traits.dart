import 'dart:math';

import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';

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

// The attack as the enemy would land it now (the Bog Hag's Witch's Brew
// reads her Cauldron). Used for the hit, the nameplate and warnings.
typedef AttackShaper = Future<EnemyAttackData> Function(
    EnemyAttackSchedulingService engine,
    String enemyId,
    EnemyData enemyData,
    EnemyAttackData attack);

// A cast hit's raw size on the enemy (after crit, before Armor and
// resists), before it lands.
typedef CastHitSizeHook = Future<void> Function(
    StatusEffectService statuses, Enemy enemy, EnemyData enemyData, int raw);

// After the enemy's attack landed on the player (not missed, redirected
// or Blocked).
typedef HitPlayerHook = Future<void> Function(
    EnemyAttackSchedulingService engine,
    Enemy enemy,
    EnemyData enemyData,
    Encounter encounter,
    EnemyData? Function(Enemy enemy) enemyDataFor);

// After the enemy's attack, however it turned out.
typedef AfterAttackHook = Future<void> Function(
    EnemyAttackSchedulingService engine,
    Enemy enemy,
    EnemyData enemyData,
    EnemyAttackData attack);

// Boss and mini-boss traits that the attack-effect kit can't say (vault:
// Zone Design, "Engine Hooks"): each is code keyed by the name zone data
// gives it. Filled in zone by zone (C8).
class BossTraits {
  // A break's "hook".
  static final Map<String, BreakHook> breakHooks = {
    ..._oldTuskBreaks,
    'callTheGlade': _callTheGlade,
    'boilOver': _boilOver,
    'crack': _crack,
  };

  // An enemy's trait reacting to a cast hit, by its trait id.
  static final Map<String, CastHitHook> castHitHooks = {
    'riled': _riled,
  };

  // An enemy's standing trait, kept in step with the fight, by trait id.
  static final Map<String, FightHook> fightHooks = {
    'pixieLight': _pixieLight,
    'cauldron': _spillCauldron,
    'stoneSkin': _wearStoneSkin,
  };

  static final Map<String, CastHitSizeHook> castHitSizeHooks = {
    'stoneSkin': _chipStoneSkin,
  };

  static final Map<String, HitPlayerHook> hitPlayerHooks = {
    'packStone': _packStone,
  };

  static final Map<String, AttackShaper> attackShapers = {
    'cauldron': _witchsBrew,
  };

  static final Map<String, AfterAttackHook> afterAttackHooks = {
    'cauldron': _stirCauldron,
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

// The Bog Hag (Ashfen Marsh): Cauldron. Each of her attacks but Witch's
// Brew drops one ingredient in (up to 4); every 10% of her max health she
// loses spills one, from any damage; Witch's Brew deals 6 + 6 per
// ingredient, Poisons you 1 stack per ingredient (4 per stack over 8h) and
// empties it. Boil Over (her 50% break) adds 2.
const witchsBrew = "Witch's Brew";
const brewBase = 6;
const brewPerIngredient = 6;
const brewPoisonPerStack = 4.0;
const brewPoisonHours = 8.0;

Future<int> cauldronIngredients(
        EnemyAttackSchedulingService engine, String enemyId) async =>
    (await engine.combatService.statusEffectService
            .getMarker(enemyId, CombatMarkerType.cauldron))
        ?.stacks ??
    0;

Future<void> _setIngredients(
    EnemyAttackSchedulingService engine, String enemyId, int count) async {
  final statuses = engine.combatService.statusEffectService;
  final capped = min(count, CombatMarkerType.cauldron.maxStacks);
  if (capped <= 0) {
    await statuses.clearMarker(enemyId, CombatMarkerType.cauldron);
  } else {
    await statuses.setMarker(enemyId, CombatMarkerType.cauldron,
        stacks: capped);
  }
}

// Spills one ingredient for each new tenth of her max health lost since
// the last look. Healing back lowers the mark, so losing it again spills
// again. Returns whether any spilled.
Future<bool> syncCauldron(EnemyAttackSchedulingService engine, Enemy enemy,
    EnemyData enemyData) async {
  final statuses = engine.combatService.statusEffectService;
  final current =
      (await engine.combatService.enemyRepository.getEnemyById(enemy.id))
          .currentHealth;
  final max = enemyData.health;
  if (max <= 0) return false;
  final tenths = (((max - current) * 10) ~/ max).clamp(0, 10).toInt();
  final mark = int.tryParse(
          (await statuses.getMarker(enemy.id, CombatMarkerType.cauldronMark))
                  ?.refId ??
              '') ??
      0;
  if (tenths != mark) {
    await statuses.setMarker(enemy.id, CombatMarkerType.cauldronMark,
        refId: '$tenths');
  }
  if (tenths <= mark) return false;
  final held = await cauldronIngredients(engine, enemy.id);
  if (held <= 0) return false;
  await _setIngredients(engine, enemy.id, held - (tenths - mark));
  return true;
}

Future<bool> _spillCauldron(BossTraitContext context) =>
    syncCauldron(context.engine, context.enemy, context.enemyData);

Future<EnemyAttackData> _witchsBrew(EnemyAttackSchedulingService engine,
    String enemyId, EnemyData enemyData, EnemyAttackData attack) async {
  if (attack.name != witchsBrew) return attack;
  final held = await cauldronIngredients(engine, enemyId);
  return attack.copyWith(
    damage: brewBase + brewPerIngredient * held,
    effects: [
      if (held > 0)
        EnemyAttackEffect(
            kind: EnemyAttackEffectKind.poison,
            stacks: held,
            total: brewPoisonPerStack * held,
            hours: brewPoisonHours),
    ],
  );
}

Future<void> _stirCauldron(EnemyAttackSchedulingService engine, Enemy enemy,
    EnemyData enemyData, EnemyAttackData attack) async {
  await syncCauldron(engine, enemy, enemyData);
  if (attack.name == witchsBrew) {
    await _setIngredients(engine, enemy.id, 0);
  } else {
    await _setIngredients(
        engine, enemy.id, await cauldronIngredients(engine, enemy.id) + 1);
  }
}

const boilOverIngredients = 2;

Future<void> _boilOver(BossTraitContext context, EnemyBreak enemyBreak) async {
  await syncCauldron(context.engine, context.enemy, context.enemyData);
  await _setIngredients(
      context.engine,
      context.enemy.id,
      await cauldronIngredients(context.engine, context.enemy.id) +
          boilOverIngredients);
}

// Granitemaw (Cragspire Foothills): Stone skin. It starts at its data's
// Armor (40); each of your cast hits of 20+ raw damage chips 5 off (down to
// 0); each slinger hit that lands on you packs 5 back on (up to its
// data's). Crack, its 50% break, drops it to 0 for the rest of the fight.
const stoneSkinChipAt = 20;
const stoneSkinStep = 5;

Future<int> _skin(
        StatusEffectService statuses, Enemy enemy, EnemyData data) async =>
    (await statuses.liveArmor(enemy.id, data)).round();

Future<void> _setSkin(StatusEffectService statuses, Enemy enemy, int armor) =>
    statuses.setMarker(enemy.id, CombatMarkerType.stoneSkin, refId: '$armor');

// Shown from the start of the fight.
Future<bool> _wearStoneSkin(BossTraitContext context) async {
  final statuses = context.engine.combatService.statusEffectService;
  if (await statuses.hasMarker(context.enemy.id, CombatMarkerType.stoneSkin)) {
    return false;
  }
  await _setSkin(statuses, context.enemy, context.enemyData.armor);
  return true;
}

// Crack has fired: nothing packs it back on.
Future<bool> _cracked(StatusEffectService statuses, String enemyId) async =>
    ((await statuses.getMarker(enemyId, CombatMarkerType.breaksFired))
            ?.stacks ??
        0) >
    0;

Future<void> _chipStoneSkin(
    StatusEffectService statuses, Enemy enemy, EnemyData data, int raw) async {
  if (raw < stoneSkinChipAt) return;
  final armor = await _skin(statuses, enemy, data);
  if (armor <= 0) return;
  await _setSkin(statuses, enemy, max(0, armor - stoneSkinStep));
}

Future<void> _packStone(
    EnemyAttackSchedulingService engine,
    Enemy slinger,
    EnemyData slingerData,
    Encounter encounter,
    EnemyData? Function(Enemy enemy) enemyDataFor) async {
  final statuses = engine.combatService.statusEffectService;
  for (final ally in await engine.combatService.enemyRepository
      .getEnemiesByEncounterId(encounter.id)) {
    final data = enemyDataFor(ally);
    if (data == null || data.traitId != 'stoneSkin') continue;
    if (ally.currentHealth <= 0 || await _cracked(statuses, ally.id)) continue;
    final armor = await _skin(statuses, ally, data);
    await _setSkin(statuses, ally, min(data.armor, armor + stoneSkinStep));
  }
}

Future<void> _crack(BossTraitContext context, EnemyBreak enemyBreak) =>
    _setSkin(
        context.engine.combatService.statusEffectService, context.enemy, 0);
