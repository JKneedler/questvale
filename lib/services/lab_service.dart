import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/services/boss_traits.dart' show roundHalfToEven;
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:sqflite/sqflite.dart';

// What a brew or a flask upgrade costs: gold and a list of ingredients.
class LabCost {
  final int gold;
  final List<MaterialAmount> materials;

  const LabCost({required this.gold, required this.materials});
}

// The Lab (vault: Potions/Overview, "Ingredient economy"; C3), opening at
// level 20: brewing potions (Lv1 to Lv5) and upgrading the Health Flask.
//
// Costs are sized in runs' worth of a zone's drops, read from the zone
// data (QuestService.expectedRun's materials), so they follow any retune
// and hold the same pace at every tier: Lv1 to Lv5 take 2, 3, 4, 5 and 6
// runs' worth of each ingredient (about 20 runs, two stays in the zone),
// plus 1 Q × the level brewed. Flask N takes 2 runs' worth of each of Tier
// N's two zone herbs plus 6 Q of Tier N (Raise Tier's gold).
class LabService {
  final Database db;
  late final PotionRepository potionRepository;

  LabService({required this.db}) {
    potionRepository = PotionRepository(db: db);
  }

  static const int labLevel = BrewingRank.labLevel;
  static const List<int> brewRuns = [2, 3, 4, 5, 6];
  static const int flaskUpgradeRuns = 2;
  static const int flaskUpgradeQuests = 6;

  static QuestZone? _zone(String id, List<QuestZone> zones) {
    for (final z in zones) {
      if (z.id == id) return z;
    }
    return null;
  }

  // [runs] runs' worth of [materialId] from [zone], rounded half to even,
  // at least 1.
  static int runsWorth(QuestZone zone, String materialId, int runs) {
    final perRun = QuestService.expectedRun(zone).materials[materialId] ?? 0;
    final n = roundHalfToEven(perRun * runs);
    return n < 1 ? 1 : n;
  }

  // The cost of brewing [potion] up to [targetLevel] (1 = the first brew),
  // or null past Lv5 or if its zone is missing.
  static LabCost? brewCost(Potion potion, int targetLevel,
      {required List<QuestZone> zones}) {
    if (targetLevel < 1 || targetLevel > Potion.maxLevel) return null;
    final zone = _zone(potion.zoneId, zones);
    if (zone == null) return null;
    final runs = brewRuns[targetLevel - 1];
    return LabCost(
      gold: ForgeService.questGold(zone.tier, zones) * targetLevel,
      materials: [
        for (final id in [potion.herbId, ...potion.partIds])
          MaterialAmount(materialId: id, quantity: runsWorth(zone, id, runs)),
      ],
    );
  }

  // The cost of raising the flask to [targetTier], or null past Tier VI.
  static LabCost? flaskUpgradeCost(int targetTier,
      {required List<QuestZone> zones}) {
    if (targetTier < 2 || targetTier > HealthFlask.maxTier) return null;
    final tierZones = [
      for (final z in zones)
        if (!z.isDev && z.tier == targetTier && z.herbId != null) z
    ];
    return LabCost(
      gold: ForgeService.questGold(targetTier, zones) * flaskUpgradeQuests,
      materials: [
        for (final z in tierZones)
          MaterialAmount(
              materialId: z.herbId!,
              quantity: runsWorth(z, z.herbId!, flaskUpgradeRuns)),
      ],
    );
  }

  // Pays [cost] and runs [then] in one transaction, or does nothing and
  // returns false if the character is short of anything.
  Future<bool> _pay(String characterId, LabCost cost,
      Future<void> Function(Transaction txn) then) {
    return db.transaction((txn) async {
      final rows = await txn.query(Character.characterTableName,
          columns: [Character.goldColumnName],
          where: '${Character.idColumnName} = ?',
          whereArgs: [characterId]);
      if (rows.isEmpty) return false;
      final gold = rows.first[Character.goldColumnName] as int;
      if (gold < cost.gold) return false;
      final materials = MaterialRepository(db: txn);
      for (final m in cost.materials) {
        if (await materials.getQuantity(characterId, m.materialId) <
            m.quantity) {
          return false;
        }
      }
      for (final m in cost.materials) {
        await materials.spendMaterial(characterId, m.materialId, m.quantity);
      }
      await txn.update(Character.characterTableName,
          {Character.goldColumnName: gold - cost.gold},
          where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
      await then(txn);
      return true;
    });
  }

  // Brews [potion] one level up. Returns the new level, or null if it's
  // already Lv5 or the character can't pay.
  Future<int?> brew(String characterId, Potion potion,
      {required List<QuestZone> zones}) async {
    final level = await potionRepository.getPotionLevel(characterId, potion.id);
    final cost = brewCost(potion, level + 1, zones: zones);
    if (cost == null) return null;
    final paid = await _pay(
        characterId,
        cost,
        (txn) => PotionRepository(db: txn)
            .setPotionLevel(characterId, potion.id, level + 1));
    return paid ? level + 1 : null;
  }

  // Raises the Health Flask one tier. Returns the new tier, or null at
  // Tier VI or if the character can't pay.
  Future<int?> upgradeFlask(String characterId,
      {required List<QuestZone> zones}) async {
    final tier = await potionRepository.getFlaskTier(characterId);
    final cost = flaskUpgradeCost(tier + 1, zones: zones);
    if (cost == null) return null;
    final paid = await _pay(characterId, cost,
        (txn) => PotionRepository(db: txn).setFlaskTier(characterId, tier + 1));
    return paid ? tier + 1 : null;
  }
}
