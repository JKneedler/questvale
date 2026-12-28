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
    test('Tier I is 15 AP of Fieldlands gold, rounded to 10: about 90', () {
      final fieldlands =
          data.questZones.firstWhere((z) => z.id == 'fieldlands');
      final per15 = QuestService.expectedRun(fieldlands).gold /
          ZoneRewardBudget.expectedApPerRun(fieldlands) *
          15;
      final q = ForgeService.questGold(1, data.questZones);
      expect(q % ForgeService.questGoldRounding, 0);
      expect(q, closeTo(per15, ForgeService.questGoldRounding / 2));
      expect(q, 90);
    });

    test('a tier with no content scales the last one by ×1.5 per tier', () {
      // Every shipped zone is Tier I, so Tier II and III have no runs.
      // Fieldlands' B11 roster pays about 88 gold per 15 AP.
      expect(ForgeService.questGold(2, data.questZones), 130); // ×1.5
      expect(ForgeService.questGold(3, data.questZones), 200); // ×2.25
    });

    test('Q is gold per 15 AP, so a longer run doesn\'t raise it', () {
      final fieldlands =
          data.questZones.firstWhere((z) => z.id == 'fieldlands');
      final longer = fieldlands.copyWith(minFloors: 3, maxFloors: 3);
      final run = QuestService.expectedRun(longer).gold;
      // Three floors pay far more than one 90-gold run...
      expect(run, greaterThan(150));
      // ...but Q stays at what 15 AP of that zone earns.
      final perAp = run / ZoneRewardBudget.expectedApPerRun(longer);
      expect(ForgeService.questGold(1, [longer]),
          closeTo(perAp * 15, ForgeService.questGoldRounding / 2));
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

    test('every two zones step up a tier, and pay that tier\'s shard', () {
      final zones = data.questZones;
      for (var i = 0; i < zones.length; i++) {
        final zone = zones[i];
        expect(zone.tier, i ~/ 2 + 1, reason: zone.id);
        expect(zone.completionMaterialId,
            data.upgradeMaterialForTier(zone.tier)!.id,
            reason: zone.id);
      }
      expect(zones.last.completionMaterialId, 'shadow-shard');
    });

    test('Fieldlands\' completion bonus pays 2–3 Copper Shards', () {
      // 2 per 15 AP over its ~20 AP run (2.67).
      final fieldlands =
          data.questZones.firstWhere((z) => z.id == 'fieldlands');
      expect(fieldlands.completionMaterialId, 'copper-shard');
      expect(fieldlands.completionMinMaterials, 2);
      expect(fieldlands.completionMaxMaterials, 3);
    });

    // Shards are budgeted per AP like gold (vault: Quests/Overview): 2 per
    // 15 AP in a tier's lower zone, ×1.225 per AP in its upper zone, so a
    // clear pays in step with how long the zone's run is.
    test('shards per clear follow each zone\'s run AP', () {
      final step = ZoneRewardBudget.zoneMultiplier(2);
      final zones = data.questZones;
      for (var i = 0; i < zones.length; i++) {
        final zone = zones[i];
        final perAp = 2 / 15 * (i.isOdd ? step : 1);
        final target = perAp * ZoneRewardBudget.expectedApPerRun(zone);
        final average =
            (zone.completionMinMaterials + zone.completionMaxMaterials) / 2;
        expect(average, closeTo(target, 0.3), reason: zone.id);
        expect(zone.completionMaxMaterials - zone.completionMinMaterials,
            lessThanOrEqualTo(1),
            reason: zone.id);
      }
    });
  });
}
