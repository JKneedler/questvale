import 'package:questvale/data/models/rune.dart';
import 'package:sqflite/sqflite.dart';

// A character's runes, in the bag or socketed (vault: Runes/Overview).
class RuneRepository {
  final DatabaseExecutor db;

  RuneRepository({required this.db});

  Future<List<Rune>> getRunesForCharacter(String characterId) async {
    final rows = await db.query(Rune.tableName,
        where: '${Rune.characterIdColumnName} = ?', whereArgs: [characterId]);
    return [for (final row in rows) Rune.fromMap(row)];
  }

  // Runes in the bag (not socketed).
  Future<List<Rune>> getBagRunes(String characterId) async {
    final rows = await db.query(Rune.tableName,
        where: '${Rune.characterIdColumnName} = ? AND '
            '${Rune.equipmentIdColumnName} IS NULL',
        whereArgs: [characterId]);
    return [for (final row in rows) Rune.fromMap(row)];
  }

  Future<List<Rune>> getRunesInEquipment(String equipmentId) async {
    final rows = await db.query(Rune.tableName,
        where: '${Rune.equipmentIdColumnName} = ?',
        whereArgs: [equipmentId],
        orderBy: Rune.socketIndexColumnName);
    return [for (final row in rows) Rune.fromMap(row)];
  }

  // The runes a quest reward paid.
  Future<List<Rune>> getRunesFromReward(String rewardId) async {
    final rows = await db.query(Rune.tableName,
        where: '${Rune.rewardIdColumnName} = ?', whereArgs: [rewardId]);
    return [for (final row in rows) Rune.fromMap(row)];
  }

  Future<void> insertRune(Rune rune) async {
    await db.insert(Rune.tableName, rune.toMap());
  }

  Future<void> updateRune(Rune rune) async {
    await db.update(Rune.tableName, rune.toMap(),
        where: '${Rune.idColumnName} = ?', whereArgs: [rune.id]);
  }

  Future<void> deleteRune(String runeId) async {
    await db.delete(Rune.tableName,
        where: '${Rune.idColumnName} = ?', whereArgs: [runeId]);
  }

  // Back to the bag: every rune socketed in [equipmentId], e.g. when the
  // item itself is deleted, so a rune is never lost with its item.
  Future<void> unsocketAllFrom(String equipmentId) async {
    await db.update(
        Rune.tableName,
        {
          Rune.equipmentIdColumnName: null,
          Rune.socketIndexColumnName: null,
        },
        where: '${Rune.equipmentIdColumnName} = ?',
        whereArgs: [equipmentId]);
  }

  Future<void> deleteRunesForCharacter(String characterId) async {
    await db.delete(Rune.tableName,
        where: '${Rune.characterIdColumnName} = ?', whereArgs: [characterId]);
  }
}
