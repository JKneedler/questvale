import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/services/zone_reward_budget.dart';

// The shipped catalogue and zones.
GameData _shippedData() => GameData.fromJson(
      materialsJson: jsonDecode(File('data/materials.json').readAsStringSync())
          as List<dynamic>,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync())
              as List<dynamic>,
    );

Equipment _item(Rarity rarity, {int tier = 1}) => Equipment(
      id: 'item',
      characterId: 'character',
      rarity: rarity,
      type: EquipmentType.staff,
      tier: tier,
      attackPower: 6,
      damageType: DamageType.physical,
      armorValue: 0,
      statModifiers: const [],
    );

void main() {
  final data = _shippedData();

  group('Rarity costs', () {
    test('gold doubles each step in Q, materials are twice that', () {
      expect(Rarity.common.raiseRarityGoldCost(90), 90);
      expect(Rarity.uncommon.raiseRarityGoldCost(90), 180);
      expect(Rarity.rare.raiseRarityGoldCost(90), 360);
      expect(Rarity.epic.raiseRarityGoldCost(90), 720);
      expect([for (final r in Rarity.values) r.raiseRarityMaterialCost],
          [2, 4, 8, 16, null]);
    });

    test('Legendary can\'t be raised', () {
      expect(Rarity.legendary.raiseRarityGoldCost(90), isNull);
      expect(Rarity.legendary.raiseRarityQuests, isNull);
    });
  });

  group('questGold (Q)', () {
    test('Tier I is one Fieldlands run, rounded to 10: about 90', () {
      final fieldlands =
          data.questZones.firstWhere((z) => z.id == 'fieldlands');
      final run = QuestService.expectedRun(fieldlands).gold;
      final q = ForgeService.questGold(1, data.questZones);
      expect(q % ForgeService.questGoldRounding, 0);
      expect(q, closeTo(run, ForgeService.questGoldRounding / 2));
      expect(q, 90);
    });

    test('a tier with no content scales the last one by ×1.5 per tier', () {
      // Every shipped zone is Tier I, so Tier II and III have no runs.
      expect(ForgeService.questGold(2, data.questZones), 130); // 88.6 × 1.5
      expect(ForgeService.questGold(3, data.questZones), 200); // 88.6 × 2.25
    });

    test('zones with no enemies are skipped', () {
      final withEmpty = [
        ...data.questZones,
        QuestZone(
          id: 'empty',
          name: 'Empty',
          requiredLevel: 1,
          maxLevel: 10,
          minFloors: 1,
          maxFloors: 1,
          minEncountersPerFloor: 1,
          maxEncountersPerFloor: 1,
          completionMinGold: 1000,
          completionMaxGold: 1000,
          completionExp: 0,
        ),
      ];
      expect(ForgeService.questGold(1, withEmpty), 90);
    });

    test('no zones at all gives 0', () {
      expect(ForgeService.questGold(1, const []), 0);
    });
  });

  group('raiseRarityCost', () {
    ForgeCost? costOf(Equipment e) => ForgeService.raiseRarityCost(e,
        zones: data.questZones, materials: data.materials);

    test('Common → Uncommon at Tier I: 90 gold and 2 Copper Shard', () {
      final cost = costOf(_item(Rarity.common))!;
      expect(cost.gold, 90);
      expect(cost.material?.id, 'copper-shard');
      expect(cost.materialCount, 2);
    });

    test('Epic → Legendary: 720 gold and 16', () {
      final cost = costOf(_item(Rarity.epic))!;
      expect(cost.gold, 720);
      expect(cost.materialCount, 16);
    });

    test('uses the item\'s own tier\'s material', () {
      expect(
          costOf(_item(Rarity.common, tier: 2))!.material?.id, 'granite-shard');
      expect(
          costOf(_item(Rarity.common, tier: 6))!.material?.id, 'shadow-shard');
    });

    test('a Legendary has no cost', () {
      expect(costOf(_item(Rarity.legendary)), isNull);
    });
  });

  group('upgrade materials in the shipped data', () {
    test('one per tier, I to VI', () {
      for (var tier = 1; tier <= 6; tier++) {
        expect(data.upgradeMaterialForTier(tier), isNotNull,
            reason: 'tier $tier');
      }
      expect(data.upgradeMaterialForTier(1)!.name, 'Copper Shard');
    });

    test('Fieldlands\' completion bonus pays 2 Copper Shards', () {
      final fieldlands =
          data.questZones.firstWhere((z) => z.id == 'fieldlands');
      expect(fieldlands.completionMaterialId, 'copper-shard');
      expect(fieldlands.completionMinMaterials, 2);
      expect(fieldlands.completionMaxMaterials, 2);
    });

    // Shards are budgeted per AP like gold (vault: Quests/Overview): every
    // run costs about the same AP, so the upper zone of a tier pays about
    // ×1.225 the lower zone's shards, and never fewer.
    test('the upper zone of each tier pays about ×1.225 the shards', () {
      final step = ZoneRewardBudget.zoneMultiplier(2);
      double average(QuestZone z) =>
          (z.completionMinMaterials + z.completionMaxMaterials) / 2;
      final zones = data.questZones;
      expect(zones.length.isEven, isTrue);
      for (var i = 0; i < zones.length; i += 2) {
        final lower = zones[i];
        final upper = zones[i + 1];
        expect(average(lower), 2, reason: lower.id);
        expect(average(upper), greaterThan(average(lower)), reason: upper.id);
        expect(average(upper), closeTo(average(lower) * step, 0.1),
            reason: upper.id);
      }
    });
  });
}
