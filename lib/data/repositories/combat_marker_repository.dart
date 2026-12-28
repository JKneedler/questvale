import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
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

  // A new marker, or more stacks of one, is a combat event.
  Future<void> upsertMarker(CombatMarker marker) async {
    if (CombatEvents.characterId != null) {
      final before = await getMarker(marker.ownerId, marker.markerType);
      if (before == null || marker.stacks > before.stacks) {
        CombatEvents.record(CombatEventKind.markerGained,
            targetId: marker.ownerId,
            amount: marker.stacks,
            detail: marker.markerType.index);
      }
    }
    await db.insert(CombatMarker.tableName, marker.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteMarker(String ownerId, CombatMarkerType markerType) async {
    final removed = await db.delete(
      CombatMarker.tableName,
      where:
          '${CombatMarker.ownerIdColumnName} = ? AND ${CombatMarker.markerTypeColumnName} = ?',
      whereArgs: [ownerId, markerType.index],
    );
    if (removed > 0) {
      CombatEvents.record(CombatEventKind.markerEnded,
          targetId: ownerId, detail: markerType.index);
    }
  }

  Future<void> deleteAllMarkersForOwner(String ownerId) async {
    await db.delete(CombatMarker.tableName,
        where: '${CombatMarker.ownerIdColumnName} = ?', whereArgs: [ownerId]);
  }

  // Deletes [ownerId]'s markers except those of [keep].
  Future<void> deleteMarkersForOwnerExcept(
      String ownerId, Iterable<CombatMarkerType> keep) async {
    if (keep.isEmpty) return deleteAllMarkersForOwner(ownerId);
    final kept = keep.map((t) => t.index).join(',');
    await db.delete(CombatMarker.tableName,
        where: '${CombatMarker.ownerIdColumnName} = ? AND '
            '${CombatMarker.markerTypeColumnName} NOT IN ($kept)',
        whereArgs: [ownerId]);
  }

  // Deletes [ownerId]'s markers of [types].
  Future<void> deleteMarkersForOwnerOf(
      String ownerId, Iterable<CombatMarkerType> types) async {
    if (types.isEmpty) return;
    final listed = types.map((t) => t.index).join(',');
    await db.delete(CombatMarker.tableName,
        where: '${CombatMarker.ownerIdColumnName} = ? AND '
            '${CombatMarker.markerTypeColumnName} IN ($listed)',
        whereArgs: [ownerId]);
  }
}
