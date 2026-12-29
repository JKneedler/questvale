import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:sqflite/sqflite.dart';

// The potion columns (C3): the Health Flask's tier on Characters and its
// used charges on Quests. Neither is on its model, so only this repository
// writes them: saving a character or quest object read earlier can't undo
// an upgrade or refill the flask.
class PotionRepository {
  final DatabaseExecutor db;

  PotionRepository({required this.db});

  Future<int> getFlaskTier(String characterId) async {
    final rows = await db.query(Character.characterTableName,
        columns: [Character.flaskTierColumnName],
        where: '${Character.idColumnName} = ?',
        whereArgs: [characterId]);
    if (rows.isEmpty) return 1;
    final tier = rows.first[Character.flaskTierColumnName] as int? ?? 1;
    return tier.clamp(1, HealthFlask.maxTier);
  }

  Future<void> setFlaskTier(String characterId, int tier) => db.update(
      Character.characterTableName,
      {Character.flaskTierColumnName: tier.clamp(1, HealthFlask.maxTier)},
      where: '${Character.idColumnName} = ?',
      whereArgs: [characterId]);

  Future<int> getFlaskChargesUsed(String questId) async {
    final rows = await db.query(Quest.questTableName,
        columns: [Quest.flaskChargesUsedColumnName],
        where: '${Quest.idColumnName} = ?',
        whereArgs: [questId]);
    if (rows.isEmpty) return 0;
    return rows.first[Quest.flaskChargesUsedColumnName] as int? ?? 0;
  }

  Future<void> setFlaskChargesUsed(String questId, int used) =>
      db.update(Quest.questTableName, {Quest.flaskChargesUsedColumnName: used},
          where: '${Quest.idColumnName} = ?', whereArgs: [questId]);

  // The potions [characterId] has brewed, with levels and slots.
  Future<List<CharacterPotion>> getPotions(String characterId) async {
    final rows = await db.query(CharacterPotion.tableName,
        where: '${CharacterPotion.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    return [for (final row in rows) CharacterPotion.fromMap(row)];
  }

  Future<int> getPotionLevel(String characterId, String potionId) async {
    final rows = await db.query(CharacterPotion.tableName,
        columns: [CharacterPotion.levelColumnName],
        where: '${CharacterPotion.characterIdColumnName} = ? AND '
            '${CharacterPotion.potionIdColumnName} = ?',
        whereArgs: [characterId, potionId]);
    if (rows.isEmpty) return 0;
    return rows.first[CharacterPotion.levelColumnName] as int;
  }

  // Sets a potion's level, adding its row on the first brew and keeping
  // its loadout slot after.
  Future<void> setPotionLevel(
      String characterId, String potionId, int level) async {
    final updated = await db.update(
        CharacterPotion.tableName, {CharacterPotion.levelColumnName: level},
        where: '${CharacterPotion.characterIdColumnName} = ? AND '
            '${CharacterPotion.potionIdColumnName} = ?',
        whereArgs: [characterId, potionId]);
    if (updated > 0) return;
    await db.insert(
        CharacterPotion.tableName,
        CharacterPotion(
                characterId: characterId, potionId: potionId, level: level)
            .toMap());
  }

  // Brewing Rank's count: the sum of every brewed potion's level.
  Future<int> totalPotionLevels(String characterId) async {
    final potions = await getPotions(characterId);
    return potions.fold<int>(0, (sum, p) => sum + p.level);
  }

  // Puts [potionId] in loadout [slot] (0-based), taking the slot from any
  // potion already in it; a null [slot] takes [potionId] out.
  Future<void> setSlot(String characterId, String potionId, int? slot) async {
    if (slot != null) {
      await db.update(
          CharacterPotion.tableName, {CharacterPotion.slotColumnName: null},
          where: '${CharacterPotion.characterIdColumnName} = ? AND '
              '${CharacterPotion.slotColumnName} = ?',
          whereArgs: [characterId, slot]);
    }
    await db.update(
        CharacterPotion.tableName, {CharacterPotion.slotColumnName: slot},
        where: '${CharacterPotion.characterIdColumnName} = ? AND '
            '${CharacterPotion.potionIdColumnName} = ?',
        whereArgs: [characterId, potionId]);
  }

  // The potions drunk in [questId].
  Future<List<QuestPotion>> getQuestPotions(String questId) async {
    final rows = await db.query(QuestPotion.tableName,
        where: '${QuestPotion.questIdColumnName} = ?', whereArgs: [questId]);
    return [for (final row in rows) QuestPotion.fromMap(row)];
  }

  // The potions drunk in [characterId]'s running quest (none outside one):
  // the source of every potion buff in combat.
  Future<List<QuestPotion>> getRunningQuestPotions(String characterId) async {
    final rows = await db.rawQuery(
        'SELECT p.* FROM ${QuestPotion.tableName} p '
        'JOIN ${Quest.questTableName} q '
        'ON q.${Quest.idColumnName} = p.${QuestPotion.questIdColumnName} '
        'WHERE q.${Quest.characterIdColumnName} = ? '
        'AND q.${Quest.completedAtColumnName} IS NULL',
        [characterId]);
    return [for (final row in rows) QuestPotion.fromMap(row)];
  }

  Future<void> upsertQuestPotion(QuestPotion row) =>
      db.insert(QuestPotion.tableName, row.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);

  // Drops the rows of [characterId]'s other quests (they're over).
  Future<void> deleteOtherQuestPotions(String characterId, String questId) =>
      db.delete(QuestPotion.tableName,
          where: '${QuestPotion.characterIdColumnName} = ? AND '
              '${QuestPotion.questIdColumnName} != ?',
          whereArgs: [characterId, questId]);
}
