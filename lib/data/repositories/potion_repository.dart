import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/quest.dart';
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
}
