import 'dart:math';

import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/run_shape.dart';

/// What an encounter (or the completion bonus) pays, before any gear is
/// built: [gearRarities] holds one rarity per item to make.
class RolledReward {
  final int xp;
  final int gold;
  final List<MaterialAmount> materials;
  final List<Rarity> gearRarities;

  const RolledReward({
    this.xp = 0,
    this.gold = 0,
    this.materials = const [],
    this.gearRarities = const [],
  });
}

/// The expected pay of one run of a zone, for the Quest Board.
class ExpectedRunReward {
  final double xp;
  final double gold;
  final double items;

  const ExpectedRunReward(
      {required this.xp, required this.gold, required this.items});
}

/// Quest reward rules (vault: Quests/Overview, "Completion Bonus and Chest
/// Gold"; Equipment/Overview, "Gear Drops"; Fieldlands' numbers in
/// Zones/01-Fieldlands). Pure, with an injectable Random, so it's unit
/// testable without a database.
class RewardService {
  final Random random;

  RewardService({Random? random}) : random = random ?? Random();

  // Gold in a chest, by the chest's rarity. Chests give no exp.
  static const Map<Rarity, int> chestGold = {
    Rarity.common: 5,
    Rarity.uncommon: 10,
    Rarity.rare: 15,
    Rarity.epic: 25,
    Rarity.legendary: 40,
  };

  // The rarity of gear an enemy drops follows the enemy's own rarity. Only
  // Common and Uncommon enemies exist so far; rarer enemies fall back to
  // the Uncommon table until their content sets their own.
  static const Map<Rarity, Map<Rarity, int>> gearRarityWeightsByEnemyRarity = {
    Rarity.common: {Rarity.common: 60, Rarity.uncommon: 30, Rarity.rare: 10},
    Rarity.uncommon: {Rarity.common: 30, Rarity.uncommon: 50, Rarity.rare: 20},
  };

  static Map<Rarity, int> gearRarityWeightsFor(Rarity enemyRarity) =>
      gearRarityWeightsByEnemyRarity[enemyRarity] ??
      gearRarityWeightsByEnemyRarity[Rarity.uncommon]!;

  int _between(int min, int max) =>
      max <= min ? min : min + random.nextInt(max - min + 1);

  T _weighted<T>(Map<T, num> weights) {
    final total = weights.values.fold<num>(0, (a, b) => a + b);
    var roll = random.nextDouble() * total;
    for (final entry in weights.entries) {
      if (roll < entry.value) return entry.key;
      roll -= entry.value;
    }
    return weights.keys.last;
  }

  /// One beaten enemy: its exp, a gold roll in its range, and each drop
  /// table entry rolled on its own.
  RolledReward rollEnemy(EnemyData enemy) {
    final materials = <MaterialAmount>[];
    final gear = <Rarity>[];
    for (final drop in enemy.drops) {
      if (random.nextDouble() >= drop.dropChance) continue;
      switch (drop.kind) {
        case DropKind.material:
          materials.add(MaterialAmount(
            materialId: drop.material!.id,
            quantity: _between(drop.quantityMin, drop.quantityMax),
          ));
          break;
        case DropKind.gear:
          gear.add(_weighted(gearRarityWeightsFor(enemy.rarity)));
          break;
      }
    }
    return RolledReward(
      xp: enemy.experience,
      gold: _between(enemy.minGold, enemy.maxGold),
      materials: materials,
      gearRarities: gear,
    );
  }

  /// A won fight: every enemy in it, added together.
  RolledReward rollFight(List<EnemyData> enemies) {
    final rolls = [for (final enemy in enemies) rollEnemy(enemy)];
    return RolledReward(
      xp: rolls.fold(0, (sum, r) => sum + r.xp),
      gold: rolls.fold(0, (sum, r) => sum + r.gold),
      materials: mergeMaterialAmounts(rolls.expand((r) => r.materials)),
      gearRarities: [for (final r in rolls) ...r.gearRarities],
    );
  }

  /// Gear's Exp Gain and Gold Gain modifiers ([expMultiplier] and
  /// [goldMultiplier], 1.0 = none) applied to a roll, rounded to the
  /// nearest whole number. Applied wherever a roll becomes a reward, so
  /// the shown reward and what's paid match.
  static RolledReward applyGainModifiers(
    RolledReward rolled, {
    required double expMultiplier,
    required double goldMultiplier,
  }) =>
      RolledReward(
        xp: (rolled.xp * expMultiplier).round(),
        gold: (rolled.gold * goldMultiplier).round(),
        materials: rolled.materials,
        gearRarities: rolled.gearRarities,
      );

  /// A chest: its gold and one item of its own rarity.
  RolledReward rollChest(Rarity rarity) =>
      RolledReward(gold: chestGold[rarity]!, gearRarities: [rarity]);

  /// The completion bonus for clearing a zone's last room.
  RolledReward rollCompletionBonus(QuestZone zone) => RolledReward(
        xp: zone.completionExp,
        gold: _between(zone.completionMinGold, zone.completionMaxGold),
        materials: [
          if (zone.completionMaterialId != null &&
              zone.completionMaxMaterials > 0)
            MaterialAmount(
              materialId: zone.completionMaterialId!,
              quantity: _between(
                  zone.completionMinMaterials, zone.completionMaxMaterials),
            ),
        ],
      );

  static double _weightedAverage<T>(Map<T, num> weights, double Function(T) f) {
    final total = weights.values.fold<num>(0, (a, b) => a + b);
    if (total <= 0) return 0;
    return weights.entries
            .fold<double>(0, (sum, e) => sum + e.value * f(e.key)) /
        total;
  }

  /// What a run of [zone] pays on average if it's completed, from the same
  /// numbers the rolls use, so the Forge's Q stays true when they're
  /// retuned. [shape] is the run's rooms by kind; [enemyCountWeights] and
  /// [chestRarityWeights] are QuestService's structure numbers.
  static ExpectedRunReward expectedRun(
    QuestZone zone, {
    required RunShape shape,
    required Map<int, int> enemyCountWeights,
    required Map<Rarity, int> chestRarityWeights,
  }) {
    final enemiesPerFight =
        _weightedAverage<int>(enemyCountWeights, (n) => n.toDouble());
    final normal = zone.normalEnemies;
    final spawn = {for (final e in normal) e: e.spawnRate};
    final allZero = spawn.values.every((w) => w <= 0);
    final weights = allZero ? {for (final e in normal) e: 1.0} : spawn;
    // An enemy that splits on death pays its fragment's share too (the
    // Hollow Echo).
    double withSplit(EnemyData e, double Function(EnemyData) f) {
      final into = e.splitsInto;
      if (into == null) return f(e);
      final split = zone.enemies.where((x) => x.id == into);
      return f(e) + (split.isEmpty ? 0 : f(split.first));
    }

    double perEnemy(double Function(EnemyData) f) => normal.isEmpty
        ? 0
        : _weightedAverage<EnemyData>(weights, (e) => withSplit(e, f));
    double gearChance(EnemyData e) => e.drops
        .where((d) => d.kind == DropKind.gear)
        .fold<double>(0, (sum, d) => sum + d.dropChance);

    final enemies = shape.fights * enemiesPerFight;
    final chestGoldAverage = _weightedAverage<Rarity>(
        chestRarityWeights, (r) => chestGold[r]!.toDouble());

    // A boss room pays its boss's own exp, gold and drops, plus one
    // guaranteed item.
    double bosses(double Function(EnemyData) f) =>
        (zone.miniBoss == null ? 0 : shape.miniBossRooms * f(zone.miniBoss!)) +
        (zone.boss == null ? 0 : shape.bossRooms * f(zone.boss!));

    return ExpectedRunReward(
      xp: enemies * perEnemy((e) => e.experience.toDouble()) +
          bosses((e) => e.experience.toDouble()) +
          zone.completionExp,
      gold: enemies * perEnemy((e) => (e.minGold + e.maxGold) / 2) +
          bosses((e) => (e.minGold + e.maxGold) / 2) +
          shape.chests * chestGoldAverage +
          (zone.completionMinGold + zone.completionMaxGold) / 2,
      items: enemies * perEnemy(gearChance) +
          bosses((e) => gearChance(e) + 1) +
          shape.chests,
    );
  }
}
