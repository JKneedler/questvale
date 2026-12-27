import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';

class QuestZone {
  final String id;
  final String name;
  final int requiredLevel;
  final int maxLevel;
  final int minFloors;
  final int maxFloors;
  final int minEncountersPerFloor;
  final int maxEncountersPerFloor;

  // The completion bonus, paid only when the last room of the last floor
  // is cleared; fleeing or dying keeps everything else but not this
  // (vault: Quests/Overview, "Completion Bonus and Chest Gold").
  final int completionMinGold;
  final int completionMaxGold;
  final int completionExp;
  // The tier's upgrade material, also paid only on a full clear (vault:
  // Quests/Overview; 2 per clear). Resolved by GameData from the zone's
  // `completionUpgradeMaterials` count and its tier.
  final List<MaterialAmount> completionMaterials;
  final List<EnemyData> enemies;

  QuestZone({
    required this.id,
    required this.name,
    required this.requiredLevel,
    required this.maxLevel,
    required this.minFloors,
    required this.maxFloors,
    required this.minEncountersPerFloor,
    required this.maxEncountersPerFloor,
    required this.completionMinGold,
    required this.completionMaxGold,
    required this.completionExp,
    this.completionMaterials = const [],
    this.enemies = const [],
  });

  // The tier of this zone's gear and material drops. Every zone is Tier I
  // for now; the per-zone `tier` field (vault: Zone Design, "Per-zone
  // data") replaces this in C8, and tier-scaled drops come with C2.
  int get tier => 1;

  @override
  String toString() {
    return 'QuestZone(id: $id, name: $name, requiredLevel: $requiredLevel, maxLevel: $maxLevel, minFloors: $minFloors, maxFloors: $maxFloors, minEncountersPerFloor: $minEncountersPerFloor, maxEncountersPerFloor: $maxEncountersPerFloor, completionMinGold: $completionMinGold, completionMaxGold: $completionMaxGold, completionExp: $completionExp, completionMaterials: $completionMaterials, enemies: $enemies)';
  }

  QuestZone copyWith({
    String? name,
    int? requiredLevel,
    int? maxLevel,
    int? minFloors,
    int? maxFloors,
    int? minEncountersPerFloor,
    int? maxEncountersPerFloor,
    int? completionMinGold,
    int? completionMaxGold,
    int? completionExp,
    List<MaterialAmount>? completionMaterials,
    List<EnemyData>? enemies,
  }) {
    return QuestZone(
      id: id,
      name: name ?? this.name,
      requiredLevel: requiredLevel ?? this.requiredLevel,
      maxLevel: maxLevel ?? this.maxLevel,
      minFloors: minFloors ?? this.minFloors,
      maxFloors: maxFloors ?? this.maxFloors,
      minEncountersPerFloor:
          minEncountersPerFloor ?? this.minEncountersPerFloor,
      maxEncountersPerFloor:
          maxEncountersPerFloor ?? this.maxEncountersPerFloor,
      completionMinGold: completionMinGold ?? this.completionMinGold,
      completionMaxGold: completionMaxGold ?? this.completionMaxGold,
      completionExp: completionExp ?? this.completionExp,
      completionMaterials: completionMaterials ?? this.completionMaterials,
      enemies: enemies ?? this.enemies,
    );
  }
}
