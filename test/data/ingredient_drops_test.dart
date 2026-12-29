import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:questvale/services/run_shape.dart';
import 'package:questvale/services/zone_reward_budget.dart';

// Brewing ingredients (vault: Potions/Overview, "Ingredient economy"; C3):
// each zone's herb and its normal enemies' parts, in the shipped data.
void main() {
  final gameData = GameData.fromJson(
    materialsJson:
        jsonDecode(File('data/materials.json').readAsStringSync()) as List,
    questZonesJson:
        jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
  );
  final zones = gameData.questZones;

  List<EnemyDropData> materialDrops(EnemyData e) =>
      e.drops.where((d) => d.kind == DropKind.material).toList();

  test('every zone has its own herb, an alchemy material', () {
    final herbs = <String>{};
    for (final zone in zones) {
      expect(zone.herbId, isNotNull, reason: zone.id);
      final herb = gameData.materialById(zone.herbId!);
      expect(herb, isNotNull, reason: zone.id);
      expect(herb!.useCases, contains(DropItemUseCase.alchemy));
      herbs.add(zone.herbId!);
    }
    expect(herbs, hasLength(12));
  });

  test('normal enemies: the herb at 30%, their own part at 20%', () {
    final parts = <String>{};
    for (final zone in zones) {
      for (final enemy in zone.normalEnemies.where((e) => e.spawnRate > 0)) {
        final why = '${zone.id} ${enemy.id}';
        final drops = materialDrops(enemy);
        expect(drops, hasLength(2), reason: why);
        final herb = drops.singleWhere((d) => d.material!.id == zone.herbId);
        expect(herb.dropChance, 0.3, reason: why);
        expect(herb.quantityMin, 1);
        final part = drops.singleWhere((d) => d.material!.id != zone.herbId);
        expect(part.dropChance, 0.2, reason: why);
        expect(parts.add(part.material!.id), isTrue,
            reason: '$why shares a part');
      }
    }
  });

  test('an Elite doubles both', () {
    final enemy = zones.first.normalEnemies.first;
    final elite = enemy.asElite();
    expect([for (final d in materialDrops(elite)) d.dropChance], [0.6, 0.4]);
  });

  test('bosses give herbs by room weight; companions and parts none', () {
    for (final zone in zones) {
      final mini = zone.miniBoss;
      final boss = zone.boss;
      void check(EnemyData e, double weight) {
        final drops = materialDrops(e);
        expect(drops, hasLength(1), reason: e.id);
        expect(drops.single.material!.id, zone.herbId);
        expect(drops.single.dropChance, 1.0);
        expect(
            (drops.single.quantityMin + drops.single.quantityMax) / 2, weight,
            reason: e.id);
      }

      if (mini != null) {
        check(mini, ZoneRewardBudget.miniBossRoomWeight(zone.tier));
      }
      if (boss != null) check(boss, ZoneRewardBudget.bossRoomWeight(zone.tier));
      for (final e
          in zone.enemies.where((e) => e.role == EnemyRole.companion)) {
        expect(materialDrops(e), isEmpty, reason: e.id);
      }
    }
  });

  test('herbs follow AP: about 0.3 per AP in every zone', () {
    for (final zone in zones) {
      final shape = RunShape.expected(zone);
      final run = RewardService.expectedRun(zone,
          shape: shape,
          enemyCountWeights: QuestService.enemyCountWeights,
          chestRarityWeights: QuestService.chestRarityWeights);
      final perAp =
          run.materials[zone.herbId]! / ZoneRewardBudget.expectedApPerRun(zone);
      expect(perAp, inInclusiveRange(0.27, 0.36), reason: zone.id);
    }
  });
}
