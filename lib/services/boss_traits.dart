import 'dart:math';

import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';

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
typedef CastHitSizeHook = Future<void> Function(StatusEffectService statuses,
    Enemy enemy, EnemyData enemyData, CastHitSize hit);

// A cast hit on an enemy: [raw] after crit, before Armor and resists;
// [landed] after them (before a Shield); its type.
class CastHitSize {
  final int raw;
  final int landed;
  final DamageType damageType;
  // Who cast it (the Rimewyrm's melt thaws the caster).
  final String? casterId;
  const CastHitSize(
      {required this.raw,
      required this.landed,
      required this.damageType,
      this.casterId});
}

// An enemy's defenses as its trait has them now.
typedef DefenseShaper = Future<EnemyData> Function(
    StatusEffectService statuses, String enemyId, EnemyData enemyData);

// After the enemy's attack landed on the player (not missed, redirected
// or Blocked).
typedef HitPlayerHook = Future<void> Function(
    EnemyAttackSchedulingService engine,
    Enemy enemy,
    EnemyData enemyData,
    Encounter encounter,
    EnemyData? Function(Enemy enemy) enemyDataFor);

// After the enemy's attack, however it turned out (its context's [at] is
// when the attack landed).
typedef AfterAttackHook = Future<void> Function(
    BossTraitContext context, EnemyAttackData attack);

// How a reflective enemy throws a cast hit back: [share] of the part
// above [above] of its max health.
class ReflectShare {
  final double share;
  final double above;
  const ReflectShare(this.share, this.above);
}

typedef Reflector = Future<ReflectShare?> Function(
    StatusEffectService statuses, Enemy enemy, EnemyData enemyData);

// The health [enemy] can't be taken below right now (0: none). Damage
// past it is lost (CombatService.resolveDamageAgainstEnemy's floor).
typedef HealthFloor = Future<int> Function(
    StatusEffectService statuses, Enemy enemy, EnemyData enemyData);

// [amount] of [type] just reached the enemy's health (casts, ticks,
// self-firing, redirects, retaliation, reflection).
typedef DamageTakenHook = Future<void> Function(StatusEffectService statuses,
    Enemy enemy, EnemyData enemyData, DamageType type, int amount);

// The hours its next countdown runs for [attack] (the Heart's Heartbeat).
typedef TimerShaper = Future<double> Function(StatusEffectService statuses,
    String enemyId, EnemyData enemyData, EnemyAttackData attack);

// The enemy that takes a single-target cast hit aimed at [target] instead
// (null: none). Not a redirect: the whole cast resolves against it.
typedef Interceptor = Future<Enemy?> Function(
    StatusEffectService statuses, Enemy target, EnemyData targetData);

// Another enemy in the fight just fell ([fallen]); returns whether it
// changed anything shown.
typedef AllyDeathHook = Future<bool> Function(
    BossTraitContext context, Enemy fallen);

// Boss and mini-boss traits that the attack-effect kit can't say (vault:
// Zone Design, "Engine Hooks"): each is code keyed by the name zone data
// gives it. Filled in zone by zone (C8).
class BossTraits {
  // A break's "hook".
  static final Map<String, BreakHook> breakHooks = {
    ..._oldTuskBreaks,
    'callTheGlade': _callTheGlade,
    'guardKneels': _guardKneels,
    'systole': _harden,
    'diastole': _harden,
    'boilOver': _boilOver,
    'crack': _crack,
    'shellCracks': _shellCracks,
    'huntBegins': _huntBegins,
    'deepRises': _deepRises,
    'firstPlateFalls': _firstPlateFalls,
    'heartExposed': _heartExposed,
  };

  // A reflective enemy's reflection now, by trait id (null: none).
  static final Map<String, Reflector> reflectors = {
    'reflective': (_, __, ___) async => reflective,
    'facets': _facets,
    'blackMirror': _blackMirror,
  };

  static Future<ReflectShare?> reflectionFor(
      StatusEffectService statuses, Enemy enemy, EnemyData data) async {
    final reflector = reflectors[data.traitId];
    return reflector == null ? null : reflector(statuses, enemy, data);
  }

  // After a reflection: the Colossus keeps count of what it threw back.
  static Future<void> noteReflected(StatusEffectService statuses, Enemy enemy,
      EnemyData data, int amount) async {
    if (data.traitId != 'blackMirror' || amount <= 0) return;
    final held = (await statuses.getMarker(enemy.id, CombatMarkerType.mirrored))
            ?.stacks ??
        0;
    await statuses.setMarker(enemy.id, CombatMarkerType.mirrored,
        stacks: held + amount);
  }

  // An enemy's trait reacting to a cast hit, by its trait id.
  static final Map<String, CastHitHook> castHitHooks = {
    'riled': _riled,
  };

  // An enemy's standing trait, kept in step with the fight, by trait id.
  static final Map<String, FightHook> fightHooks = {
    'pixieLight': _pixieLight,
    'cauldron': _spillCauldron,
    'stoneSkin': _wearStoneSkin,
    'temper': _ventOnFreeze,
    'regrowingArms': _submerge,
    'rimefrost': _openingRimeShell,
    'deathless': _showDeathless,
  };

  // A tally of what hurt it, by trait id (the Heart's Adaptation).
  static final Map<String, DamageTakenHook> damageTakenHooks = {
    'heartbeat': _tallyHeart,
  };

  // Its countdown's length, by trait id (the Heart's Heartbeat).
  static final Map<String, TimerShaper> timerShapers = {
    'heartbeat': _heartbeatTimer,
  };

  // Who takes a single-target cast hit aimed at an enemy, by trait id
  // (the Eclipsed King's Kingsguard).
  static final Map<String, Interceptor> interceptors = {
    'kingsguard': _kingsguard,
  };

  // A floor under an enemy's health, by trait id (the Hollow Lich).
  static final Map<String, HealthFloor> healthFloors = {
    'deathless': _deathlessFloor,
  };

  static final Map<String, DefenseShaper> defenseShapers = {
    'stoneSkin': _stoneSkinDefenses,
    'temper': _shellDefenses,
    'blackMirror': _exposedHeart,
    'rimefrost': _rimeShellDefenses,
    'heartbeat': _hardenedDefenses,
  };

  static final Map<String, CastHitSizeHook> castHitSizeHooks = {
    'stoneSkin': _chipStoneSkin,
    'temper': _ventOnHit,
    'rimefrost': _meltRimefrost,
  };

  static final Map<String, HitPlayerHook> hitPlayerHooks = {
    'packStone': _packStone,
    'rimefrost': _frostOnHit,
  };

  static final Map<String, AttackShaper> attackShapers = {
    'cauldron': _witchsBrew,
    'temper': _tempered,
    'alphasFury': _alphasFury,
    'blackMirror': _mirrorAttack,
    'heartbeat': _adaptedAttack,
  };

  // An enemy's trait answering another's death, by trait id
  // (resolveFightRules, once per death).
  static final Map<String, AllyDeathHook> allyDeathHooks = {
    'pack': _packLunge,
    'alphasFury': _howlUpKin,
    'regrowingArms': _armFalls,
  };

  static final Map<String, AfterAttackHook> afterAttackHooks = {
    'cauldron': _stirCauldron,
    'temper': _stokeTemper,
    'regrowingArms': _regrowArms,
    'blackMirror': _afterMirrorAttack,
    'heartbeat': _beatFaster,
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

Future<void> _stirCauldron(
    BossTraitContext context, EnemyAttackData attack) async {
  final engine = context.engine;
  final enemy = context.enemy;
  await syncCauldron(engine, enemy, context.enemyData);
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

Future<EnemyData> _stoneSkinDefenses(
    StatusEffectService statuses, String enemyId, EnemyData data) async {
  final live = int.tryParse(
      (await statuses.getMarker(enemyId, CombatMarkerType.stoneSkin))?.refId ??
          '');
  return live == null || live == data.armor ? data : data.copyWith(armor: live);
}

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

Future<void> _chipStoneSkin(StatusEffectService statuses, Enemy enemy,
    EnemyData data, CastHitSize hit) async {
  if (hit.raw < stoneSkinChipAt) return;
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

// Forgeheart (Ember Caverns): Temper. Each of its attacks adds 1 (up to 3,
// shown); each makes its hits +25% (the hit only, never its Burn), rounded
// half to even. An Ice cast hit on it or any cast hit of 20+ after resist
// vents 1 (one per hit); a Freeze vents all. Meltdown deals 30 + 10 per
// Temper instead and spends it all. Its shell makes it Fire-immune until
// Shell Cracks (its 50% break): Fire −50% from then on, and +2 Temper.
const meltdown = 'Meltdown';
const temperHitBonus = 0.25;
const meltdownBase = 30;
const meltdownPerTemper = 10;
const ventAt = 20;
const crackedFireResist = -0.5;

Future<int> temperOf(StatusEffectService statuses, String enemyId) async =>
    (await statuses.getMarker(enemyId, CombatMarkerType.temper))?.stacks ?? 0;

Future<void> _setTemper(
    StatusEffectService statuses, String enemyId, int temper) async {
  final capped = min(temper, CombatMarkerType.temper.maxStacks);
  if (capped <= 0) {
    await statuses.clearMarker(enemyId, CombatMarkerType.temper);
  } else {
    await statuses.setMarker(enemyId, CombatMarkerType.temper, stacks: capped);
  }
}

// Half to even, as Temper's spec says (Dart's round() goes half up).
int roundHalfToEven(double x) {
  final floor = x.floor();
  final diff = x - floor;
  if (diff > 0.5) return floor + 1;
  if (diff < 0.5) return floor;
  return floor.isEven ? floor : floor + 1;
}

Future<EnemyAttackData> _tempered(EnemyAttackSchedulingService engine,
    String enemyId, EnemyData enemyData, EnemyAttackData attack) async {
  final temper =
      await temperOf(engine.combatService.statusEffectService, enemyId);
  if (attack.name == meltdown) {
    return attack.copyWith(damage: meltdownBase + meltdownPerTemper * temper);
  }
  if (temper <= 0) return attack;
  return attack.copyWith(
      damage: roundHalfToEven(attack.damage * (1 + temperHitBonus * temper)));
}

Future<void> _stokeTemper(
    BossTraitContext context, EnemyAttackData attack) async {
  final statuses = context.engine.combatService.statusEffectService;
  final id = context.enemy.id;
  await _setTemper(statuses, id,
      attack.name == meltdown ? 0 : await temperOf(statuses, id) + 1);
}

Future<void> _ventOnHit(StatusEffectService statuses, Enemy enemy,
    EnemyData data, CastHitSize hit) async {
  if (hit.damageType != DamageType.ice && hit.landed < ventAt) return;
  final temper = await temperOf(statuses, enemy.id);
  if (temper > 0) await _setTemper(statuses, enemy.id, temper - 1);
}

Future<bool> _ventOnFreeze(BossTraitContext context) async {
  final statuses = context.engine.combatService.statusEffectService;
  if (!await statuses.isFrozen(context.enemy.id)) return false;
  if (await temperOf(statuses, context.enemy.id) <= 0) return false;
  await _setTemper(statuses, context.enemy.id, 0);
  return true;
}

Future<void> _shellCracks(
    BossTraitContext context, EnemyBreak enemyBreak) async {
  final statuses = context.engine.combatService.statusEffectService;
  await _setTemper(statuses, context.enemy.id,
      await temperOf(statuses, context.enemy.id) + 2);
}

// Fire-immune in its shell (its data), Fire −50% once Shell Cracks fired.
Future<EnemyData> _shellDefenses(
    StatusEffectService statuses, String enemyId, EnemyData data) async {
  if (!await _cracked(statuses, enemyId)) return data;
  return data
      .copyWith(resists: {...data.resists, DamageType.fire: crackedFireResist});
}

// Howling Steppe: Pack (Steppe Jackal, Dire Wolf, Khara). When another
// Pack enemy in the fight falls, this one lunges: its next attack is
// pulled to land within 15 minutes, at +50% (a one-attack Enrage).
const pack = 'pack';
const packLungeWithin = Duration(minutes: 15);
const packLungeEnrage = 50;

Future<bool> _packLunge(BossTraitContext context, Enemy fallen) async {
  if (context.enemyDataFor(fallen)?.traitId != pack) return false;
  final statuses = context.engine.combatService.statusEffectService;
  await context.engine
      .pullWithin(context.enemy.id, packLungeWithin, now: context.at);
  await statuses.setMarker(context.enemy.id, CombatMarkerType.enraged,
      stacks: 1, refId: '$packLungeEnrage');
  return true;
}

// Greymane (Howling Steppe): Alpha's Fury. Each living kin (its
// companions) gives it +25% damage; when one falls it queues Howl after
// the move it's already showing (never over it). Howl's summon is
// limited to 2 a fight in its data.
const alphaPerKin = 0.25;
const howl = 'Howl';

Future<EnemyAttackData> _alphasFury(EnemyAttackSchedulingService engine,
    String enemyId, EnemyData data, EnemyAttackData attack) async {
  final repository = engine.combatService.enemyRepository;
  final enemy = await repository.getEnemyById(enemyId);
  final kin = (await repository.getEnemiesByEncounterId(enemy.encounterId))
      .where((e) =>
          e.id != enemyId &&
          e.currentHealth > 0 &&
          data.companions.contains(e.enemyDataId))
      .length;
  if (kin == 0) return attack;
  return attack.copyWith(
      damage: roundHalfToEven(attack.damage * (1 + alphaPerKin * kin)));
}

Future<bool> _howlUpKin(BossTraitContext context, Enemy fallen) async {
  if (!context.enemyData.companions.contains(fallen.enemyDataId)) {
    return false;
  }
  await context.engine.combatService.statusEffectService
      .setMarker(context.enemy.id, CombatMarkerType.nextMove, refId: howl);
  return true;
}

// Greymane's break, The Hunt Begins: its and every living kin's next
// attack land within 10 minutes (the pack lunges together).
const huntWithin = Duration(minutes: 10);

Future<void> _huntBegins(
    BossTraitContext context, EnemyBreak enemyBreak) async {
  for (final enemy in await context.engine.combatService.enemyRepository
      .getEnemiesByEncounterId(context.encounter.id)) {
    if (enemy.currentHealth <= 0) continue;
    if (enemy.id != context.enemy.id &&
        !context.enemyData.companions.contains(enemy.enemyDataId)) {
      continue;
    }
    await context.engine.pullWithin(enemy.id, huntWithin, now: context.at);
  }
}

// The Kraken (Shattered Coast): Regrowing Arms. While any tentacle (its
// companion) lives it is Submerged: −50% from cast hits
// (StatusEffectService.castTakenBy checks live; this keeps the marker in
// step). A fallen tentacle regrows into its place after the Kraken's next
// attack, unless the tide is low when that attack lands; at most 2
// regrowths a fight (the summons marker). The Deep Rises (its 33% break)
// regrows both at once at full health, outside the limit, but not at low
// tide.
const maxRegrowths = 2;

String? _arm(EnemyData data) =>
    data.companions.isEmpty ? null : data.companions.first;

Future<bool> _submerge(BossTraitContext context) async {
  final arm = _arm(context.enemyData);
  if (arm == null) return false;
  final statuses = context.engine.combatService.statusEffectService;
  final under = context.enemies.any((e) =>
      e.id != context.enemy.id && e.currentHealth > 0 && e.enemyDataId == arm);
  final was =
      await statuses.hasMarker(context.enemy.id, CombatMarkerType.submerged);
  if (under == was) return false;
  if (under) {
    await statuses.setMarker(context.enemy.id, CombatMarkerType.submerged,
        refId: arm);
  } else {
    await statuses.clearMarker(context.enemy.id, CombatMarkerType.submerged);
  }
  return true;
}

Future<bool> _armFalls(BossTraitContext context, Enemy fallen) async {
  if (fallen.enemyDataId != _arm(context.enemyData)) return false;
  final statuses = context.engine.combatService.statusEffectService;
  final pending =
      (await statuses.getMarker(context.enemy.id, CombatMarkerType.regrowth))
              ?.stacks ??
          0;
  await statuses.setMarker(context.enemy.id, CombatMarkerType.regrowth,
      stacks: pending + 1);
  return true;
}

Future<bool> _lowTide(BossTraitContext context) => ZoneModifiers.isLowTide(
    context.engine.zoneModifierId,
    context.engine.combatService.statusEffectService,
    context.engine.characterId,
    context.at);

Future<void> _regrowArms(
    BossTraitContext context, EnemyAttackData attack) async {
  final arm = _arm(context.enemyData);
  if (arm == null) return;
  final statuses = context.engine.combatService.statusEffectService;
  final id = context.enemy.id;
  final pending =
      (await statuses.getMarker(id, CombatMarkerType.regrowth))?.stacks ?? 0;
  if (pending <= 0) return;
  await statuses.clearMarker(id, CombatMarkerType.regrowth);
  // At the ebb the cut arms stay cut.
  if (await _lowTide(context)) return;
  final made =
      (await statuses.getMarker(id, CombatMarkerType.summons))?.stacks ?? 0;
  final count = min(pending, maxRegrowths - made);
  if (count <= 0) return;
  final grown = await context.engine.summon(arm, count, context.encounter,
      context.enemyDataFor, context.random, context.at);
  if (grown > 0) {
    await statuses.setMarker(id, CombatMarkerType.summons,
        stacks: made + grown);
  }
}

Future<void> _deepRises(BossTraitContext context, EnemyBreak enemyBreak) async {
  final arm = _arm(context.enemyData);
  if (arm == null || await _lowTide(context)) return;
  final engine = context.engine;
  final repository = engine.combatService.enemyRepository;
  final fight = await repository.getEnemiesByEncounterId(context.encounter.id);
  var living = 0;
  for (final e in fight) {
    if (e.enemyDataId != arm || e.currentHealth <= 0) continue;
    living++;
    final data = context.enemyDataFor(e);
    if (data != null && e.currentHealth < data.health) {
      await repository.updateEnemy(e.copyWith(currentHealth: data.health));
    }
  }
  final missing = context.enemyData.companions.length - living;
  if (missing > 0) {
    await engine.summon(arm, missing, context.encounter, context.enemyDataFor,
        context.random, context.at);
  }
  // Whatever was waiting to regrow has.
  await engine.combatService.statusEffectService
      .clearMarker(context.enemy.id, CombatMarkerType.regrowth);
}

// Obsidian Depths: reflection. The Prism Sentinel is Reflective (30% of
// the part of a cast hit above 25% of its max health); Geodeheart is too
// while its Facet Shield holds (its only Shield); the Obsidian Colossus's
// Black Mirror reflects 30% above 10%, 15% after its first break and
// nothing after its second. CombatService._reflect lands it.
const reflective = ReflectShare(0.30, 0.25);
const blackMirrorShares = [0.30, 0.15];
const blackMirrorAbove = 0.10;

Future<ReflectShare?> _facets(
    StatusEffectService statuses, Enemy enemy, EnemyData data) async {
  final shield = await statuses.statusEffectRepository
      .getInstance(enemy.id, StatusEffectType.shield);
  return (shield?.magnitude ?? 0) > 0 ? reflective : null;
}

Future<int> _platesFallen(StatusEffectService statuses, String enemyId) async =>
    (await statuses.getMarker(enemyId, CombatMarkerType.breaksFired))?.stacks ??
    0;

Future<ReflectShare?> _blackMirror(
    StatusEffectService statuses, Enemy enemy, EnemyData data) async {
  final fallen = await _platesFallen(statuses, enemy.id);
  if (fallen >= blackMirrorShares.length) return null;
  return ReflectShare(blackMirrorShares[fallen], blackMirrorAbove);
}

// First Plate Falls: its next attack adds everything it has reflected so
// far (the break's own effects Shield it 40).
Future<void> _firstPlateFalls(
    BossTraitContext context, EnemyBreak enemyBreak) async {
  final statuses = context.engine.combatService.statusEffectService;
  final reflected =
      (await statuses.getMarker(context.enemy.id, CombatMarkerType.mirrored))
              ?.stacks ??
          0;
  if (reflected <= 0) return;
  await statuses.setMarker(context.enemy.id, CombatMarkerType.mirrorCharge,
      stacks: reflected);
}

// Heart Exposed: its Armor halves (the defense shaper) and its next 2
// attacks strip your whole Shield.
const heartExposedStrips = 2;

Future<void> _heartExposed(
    BossTraitContext context, EnemyBreak enemyBreak) async {
  await context.engine.combatService.statusEffectService.setMarker(
      context.enemy.id, CombatMarkerType.stripping,
      stacks: heartExposedStrips);
}

Future<EnemyData> _exposedHeart(
    StatusEffectService statuses, String enemyId, EnemyData data) async {
  if (await _platesFallen(statuses, enemyId) < 2) return data;
  return data.copyWith(armor: data.armor ~/ 2);
}

Future<EnemyAttackData> _mirrorAttack(EnemyAttackSchedulingService engine,
    String enemyId, EnemyData data, EnemyAttackData attack) async {
  final statuses = engine.combatService.statusEffectService;
  final charge =
      (await statuses.getMarker(enemyId, CombatMarkerType.mirrorCharge))
              ?.stacks ??
          0;
  final strips = await statuses.hasMarker(enemyId, CombatMarkerType.stripping);
  if (charge <= 0 && !strips) return attack;
  return attack.copyWith(damage: attack.damage + charge, effects: [
    ...attack.effects,
    if (strips)
      const EnemyAttackEffect(kind: EnemyAttackEffectKind.strip, strength: 1),
  ]);
}

Future<void> _afterMirrorAttack(
    BossTraitContext context, EnemyAttackData attack) async {
  final statuses = context.engine.combatService.statusEffectService;
  await statuses.clearMarker(context.enemy.id, CombatMarkerType.mirrorCharge);
  await statuses.spendMarker(context.enemy.id, CombatMarkerType.stripping);
}

// The Rimewyrm (Frostbound Expanse): Rimefrost. Each of its hits that
// lands on you adds 1 Rimefrost (StatusEffectService.addRimefrost: up to
// 5, 10% slower cooldowns each, multiplying with Slow, never below ×0.25).
// Each Fire cast hit on it, or any cast hit of 10% of its max health or
// more after resist, melts 1 (one per hit). It opens each fight in its
// Rime Shell (a Shield of 60 for 8h), and is Ice-immune while any Shield
// holds (otherwise its data's Ice +50%).
const rimeShellAmount = 60;
const rimeShellHours = Duration(hours: 8);
const rimefrostMeltShare = 0.10;

Future<bool> _openingRimeShell(BossTraitContext context) async {
  final statuses = context.engine.combatService.statusEffectService;
  final id = context.enemy.id;
  if (await statuses.hasMarker(id, CombatMarkerType.rimeShell)) return false;
  await statuses.setMarker(id, CombatMarkerType.rimeShell);
  await statuses.applyShield(
      targetId: id,
      encounterId: context.encounter.id,
      magnitude: rimeShellAmount,
      duration: rimeShellHours,
      maxMagnitude: context.enemyData.health,
      now: context.at);
  return true;
}

Future<EnemyData> _rimeShellDefenses(
    StatusEffectService statuses, String enemyId, EnemyData data) async {
  final shield = await statuses.statusEffectRepository
      .getInstance(enemyId, StatusEffectType.shield);
  if ((shield?.magnitude ?? 0) <= 0) return data;
  return data.copyWith(resists: {...data.resists, DamageType.ice: 1.0});
}

Future<void> _frostOnHit(
    EnemyAttackSchedulingService engine,
    Enemy enemy,
    EnemyData enemyData,
    Encounter encounter,
    EnemyData? Function(Enemy enemy) enemyDataFor) async {
  final characterId = engine.characterId;
  if (characterId == null) return;
  await engine.combatService.statusEffectService.addRimefrost(characterId, 1);
}

Future<void> _meltRimefrost(StatusEffectService statuses, Enemy enemy,
    EnemyData data, CastHitSize hit) async {
  final casterId = hit.casterId;
  if (casterId == null) return;
  if (hit.damageType != DamageType.fire &&
      hit.landed < data.health * rimefrostMeltShare) {
    return;
  }
  await statuses.addRimefrost(casterId, -1);
}

// Tomb of Whispers: the Hollow Lich is Deathless. While any of its thralls
// (its companions) stands, it can't drop below its next break's
// threshold (66%, then 33%, then 1 health); damage past it is lost, so its
// breaks come in order and a nuke takes at most a third of it. The floor
// is the threshold's health rounded down, so the break still fires there.
Future<bool> _thrallStands(
    StatusEffectService statuses, Enemy enemy, EnemyData data) async {
  if (data.companions.isEmpty) return false;
  final fight =
      await statuses.enemyRepository.getEnemiesByEncounterId(enemy.encounterId);
  return fight.any((e) =>
      e.id != enemy.id &&
      e.currentHealth > 0 &&
      data.companions.contains(e.enemyDataId));
}

Future<int> _deathlessFloor(
    StatusEffectService statuses, Enemy enemy, EnemyData data) async {
  if (!await _thrallStands(statuses, enemy, data)) return 0;
  final fired =
      (await statuses.getMarker(enemy.id, CombatMarkerType.breaksFired))
              ?.stacks ??
          0;
  if (fired >= data.breaks.length) return 1;
  return max(1, (data.health * data.breaks[fired].at).floor());
}

// The Deathless chip: shown while a thrall stands.
Future<bool> _showDeathless(BossTraitContext context) async {
  final statuses = context.engine.combatService.statusEffectService;
  final id = context.enemy.id;
  final shown = await statuses.hasMarker(id, CombatMarkerType.deathless);
  final stands =
      await _thrallStands(statuses, context.enemy, context.enemyData);
  if (stands == shown) return false;
  if (stands) {
    await statuses.setMarker(id, CombatMarkerType.deathless);
  } else {
    await statuses.clearMarker(id, CombatMarkerType.deathless);
  }
  return true;
}

// Eclipsed Citadel: the Eclipsed King's Kingsguard. While a guard can
// guard, every single-target cast hit aimed at the King is taken by the
// living guard with the most health that isn't Staggered, Frozen or
// Exposed (CombatService.castSkill swaps the target before anything
// resolves, so the whole cast lands on the guard). The Guard Kneels (his
// 33% break) ends it for the fight.
Future<Enemy?> _kingsguard(
    StatusEffectService statuses, Enemy king, EnemyData data) async {
  if (king.currentHealth <= 0 ||
      await statuses.hasMarker(king.id, CombatMarkerType.knelt)) {
    return null;
  }
  Enemy? guard;
  for (final e in await statuses.enemyRepository
      .getEnemiesByEncounterId(king.encounterId)) {
    if (e.id == king.id ||
        e.currentHealth <= 0 ||
        !data.companions.contains(e.enemyDataId)) {
      continue;
    }
    if (await statuses.hasMarker(e.id, CombatMarkerType.staggered) ||
        await statuses.isFrozen(e.id) ||
        await statuses.isExposed(e.id)) {
      continue;
    }
    if (guard == null || e.currentHealth > guard.currentHealth) guard = e;
  }
  return guard;
}

// The Guard Kneels: interception ends, and each living Kingsguard gives
// the King a Shield of 80 (8h) as it kneels.
const kneelShield = 80;

Future<void> _guardKneels(
    BossTraitContext context, EnemyBreak enemyBreak) async {
  final statuses = context.engine.combatService.statusEffectService;
  final king = context.enemy;
  await statuses.setMarker(king.id, CombatMarkerType.knelt);
  final fight = await context.engine.combatService.enemyRepository
      .getEnemiesByEncounterId(context.encounter.id);
  final kneeling = fight
      .where((e) =>
          e.id != king.id &&
          e.currentHealth > 0 &&
          context.enemyData.companions.contains(e.enemyDataId))
      .length;
  if (kneeling == 0) return;
  await statuses.applyShield(
      targetId: king.id,
      encounterId: context.encounter.id,
      magnitude: kneelShield * kneeling,
      duration: const Duration(hours: 8),
      maxMagnitude: context.enemyData.health,
      now: context.at);
}

// Heart of the Abyss: the Heart's Heartbeat and Adaptation.
// Heartbeat: each of its attacks takes 1h off its next countdown (8h, 7h,
// 6h, 5h floor); a break resets the step (not the countdown running).
const heartbeatFloor = 5.0;

Future<double> _heartbeatTimer(StatusEffectService statuses, String enemyId,
    EnemyData data, EnemyAttackData attack) async {
  final steps =
      (await statuses.getMarker(enemyId, CombatMarkerType.heartbeat))?.stacks ??
          0;
  if (steps <= 0) return attack.cooldown;
  return max(min(heartbeatFloor, attack.cooldown), attack.cooldown - steps);
}

Future<void> _beatFaster(
    BossTraitContext context, EnemyAttackData attack) async {
  final statuses = context.engine.combatService.statusEffectService;
  final steps =
      (await statuses.getMarker(context.enemy.id, CombatMarkerType.heartbeat))
              ?.stacks ??
          0;
  await statuses.setMarker(context.enemy.id, CombatMarkerType.heartbeat,
      stacks: steps + 1);
}

// Adaptation: a tally of every damage type that reached its health this
// phase. At each break it hardens against the leader (immune to an
// element, or Armor 300 against Physical; the second replaces the first),
// and its Pulse and Arterial Spray take that type.
const hardenedArmor = 300;

List<int> _tally(CombatMarker? marker) {
  final parts = (marker?.refId ?? '').split(';');
  return [
    for (var i = 0; i < DamageType.values.length; i++)
      i < parts.length ? int.tryParse(parts[i]) ?? 0 : 0
  ];
}

Future<void> _tallyHeart(StatusEffectService statuses, Enemy enemy,
    EnemyData data, DamageType type, int amount) async {
  final tally =
      _tally(await statuses.getMarker(enemy.id, CombatMarkerType.adaptTally));
  tally[type.index] += amount;
  await statuses.setMarker(enemy.id, CombatMarkerType.adaptTally,
      refId: tally.join(';'));
}

// The type it has hardened against, or null.
Future<DamageType?> heartHardened(
    StatusEffectService statuses, String enemyId) async {
  final marker = await statuses.getMarker(enemyId, CombatMarkerType.adapted);
  if (marker == null) return null;
  final index = marker.stacks - 1;
  return index >= 0 && index < DamageType.values.length
      ? DamageType.values[index]
      : null;
}

// What has hurt it most this phase (Physical when nothing has; ties go to
// the earlier type).
DamageType tallyLeader(List<int> tally) {
  var best = 0;
  for (var i = 1; i < tally.length; i++) {
    if (tally[i] > tally[best]) best = i;
  }
  return DamageType.values[best];
}

Future<void> _harden(BossTraitContext context, EnemyBreak enemyBreak) async {
  final statuses = context.engine.combatService.statusEffectService;
  final id = context.enemy.id;
  final leader = tallyLeader(
      _tally(await statuses.getMarker(id, CombatMarkerType.adaptTally)));
  await statuses.setMarker(id, CombatMarkerType.adapted,
      stacks: leader.index + 1);
  await statuses.clearMarker(id, CombatMarkerType.adaptTally);
  await statuses.clearMarker(id, CombatMarkerType.heartbeat);
}

Future<EnemyData> _hardenedDefenses(
    StatusEffectService statuses, String enemyId, EnemyData data) async {
  final type = await heartHardened(statuses, enemyId);
  if (type == null) return data;
  if (type == DamageType.physical) return data.copyWith(armor: hardenedArmor);
  return data.copyWith(resists: {...data.resists, type: 1.0});
}

// Pulse and Arterial Spray take the hardened type; the Spray's rider
// follows it.
const pulse = 'Pulse';
const arterialSpray = 'Arterial Spray';

EnemyAttackEffect sprayRider(DamageType type) {
  switch (type) {
    case DamageType.physical:
      return const EnemyAttackEffect(
          kind: EnemyAttackEffectKind.weakness,
          damageType: DamageType.physical,
          strength: 0.3,
          hours: 8);
    case DamageType.fire:
      return const EnemyAttackEffect(
          kind: EnemyAttackEffectKind.burn, stacks: 1, total: 40, hours: 4);
    case DamageType.ice:
      return const EnemyAttackEffect(
          kind: EnemyAttackEffectKind.slow, hours: 4);
    case DamageType.poison:
      return const EnemyAttackEffect(
          kind: EnemyAttackEffectKind.poison, stacks: 2, total: 60, hours: 8);
  }
}

Future<EnemyAttackData> _adaptedAttack(EnemyAttackSchedulingService engine,
    String enemyId, EnemyData data, EnemyAttackData attack) async {
  if (attack.name != pulse && attack.name != arterialSpray) return attack;
  final type =
      await heartHardened(engine.combatService.statusEffectService, enemyId) ??
          DamageType.physical;
  if (attack.name == pulse) return attack.copyWith(damageType: type);
  return attack.copyWith(damageType: type, effects: [sprayRider(type)]);
}
