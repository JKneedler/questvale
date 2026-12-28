import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:questvale/services/zone_reward_budget.dart';
import 'package:questvale/data/providers/game_data.dart';

// Hands out a fixed sequence of nextDouble and nextInt values (repeating the
// last), so each roll can be steered.
class _ScriptedRandom implements Random {
  final List<double> doubles;
  final List<int> ints;
  int _d = 0;
  int _i = 0;
  _ScriptedRandom(this.doubles, {this.ints = const [0]});

  @override
  double nextDouble() => doubles[min(_d++, doubles.length - 1)];

  @override
  int nextInt(int max) => min(ints[min(_i++, ints.length - 1)], max - 1);

  @override
  bool nextBool() => false;
}

const _ratTail = MaterialData(
  id: 'rat-tail',
  name: 'Rat Tail',
  rarity: Rarity.common,
  useCases: [],
  image: '',
);

EnemyData _enemy({
  Rarity rarity = Rarity.common,
  int experience = 8,
  int minGold = 0,
  int maxGold = 3,
  double spawnRate = 1,
  List<EnemyDropData> drops = const [],
}) =>
    EnemyData(
      id: 'enemy',
      name: 'Enemy',
      rarity: rarity,
      enemyType: EnemyType.beast,
      experience: experience,
      health: 10,
      minGold: minGold,
      maxGold: maxGold,
      spawnRate: spawnRate,
      attacks: const [],
      drops: drops,
    );

QuestZone _zone({List<EnemyData> enemies = const []}) => QuestZone(
      id: 'zone',
      name: 'Zone',
      requiredLevel: 1,
      maxLevel: 10,
      minFloors: 1,
      maxFloors: 1,
      minEncountersPerFloor: 5,
      maxEncountersPerFloor: 7,
      completionMinGold: 40,
      completionMaxGold: 60,
      completionExp: 120,
      enemies: enemies,
    );

void main() {
  group('applyGainModifiers', () {
    test('scales exp and gold and rounds to the nearest whole number', () {
      final r = RewardService.applyGainModifiers(
        const RolledReward(xp: 15, gold: 7),
        expMultiplier: 1.1,
        goldMultiplier: 1.5,
      );
      expect(r.xp, 17); // 16.5
      expect(r.gold, 11); // 10.5
    });
  });

  group('rollEnemy', () {
    final drops = [
      const EnemyDropData.material(
          material: _ratTail, quantityMin: 1, quantityMax: 2, dropChance: 0.65),
      const EnemyDropData.gear(dropChance: 0.1),
    ];

    test('pays its exp and a gold roll in its range', () {
      final reward = RewardService(random: _ScriptedRandom([0.99], ints: [3]))
          .rollEnemy(_enemy(drops: drops));
      expect(reward.xp, 8);
      expect(reward.gold, 3);
    });

    test('each drop entry is rolled against its own chance', () {
      // Material roll 0.5 < 0.65 hits; gear roll 0.5 >= 0.1 misses.
      final hit = RewardService(random: _ScriptedRandom([0.5], ints: [1]))
          .rollEnemy(_enemy(drops: drops));
      expect(hit.materials,
          [const MaterialAmount(materialId: 'rat-tail', quantity: 2)]);
      expect(hit.gearRarities, isEmpty);

      final miss = RewardService(random: _ScriptedRandom([0.7]))
          .rollEnemy(_enemy(drops: drops));
      expect(miss.materials, isEmpty);
      expect(miss.gearRarities, isEmpty);
    });

    test('gear rarity follows the enemy rarity table', () {
      // Roll order: material (miss), gear chance (hit), rarity roll.
      RewardService service(double rarityRoll) =>
          RewardService(random: _ScriptedRandom([0.9, 0.0, rarityRoll]));

      // Common enemy: 60 / 30 / 10.
      expect(service(0.59).rollEnemy(_enemy(drops: drops)).gearRarities,
          [Rarity.common]);
      expect(service(0.61).rollEnemy(_enemy(drops: drops)).gearRarities,
          [Rarity.uncommon]);
      expect(service(0.95).rollEnemy(_enemy(drops: drops)).gearRarities,
          [Rarity.rare]);

      // Uncommon enemy: 30 / 50 / 20.
      final uncommon = _enemy(rarity: Rarity.uncommon, drops: drops);
      expect(service(0.29).rollEnemy(uncommon).gearRarities, [Rarity.common]);
      expect(service(0.5).rollEnemy(uncommon).gearRarities, [Rarity.uncommon]);
      expect(service(0.85).rollEnemy(uncommon).gearRarities, [Rarity.rare]);
    });
  });

  test('a fight adds its enemies together and stacks materials', () {
    final enemy = _enemy(minGold: 2, maxGold: 2, drops: const [
      EnemyDropData.material(
          material: _ratTail, quantityMin: 1, quantityMax: 1, dropChance: 1),
    ]);
    final reward =
        RewardService(random: _ScriptedRandom([0.0])).rollFight([enemy, enemy]);
    expect(reward.xp, 16);
    expect(reward.gold, 4);
    expect(reward.materials,
        [const MaterialAmount(materialId: 'rat-tail', quantity: 2)]);
  });

  test('a chest pays its rarity gold and one item of its rarity', () {
    final service = RewardService();
    for (final rarity in Rarity.values) {
      final reward = service.rollChest(rarity);
      expect(reward.gold, RewardService.chestGold[rarity]);
      expect(reward.xp, 0);
      expect(reward.gearRarities, [rarity]);
    }
  });

  test('the completion bonus pays the zone exp and a gold roll', () {
    final reward = RewardService(random: _ScriptedRandom([0], ints: [5]))
        .rollCompletionBonus(_zone());
    expect(reward.xp, 120);
    expect(reward.gold, 45);
  });

  test('the completion bonus rolls the zone\'s upgrade materials', () {
    final zone = _zone().copyWith(
        completionMaterialId: 'copper-shard',
        completionMinMaterials: 2,
        completionMaxMaterials: 3);
    // Gold roll first, then the material roll.
    final low = RewardService(random: _ScriptedRandom([0], ints: [0, 0]))
        .rollCompletionBonus(zone);
    final high = RewardService(random: _ScriptedRandom([0], ints: [0, 1]))
        .rollCompletionBonus(zone);
    expect(low.materials,
        const [MaterialAmount(materialId: 'copper-shard', quantity: 2)]);
    expect(high.materials,
        const [MaterialAmount(materialId: 'copper-shard', quantity: 3)]);
  });

  test('a zone with no upgrade material pays none', () {
    final reward = RewardService(random: _ScriptedRandom([0], ints: [0]))
        .rollCompletionBonus(_zone());
    expect(reward.materials, isEmpty);
  });

  test('mergeMaterialAmounts adds up the same material', () {
    expect(
        mergeMaterialAmounts(const [
          MaterialAmount(materialId: 'a', quantity: 1),
          MaterialAmount(materialId: 'b', quantity: 2),
          MaterialAmount(materialId: 'a', quantity: 3),
        ]),
        const [
          MaterialAmount(materialId: 'a', quantity: 4),
          MaterialAmount(materialId: 'b', quantity: 2),
        ]);
  });

  // The shipped data: Fieldlands should pay about its budget of 16 exp and
  // 6 gold per AP over its ~20 AP run, boss included (vault: Level Base
  // Values; Combat Formulas, AP per Run).
  test('Fieldlands pays about its budget per AP', () {
    final fieldlands = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    ).questZones.first;
    final ap = ZoneRewardBudget.expectedApPerRun(fieldlands);
    final expected = QuestService.expectedRun(fieldlands);
    expect(expected.xp / ap, closeTo(16, 1.6));
    expect(expected.gold / ap, closeTo(6, 0.6));
    // The enemies' gear chances over 4 fights (1% per health, B11), the
    // boss's guaranteed item and 0.6 chests.
    expect(expected.items, closeTo(2.55, 0.1));
  });
}
