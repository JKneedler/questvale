import 'package:questvale/combat_events/combat_event.dart';
import 'package:sqflite/sqflite.dart';

// The CombatEvents table: one fight's worth of events per character (vault:
// Combat Feedback). Local working data, never synced.
class CombatEventRepository {
  final DatabaseExecutor db;

  CombatEventRepository({required this.db});

  // The most events one fight keeps; older ones are pruned on save.
  static const maxPerFight = 300;

  // Saves [events] in order and returns them with their row ids.
  Future<List<CombatEvent>> insertAll(List<CombatEvent> events) async {
    final saved = <CombatEvent>[];
    for (final event in events) {
      final id = await db.insert(CombatEvent.tableName, event.toMap());
      saved.add(
          CombatEvent.fromMap({...event.toMap(), CombatEvent.idColumn: id}));
    }
    return saved;
  }

  // [characterId]'s events, oldest first.
  Future<List<CombatEvent>> eventsFor(String characterId,
      {bool unseenOnly = false}) async {
    final maps = await db.query(CombatEvent.tableName,
        where: '${CombatEvent.characterIdColumn} = ?'
            '${unseenOnly ? ' AND ${CombatEvent.seenColumn} = 0' : ''}',
        whereArgs: [characterId],
        orderBy: CombatEvent.idColumn);
    return maps.map(CombatEvent.fromMap).toList();
  }

  // Marks every event of [characterId] up to [upToId] (all when null) as
  // seen.
  Future<void> markSeen(String characterId, {int? upToId}) async {
    await db.update(CombatEvent.tableName, {CombatEvent.seenColumn: 1},
        where: '${CombatEvent.characterIdColumn} = ?'
            '${upToId == null ? '' : ' AND ${CombatEvent.idColumn} <= ?'}',
        whereArgs: [characterId, if (upToId != null) upToId]);
  }

  // Marks the events with these row ids as seen (played live).
  Future<void> markSeenIds(List<int> ids) async {
    if (ids.isEmpty) return;
    await db.update(CombatEvent.tableName, {CombatEvent.seenColumn: 1},
        where:
            '${CombatEvent.idColumn} IN (${List.filled(ids.length, '?').join(',')})',
        whereArgs: ids);
  }

  // Ends a fight's events (won: as the rewards open; lost or fled: when
  // the quest summary closes).
  Future<void> deleteFor(String characterId) async {
    await db.delete(CombatEvent.tableName,
        where: '${CombatEvent.characterIdColumn} = ?',
        whereArgs: [characterId]);
  }

  // Keeps only the newest [keep] events of [characterId].
  Future<void> prune(String characterId, {int keep = maxPerFight}) async {
    await db.rawDelete(
        'DELETE FROM ${CombatEvent.tableName} '
        'WHERE ${CombatEvent.characterIdColumn} = ? AND ${CombatEvent.idColumn} NOT IN ('
        'SELECT ${CombatEvent.idColumn} FROM ${CombatEvent.tableName} '
        'WHERE ${CombatEvent.characterIdColumn} = ? '
        'ORDER BY ${CombatEvent.idColumn} DESC LIMIT ?)',
        [characterId, characterId, keep]);
  }
}
