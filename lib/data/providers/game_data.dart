import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/data/providers/game_data_models/achievement_data.dart';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:questvale/data/providers/game_data_models/balance_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';

class GameData {
  late final List<MaterialData> materials;
  late final List<QuestZone> questZones;
  // Developer zones (Training Grounds), kept out of questZones so the
  // Forge's Q, reward budgets and zone checks never see them.
  List<QuestZone> devZones = const [];

  // A zone by id, developer zones included (a quest may be in one).
  QuestZone? zoneById(String id) =>
      questZones.firstWhereOrNull((z) => z.id == id) ??
      devZones.firstWhereOrNull((z) => z.id == id);
  late final List<SkillData> skills;
  late final BalanceData balance;
  // The achievement catalogue (C13, data/achievements.json).
  List<AchievementData> achievements = const [];

  GameData._();

  static Future<GameData> load() async {
    final gameData = GameData._();
    // Materials first: enemy drop tables point at them by id.
    gameData.materials = await gameData.loadMaterials();
    gameData.questZones = await gameData.loadQuestZones();
    gameData.devZones = gameData.withBorrowedEnemies(
        await gameData.loadQuestZones('data/dev_zones.json'));
    gameData.skills = await gameData.loadSkills();
    gameData.balance = await gameData.loadBalanceData();
    gameData.achievements = AchievementData.listFromJson(
        jsonDecode(await rootBundle.loadString('data/achievements.json'))
            as List<dynamic>);
    AchievementService.useGameData(gameData);
    return gameData;
  }

  /// Materials and zones from already-decoded JSON, for tests that need the
  /// shipped data without the asset bundle. Skills and balance stay unset.
  @visibleForTesting
  static GameData fromJson(
      {required List<dynamic> materialsJson,
      required List<dynamic> questZonesJson}) {
    final gameData = GameData._();
    gameData.materials = [
      for (final json in materialsJson)
        MaterialData.fromJson(json as Map<String, dynamic>),
    ];
    gameData.questZones = [
      for (final json in questZonesJson)
        gameData.questZoneFromJson(json as Map<String, dynamic>),
    ];
    return gameData;
  }

  // Developer zones with "enemiesFrom" get that zone's enemies ahead of
  // their own (the Room Tour fights Fieldlands' roster).
  List<QuestZone> withBorrowedEnemies(List<QuestZone> zones) => [
        for (final zone in zones)
          zone.enemiesFrom == null
              ? zone
              : zone.copyWith(enemies: [
                  ...?questZones
                      .firstWhereOrNull((z) => z.id == zone.enemiesFrom)
                      ?.enemies,
                  ...zone.enemies,
                ]),
      ];

  Future<List<MaterialData>> loadMaterials() async {
    final materialsStr = await rootBundle.loadString('data/materials.json');
    final materialsJson = jsonDecode(materialsStr) as List<dynamic>;
    return materialsJson
        .map((json) => MaterialData.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  MaterialData? materialById(String id) =>
      materials.firstWhereOrNull((m) => m.id == id);

  // The one upgrade material of [tier] (vault: Tiers, "Upgrade Materials").
  MaterialData? upgradeMaterialForTier(int tier) =>
      materials.firstWhereOrNull((m) => m.upgradeTier == tier);

  Future<List<QuestZone>> loadQuestZones(
      [String path = 'data/quest_zones.json']) async {
    final questZonesStr = await rootBundle.loadString(path);
    final questZonesJson = jsonDecode(questZonesStr) as List<dynamic>;
    return questZonesJson.map((json) => questZoneFromJson(json)).toList();
  }

  QuestZone questZoneFromJson(Map<String, dynamic> json) {
    final zone = QuestZone(
      id: json['id'] as String,
      name: json['name'] as String,
      requiredLevel: json['requiredLevel'] as int,
      maxLevel: json['maxLevel'] as int,
      tier: (json['tier'] as int?) ?? 1,
      minFloors: json['minFloors'] as int,
      maxFloors: json['maxFloors'] as int,
      minEncountersPerFloor: json['minEncountersPerFloor'] as int,
      maxEncountersPerFloor: json['maxEncountersPerFloor'] as int,
      completionMinGold: json['completionMinGold'] as int,
      completionMaxGold: json['completionMaxGold'] as int,
      completionExp: json['completionExp'] as int,
      enemies: (json['enemies'] as List<dynamic>)
          .map((enemy) => enemyFromJson(enemy))
          .toList(),
      isDev: (json['dev'] as bool?) ?? false,
      scriptedRooms: [
        for (final room in (json['rooms'] as List<dynamic>?) ?? const [])
          room as String,
      ],
      enemiesFrom: json['enemiesFrom'] as String?,
      herbId: json['herb'] as String?,
      darkScene: (json['darkScene'] as bool?) ?? false,
      modifier: json['modifier'] == null
          ? null
          : ZoneModifier.fromJson(json['modifier'] as Map<String, dynamic>),
    );
    // The completion bonus pays the zone's own tier's upgrade material.
    final maxCount = (json['completionMaxUpgradeMaterials'] as int?) ?? 0;
    final minCount = (json['completionMinUpgradeMaterials'] as int?) ?? 0;
    final upgradeMaterial = upgradeMaterialForTier(zone.tier);
    if (maxCount <= 0 || upgradeMaterial == null) return zone;
    return zone.copyWith(
      completionMaterialId: upgradeMaterial.id,
      completionMinMaterials: minCount,
      completionMaxMaterials: maxCount,
    );
  }

  EnemyData enemyFromJson(Map<String, dynamic> json) {
    final returns = [
      for (final r in (json['returns'] as List<dynamic>?) ?? const [])
        r as Map<String, dynamic>,
    ];
    return EnemyData(
      id: json['id'] as String,
      name: json['name'] as String,
      rarity: Rarity.values[json['rarity'] as int],
      enemyType: EnemyType.values[json['enemyType'] as int],
      experience: json['experience'] as int,
      health: json['health'] as int,
      minGold: json['minGold'] as int,
      maxGold: json['maxGold'] as int,
      spawnRate: json['spawnRate'] as double,
      armor: (json['armor'] as int?) ?? 0,
      // Keyed by DamageType name, e.g. {"fire": -0.5}.
      resists: {
        for (final entry
            in ((json['resists'] as Map<String, dynamic>?) ?? {}).entries)
          DamageType.values.byName(entry.key): (entry.value as num).toDouble(),
      },
      role: json['role'] == null
          ? EnemyRole.normal
          : EnemyRole.values.byName(json['role'] as String),
      attacks: (json['attacks'] as List<dynamic>)
          .map((attack) => enemyAttackFromJson(attack))
          .toList(),
      drops: (json['drops'] as List<dynamic>)
          .map((drop) => enemyDropFromJson(drop))
          .toList(),
      companions: [
        for (final id in (json['companions'] as List<dynamic>?) ?? const [])
          id as String,
      ],
      breaks: [
        for (final b in (json['breaks'] as List<dynamic>?) ?? const [])
          EnemyBreak.fromJson(b as Map<String, dynamic>),
      ]..sort((a, b) => b.at.compareTo(a.at)),
      returns: [
        for (final attack in returns) enemyAttackFromJson(attack),
      ],
      returnOpeners: {
        for (var i = 0; i < returns.length; i++)
          if ((returns[i]['opens'] as bool?) ?? false) i,
      },
      retired: (json['retired'] as bool?) ?? false,
      splitsInto: json['splitsInto'] as String?,
      traitId: (json['trait'] as Map<String, dynamic>?)?['id'] as String?,
      traitName: (json['trait'] as Map<String, dynamic>?)?['name'] as String?,
      traitDescription:
          (json['trait'] as Map<String, dynamic>?)?['description'] as String?,
    );
  }

  EnemyAttackData enemyAttackFromJson(Map<String, dynamic> json) {
    return EnemyAttackData(
      name: json['name'] as String,
      damage: json['damage'] as int,
      damageType: DamageType.values[json['damageType'] as int],
      cooldown: json['cooldown'] as double,
      weight: json['weight'] as double,
      isUltimate: (json['ultimate'] as bool?) ?? false,
      gap: (json['gap'] as int?) ?? 0,
      effects: [
        for (final effect in (json['effects'] as List<dynamic>?) ?? const [])
          EnemyAttackEffect.fromJson(effect as Map<String, dynamic>),
      ],
    );
  }

  EnemyDropData enemyDropFromJson(Map<String, dynamic> json) {
    final kind = DropKind.values[json['kind'] as int];
    final chance = (json['dropChance'] as num).toDouble();
    if (kind == DropKind.gear) return EnemyDropData.gear(dropChance: chance);
    final materialId = json['materialId'] as String;
    final material = materialById(materialId);
    if (material == null) {
      throw StateError('Drop table names unknown material "$materialId"');
    }
    return EnemyDropData.material(
      material: material,
      quantityMin: json['quantityMin'] as int,
      quantityMax: json['quantityMax'] as int,
      dropChance: chance,
    );
  }

  Future<List<SkillData>> loadSkills() async {
    final skillsStr = await rootBundle.loadString('data/skills.json');
    final skillsJson = jsonDecode(skillsStr) as List<dynamic>;
    return skillsJson.map((json) => SkillData.fromJson(json)).toList();
  }

  SkillData getSkillDataById(String id) {
    return skills.firstWhere((skill) => skill.id == id);
  }

  Future<BalanceData> loadBalanceData() async {
    final balanceStr = await rootBundle.loadString('data/balance.json');
    final json = jsonDecode(balanceStr) as Map<String, dynamic>;
    final apPerDifficultyJson = json['apPerDifficulty'] as Map<String, dynamic>;
    return BalanceData(
      apPerDifficulty: [
        apPerDifficultyJson['trivial'] as int,
        apPerDifficultyJson['easy'] as int,
        apPerDifficultyJson['medium'] as int,
        apPerDifficultyJson['hard'] as int,
      ],
      habitApMultiplier: (json['habitApMultiplier'] as num).toDouble(),
      dailyApSoftCap: json['dailyApSoftCap'] as int,
      dailyApSoftCapEfficiency:
          (json['dailyApSoftCapEfficiency'] as num).toDouble(),
      dailyApHardCap: json['dailyApHardCap'] as int,
      apHoldingSoftCaps: [
        for (final cap in json['apHoldingSoftCaps'] as List<dynamic>)
          ApHoldingSoftCap(
            above: cap['above'] as int,
            efficiency: (cap['efficiency'] as num).toDouble(),
          ),
      ]..sort((a, b) => a.above.compareTo(b.above)),
      apHoldingHardCap: json['apHoldingHardCap'] as int,
    );
  }
}
