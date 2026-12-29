import 'dart:math';

import 'package:collection/collection.dart';

import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:questvale/services/run_shape.dart';
import 'package:questvale/services/zone_modifiers.dart';

// Each zone's reward budget per AP spent there (vault:
// 07_Balance_and_Formulas/Level Base Values.md, Zone Rewards). Fieldlands is
// the anchor; every zone after it is ×√1.5, so ×1.5 per tier — the same step
// as gear's tier scaling. The level curve (LevelingService.expForLevel)
// reads expPerAp too, so both stay on one formula.
//
// Kept in code rather than data/balance.json: the level curve is pure static
// math with no GameData to hand, and the numbers are design constants, not
// tuning knobs that change without a vault decision.
class ZoneRewardBudget {
  static const double baseExpPerAp = 16;
  static const double baseGoldPerAp = 6;
  static const double stepPerTier = 1.5;

  // Share of a run's budget paid as the quest completion bonus, set by
  // Fieldlands' first bonus (120 exp, 40–60 gold) over the 15-AP run it was
  // sized for (vault: Level Base Values, "Completion bonus per zone"). Every
  // zone keeps this share of its own run's budget, however long the run;
  // its enemies (and chests, for gold) pay the rest.
  static const double completionExpShare = 120 / (16 * 15);
  static const double completionGoldShare = 50 / (6 * 15);

  // A fight costs about the same AP at every level (vault: Combat Formulas,
  // AP per Run), so a run's AP follows its rooms, weighted by kind: a fight
  // is one room's worth; chests, Shrines, Campfires
  // and Stranded Merchants cost nothing.
  // Boss rooms step up by tier (decided 2026-12-28, B11, replacing C6's
  // fixed 2 / 4): a mini-boss room weighs 2 + 0.5 per tier above I, a
  // final boss room twice that.
  static const double apPerRoom = 2.5;
  static const double miniBossBaseWeight = 2;
  static const double miniBossWeightPerTier = 0.5;

  static double miniBossRoomWeight(int tier) =>
      miniBossBaseWeight + miniBossWeightPerTier * (tier - 1);
  static double bossRoomWeight(int tier) => 2 * miniBossRoomWeight(tier);

  // The AP a typical full run of [zone] costs, planned as if the zone has
  // its mini-boss and boss (every zone gets them), so a zone's budget
  // doesn't move when its bosses are written.
  static double expectedApPerRun(QuestZone zone) =>
      expectedFightRoomsPerRun(zone) * apPerRoom;

  // A run's rooms in fights' worth: each normal fight one, each boss room
  // its weight.
  static double expectedFightRoomsPerRun(QuestZone zone) {
    final shape = RunShape.expected(zone, assumeBosses: true);
    final fightHealth = averageFightHealth(zone);
    return shape.fights +
        shape.miniBossRooms * miniBossRoomWeight(zone.tier) +
        shape.bossRooms * bossRoomWeight(zone.tier) +
        (fightHealth <= 0 ? 0 : expectedSummonHealthPerRun(zone) / fightHealth);
  }

  // ---- Summons cost AP and pay nothing (vault: Combat Formulas, AP per
  // Run; decided 2026-12-29, QUES-40), so a run's AP counts their health
  // at the zone's rate (÷ the average fight health, × apPerRoom), never
  // the health that pays. Every summoning source counts once per fight it
  // can happen in, at its count, within its limit and the fight's cap:
  // a boss's or mini-boss's summoning move (a mini-boss's return moves only
  // on the floors that have them), a normal enemy's once per fight it's
  // in, and a break's summons, the Kraken's Deep Rises included. Left out:
  // the Kraken's regrowth after attacks (tide), Call the Glade (it heals
  // when no pixie has fallen) and raises (the Tomb's fight multiplier).

  // The summoned health a full run is expected to hold.
  static double expectedSummonHealthPerRun(QuestZone zone) {
    final shape = RunShape.expected(zone, assumeBosses: true);
    var total = shape.fights * normalFightSummonHealth(zone);
    final miniBoss = zone.miniBoss;
    if (miniBoss != null) {
      total += shape.miniBossRooms * movesSummonHealth(zone, miniBoss.attacks);
      // The nth return (1-based) is in its kit from floor n + 1 on, and
      // the last floor holds the final boss instead: over the zone's
      // floor counts (each equally likely), its fights number
      // max(0, floors − 1 − n).
      final floorCounts = zone.maxFloors - zone.minFloors + 1;
      for (var i = 0; i < miniBoss.returns.length; i++) {
        var fights = 0;
        for (var f = zone.minFloors; f <= zone.maxFloors; f++) {
          fights += max(0, f - 2 - i);
        }
        total += fights /
            floorCounts *
            movesSummonHealth(zone, [miniBoss.returns[i]]);
      }
    }
    final boss = zone.boss;
    if (boss != null) {
      total += shape.bossRooms *
          (movesSummonHealth(zone, boss.attacks) +
              breaksSummonHealth(zone, boss));
    }
    return total;
  }

  // A normal fight's expected summoned health: each summoner's moves once
  // for every fight it's in, weighted by its chance to be in one.
  static double normalFightSummonHealth(QuestZone zone) {
    final normal = zone.normalEnemies;
    if (normal.isEmpty) return 0;
    final spawnTotal = normal.fold<double>(0, (a, e) => a + e.spawnRate);
    const weights = QuestService.enemyCountWeights;
    final countTotal = weights.values.fold<int>(0, (a, b) => a + b);
    var total = 0.0;
    for (final enemy in normal) {
      final health = movesSummonHealth(zone, enemy.attacks);
      if (health <= 0) continue;
      final p =
          spawnTotal <= 0 ? 1 / normal.length : enemy.spawnRate / spawnTotal;
      final present = weights.entries.fold<double>(
              0, (a, e) => a + e.value * (1 - pow(1 - p, e.key))) /
          countTotal;
      total += present * health;
    }
    return total;
  }

  // What [moves]' summons add once each: count (within its limit and the
  // room the fight has besides its summoner) × chance × the summon's health.
  static double movesSummonHealth(
          QuestZone zone, List<EnemyAttackData> moves) =>
      moves.fold<double>(
          0, (a, move) => a + effectsSummonHealth(zone, move.effects));

  static double effectsSummonHealth(
      QuestZone zone, List<EnemyAttackEffect> effects) {
    var total = 0.0;
    for (final effect in effects) {
      if (effect.kind != EnemyAttackEffectKind.summon) continue;
      final summoned =
          zone.enemies.firstWhereOrNull((e) => e.id == effect.enemy);
      if (summoned == null) continue;
      var count =
          min(effect.count, EnemyAttackSchedulingService.maxEnemiesInFight - 1);
      if (effect.limit > 0) count = min(count, effect.limit);
      total += count * effect.chance * summoned.health;
    }
    return total;
  }

  // A final boss's breaks: their summon effects, plus the Kraken's Deep
  // Rises, which brings back both arms (planned as both cut by then).
  static double breaksSummonHealth(QuestZone zone, EnemyData boss) {
    var total = 0.0;
    for (final enemyBreak in boss.breaks) {
      total += effectsSummonHealth(zone, enemyBreak.effects);
      if (enemyBreak.hook == deepRisesHook && boss.companions.isNotEmpty) {
        final arm =
            zone.enemies.firstWhereOrNull((e) => e.id == boss.companions.first);
        total += boss.companions.length * (arm?.health ?? 0);
      }
    }
    return total;
  }

  static const deepRisesHook = 'deepRises';

  // ×1.5 per tier, two zones per tier. `zone` is 1-based (Fieldlands = 1).
  static double zoneMultiplier(int zone) =>
      pow(stepPerTier, (zone - 1) / 2).toDouble();

  static double expPerAp(int zone) => baseExpPerAp * zoneMultiplier(zone);
  static double goldPerAp(int zone) => baseGoldPerAp * zoneMultiplier(zone);

  // A run's whole budget for [zone] (1-based) when it costs [apPerRun] AP.
  static double expPerRun(int zone, double apPerRun) =>
      expPerAp(zone) * apPerRun;
  static double goldPerRun(int zone, double apPerRun) =>
      goldPerAp(zone) * apPerRun;

  // What a full run's enemies should pay: the run's budget minus the
  // completion bonus. Enemy gold also covers chest gold.
  static double enemyExpPerRun(int zone, double apPerRun) =>
      expPerRun(zone, apPerRun) * (1 - completionExpShare);
  static double enemyGoldPerRun(int zone, double apPerRun) =>
      goldPerRun(zone, apPerRun) * (1 - completionGoldShare);

  // ---- Rewards follow health (vault: Combat Formulas, Enemy Scaling;
  // Equipment/Overview, "Gear chance follows health"; decided 2026-12-28,
  // B11). Every enemy pays the same per point of health in its zone, so
  // every AP spent pays the same in any fight.

  // A normal fight's expected enemy health, counting what rises again
  // (Tomb of Whispers' Mindless dead: ×1.25). A boss room's health is its
  // weight × this.
  static double averageFightHealth(QuestZone zone) =>
      paidFightHealth(zone) *
      ZoneModifiers.fightHealthMultiplier(zone.modifier?.id);

  // A normal fight's paid health: the spawn-weighted average normal enemy
  // × the expected number of enemies per fight (first lives only; a risen
  // enemy pays nothing again).
  static double paidFightHealth(QuestZone zone) {
    final normal = zone.normalEnemies;
    if (normal.isEmpty) return 0;
    final spawnTotal = normal.fold<double>(0, (a, e) => a + e.spawnRate);
    // An enemy that splits on death counts its fragment too (the Hollow
    // Echo; both pay).
    double health(EnemyData e) {
      final into = e.splitsInto;
      final split = into == null
          ? null
          : zone.enemies.firstWhereOrNull((x) => x.id == into);
      return (e.health + (split?.health ?? 0)).toDouble();
    }

    final perEnemy = spawnTotal <= 0
        ? normal.fold<double>(0, (a, e) => a + health(e)) / normal.length
        : normal.fold<double>(0, (a, e) => a + e.spawnRate * health(e)) /
            spawnTotal;
    return perEnemy * enemiesPerFight;
  }

  static double get enemiesPerFight {
    const weights = QuestService.enemyCountWeights;
    final total = weights.values.fold<int>(0, (a, b) => a + b);
    return weights.entries.fold<double>(0, (a, e) => a + e.key * e.value) /
        total;
  }

  // The paid enemy health a full run holds: normal fights at their paid
  // health, boss rooms at their weight × the fight health (Elites' extra
  // health and summons are left out: summons pay nothing; their cost is in
  // expectedApPerRun instead). Rewards per
  // health point divide by this, so the run pays its budget exactly.
  static double expectedEnemyHealthPerRun(QuestZone zone) {
    final shape = RunShape.expected(zone, assumeBosses: true);
    final bossWeights = shape.miniBossRooms * miniBossRoomWeight(zone.tier) +
        shape.bossRooms * bossRoomWeight(zone.tier);
    return shape.fights * paidFightHealth(zone) +
        bossWeights * averageFightHealth(zone);
  }

  // The gold a run's chests pay on average, which comes out of the
  // enemies' share.
  static double expectedChestGoldPerRun(QuestZone zone) {
    const weights = QuestService.chestRarityWeights;
    final total = weights.values.fold<int>(0, (a, b) => a + b);
    final average = weights.entries.fold<double>(
            0, (a, e) => a + RewardService.chestGold[e.key]! * e.value) /
        total;
    return RunShape.expected(zone, assumeBosses: true).chests * average;
  }

  // Exp and gold per point of enemy health in [zone] (1-based [zoneNumber]).
  static double expPerHealth(int zoneNumber, QuestZone zone) {
    final health = expectedEnemyHealthPerRun(zone);
    if (health <= 0) return 0;
    return enemyExpPerRun(zoneNumber, expectedApPerRun(zone)) / health;
  }

  static double goldPerHealth(int zoneNumber, QuestZone zone) {
    final health = expectedEnemyHealthPerRun(zone);
    if (health <= 0) return 0;
    return (enemyGoldPerRun(zoneNumber, expectedApPerRun(zone)) -
            expectedChestGoldPerRun(zone)) /
        health;
  }

  // The health an enemy is paid on: its own for a normal enemy, its room's
  // weight × the zone's average fight health for a mini-boss or boss
  // (their listed health is lower: sustain counts inside the weight).
  static double paidHealth(QuestZone zone, EnemyData enemy) {
    switch (enemy.role) {
      case EnemyRole.miniBoss:
        return miniBossRoomWeight(zone.tier) * averageFightHealth(zone);
      case EnemyRole.boss:
        return bossRoomWeight(zone.tier) * averageFightHealth(zone);
      default:
        return enemy.health.toDouble();
    }
  }

  // What [enemy] should pay: exp, and the average of its gold range.
  static double expFor(int zoneNumber, QuestZone zone, EnemyData enemy) =>
      paidHealth(zone, enemy) * expPerHealth(zoneNumber, zone);
  static double goldFor(int zoneNumber, QuestZone zone, EnemyData enemy) =>
      paidHealth(zone, enemy) * goldPerHealth(zoneNumber, zone);

  // A normal enemy's chance to drop an item: 1% per point of its
  // Fieldlands-equivalent health (its health ÷ the zone step), ×1.25 for
  // an Uncommon. (An Elite's doubles in EnemyData.asElite.)
  static const double gearChancePerHealth = 0.01;
  static const double uncommonGearChanceMultiplier = 1.25;

  static double gearChanceFor(int zoneNumber, EnemyData enemy) {
    final rarity =
        enemy.rarity == Rarity.uncommon ? uncommonGearChanceMultiplier : 1.0;
    return gearChancePerHealth *
        enemy.health /
        zoneMultiplier(zoneNumber) *
        rarity;
  }
}
