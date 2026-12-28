import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/services/zone_reward_budget.dart';

/// What one Forge action costs: gold, plus [materialCount] of [material].
class ForgeCost {
  final int gold;
  // Null only if the catalogue has no upgrade material for the tier.
  final MaterialData? material;
  final int materialCount;

  const ForgeCost({
    required this.gold,
    required this.material,
    required this.materialCount,
  });

  @override
  String toString() =>
      'ForgeCost(gold: $gold, material: ${material?.id}, materialCount: $materialCount)';
}

/// Forge prices (vault: Equipment/Forge, "Cost to Forge"). Pure, so it's
/// unit testable without a database.
class ForgeService {
  // The highest gear tier (vault: Tiers, six tiers). Raise Tier stops here.
  static const int maxTier = 6;

  // Raise Tier's base price before the rarity multiplier (vault:
  // Equipment/Forge, "Raise Tier"): 6 Q and 10 materials of the target
  // tier.
  static const int raiseTierQuests = 6;
  static const int raiseTierMaterials = 10;

  // Q is rounded to this, so prices read as round numbers (90, 180, …).
  static const int questGoldRounding = 10;

  // Zone gold rises ×1.5 per tier (vault: Level Base Values, "Zone
  // Rewards: Gold"). Used to estimate Q for a tier with no content yet.
  static const double goldGrowthPerTier = 1.5;

  // Q is the gold this much AP earns (vault: Equipment/Forge, "Cost to
  // Forge"). Fixed, so forging costs the same play time at every tier even
  // though later runs are longer.
  static const int questGoldAp = 15;

  /// Q: the gold [questGoldAp] AP earns in [tier]'s zones, worked out from
  /// the zone data (each zone's expected run gold over its expected run AP,
  /// averaged over the tier's zones), so it follows any retuning. Zones
  /// with no enemies yet are skipped; a tier with none at all scales the
  /// nearest lower tier's Q by ×1.5 per tier.
  static int questGold(int tier, List<QuestZone> zones) {
    for (var t = tier; t >= 1; t--) {
      final perAp = [
        for (final zone in zones)
          if (zone.tier == t &&
              zone.enemies.isNotEmpty &&
              ZoneRewardBudget.expectedApPerRun(zone) > 0)
            QuestService.expectedRun(zone).gold /
                ZoneRewardBudget.expectedApPerRun(zone),
      ];
      if (perAp.isEmpty) continue;
      final average = perAp.reduce((a, b) => a + b) / perAp.length;
      final scaled = average * questGoldAp * pow(goldGrowthPerTier, tier - t);
      return max(questGoldRounding,
          (scaled / questGoldRounding).round() * questGoldRounding);
    }
    return 0;
  }

  /// Raise Rarity for [equipment]: gold and materials of the item's own
  /// tier, both doubling each step. Null for a Legendary.
  static ForgeCost? raiseRarityCost(
    Equipment equipment, {
    required List<QuestZone> zones,
    required List<MaterialData> materials,
  }) {
    final rarity = equipment.rarity;
    final materialCount = rarity.raiseRarityMaterialCost;
    if (materialCount == null) return null;
    final q = questGold(equipment.tier, zones);
    return ForgeCost(
      gold: rarity.raiseRarityGoldCost(q)!,
      material:
          materials.firstWhereOrNull((m) => m.upgradeTier == equipment.tier),
      materialCount: materialCount,
    );
  }

  /// Raise Tier for [equipment]: 6 Q at the target tier plus 10 of the
  /// target tier's material, both times the rarity's multiplier (×1, ×1.5,
  /// ×2, ×3, ×4). Null at the highest tier.
  static ForgeCost? raiseTierCost(
    Equipment equipment, {
    required List<QuestZone> zones,
    required List<MaterialData> materials,
  }) {
    if (equipment.tier >= maxTier) return null;
    final target = equipment.tier + 1;
    final multiplier = equipment.rarity.raiseTierMultiplier;
    final q = questGold(target, zones);
    return ForgeCost(
      gold: (raiseTierQuests * multiplier * q).round(),
      material: materials.firstWhereOrNull((m) => m.upgradeTier == target),
      materialCount: (raiseTierMaterials * multiplier).round(),
    );
  }
}
