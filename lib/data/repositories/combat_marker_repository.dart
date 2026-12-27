import 'package:questvale/data/models/combat_marker.dart';
import 'package:sqflite/sqflite.dart';

class CombatMarkerRepository {
  final Database db;

  CombatMarkerRepository({required this.db});

  Future<CombatMarker?> getMarker(
      String ownerId, CombatMarkerType markerType) async {
    final maps = await db.query(
      CombatMarker.tableName,
      where:
          '${CombatMarker.ownerIdColumnName} = ? AND ${CombatMarker.markerTypeColumnName} = ?',
      whereArgs: [ownerId, markerType.index],
      limit: 1,
    );
    return maps.isEmpty ? null : CombatMarker.fromMap(maps.first);
  }

  Future<List<CombatMarker>> getMarkersForOwner(String ownerId) async {
    final maps = await db.query(CombatMarker.tableName,
        where: '${CombatMarker.ownerIdColumnName} = ?', whereArgs: [ownerId]);
    return maps.map(CombatMarker.fromMap).toList();
  }

  Future<void> upsertMarker(CombatMarker marker) async {
    await db.insert(CombatMarker.tableName, marker.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteMarker(String ownerId, CombatMarkerType markerType) async {
    await db.delete(
      CombatMarker.tableName,
      where:
          '${CombatMarker.ownerIdColumnName} = ? AND ${CombatMarker.markerTypeColumnName} = ?',
      whereArgs: [ownerId, markerType.index],
    );
  }

  Future<void> deleteAllMarkersForOwner(String ownerId) async {
    await db.delete(CombatMarker.tableName,
        where: '${CombatMarker.ownerIdColumnName} = ?', whereArgs: [ownerId]);
  }
}
