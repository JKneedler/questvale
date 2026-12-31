import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/sync/character_unit.dart';
import 'package:questvale/sync/platform/sync_platform.dart';
import 'package:sqflite/sqflite.dart';

// Why a character can't be backed up or restored.
class SnapshotException implements Exception {
  final String message;
  const SnapshotException(this.message);

  @override
  String toString() => 'SnapshotException: $message';
}

// One character's whole unit at one moment, as uploaded to the account
// (vault: Cloud Sync, "Backups"). It carries its DB version and the
// CREATE TABLE statement of every table in that DB, so a restore on a newer
// app can rebuild the old tables and run the real migrations over them.
class CharacterSnapshot {
  // The file layout below; bumped only if the layout itself changes.
  static const format = 1;

  final String characterId;
  final int dbVersion;
  final DateTime createdAt;
  // Table name → CREATE TABLE statement, for every table in the source DB.
  final Map<String, String> schema;
  // Table name → rows, for the character unit's tables.
  final Map<String, List<Map<String, Object?>>> rows;

  CharacterSnapshot({
    required this.characterId,
    required this.dbVersion,
    required this.createdAt,
    required this.schema,
    required this.rows,
  });

  // Reads a real character's unit from [db]. Test characters never leave
  // the device (vault: Accounts and Data Ownership).
  static Future<CharacterSnapshot> capture(
      DatabaseExecutor db, String characterId,
      {int dbVersion = QuestvaleDB.version, DateTime? now}) async {
    final character = await db.query('Characters',
        columns: ['isTest'], where: 'id = ?', whereArgs: [characterId]);
    if (character.isEmpty) {
      throw SnapshotException('No character $characterId');
    }
    if ((character.single['isTest'] as int? ?? 0) == 1) {
      throw const SnapshotException('Test characters are never backed up');
    }
    return CharacterSnapshot(
      characterId: characterId,
      dbVersion: dbVersion,
      createdAt: now ?? DateTime.now(),
      schema: await readSchema(db),
      rows: await CharacterUnit.read(db, characterId),
    );
  }

  // Every table's CREATE statement, SQLite's own bookkeeping left out.
  static Future<Map<String, String>> readSchema(DatabaseExecutor db) async {
    final tables = await db.rawQuery("SELECT name, sql FROM sqlite_master "
        "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
        "AND name != 'android_metadata' ORDER BY name");
    return {
      for (final t in tables) t['name'] as String: t['sql'] as String,
    };
  }

  // Identifies the character's data: the same rows at the same DB version
  // always hash the same, whenever the snapshot was taken. A different hash
  // from the last upload means "changed since last backup".
  String get hash => sha256
      .convert(utf8.encode(jsonEncode({
        'dbVersion': dbVersion,
        'rows': _encodeRows(),
      })))
      .toString();

  Map<String, Object?> _encodeRows() => {
        for (final entry in rows.entries)
          if (entry.value.isNotEmpty)
            entry.key: {
              'columns': entry.value.first.keys.toList(),
              'values': [
                for (final row in entry.value) row.values.toList(),
              ],
            },
      };

  Map<String, Object?> toJson() => {
        'format': format,
        'characterId': characterId,
        'dbVersion': dbVersion,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'hash': hash,
        'schema': schema,
        'rows': _encodeRows(),
      };

  factory CharacterSnapshot.fromJson(Map<String, Object?> json) {
    final fileFormat = json['format'] as int?;
    if (fileFormat == null || fileFormat > format) {
      throw SnapshotException('Unknown snapshot format $fileFormat');
    }
    final rows = <String, List<Map<String, Object?>>>{};
    final encoded = (json['rows'] as Map).cast<String, Object?>();
    for (final entry in encoded.entries) {
      final table = (entry.value as Map).cast<String, Object?>();
      final columns = (table['columns'] as List).cast<String>();
      rows[entry.key] = [
        for (final values in (table['values'] as List).cast<List>())
          {for (var i = 0; i < columns.length; i++) columns[i]: values[i]},
      ];
    }
    return CharacterSnapshot(
      characterId: json['characterId'] as String,
      dbVersion: json['dbVersion'] as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int),
      schema: (json['schema'] as Map).cast<String, String>(),
      rows: rows,
    );
  }

  // The uploaded file: gzipped JSON.
  Uint8List encode() =>
      SyncPlatform.gzipEncode(utf8.encode(jsonEncode(toJson())));

  static CharacterSnapshot decode(List<int> bytes) =>
      CharacterSnapshot.fromJson(
          (jsonDecode(utf8.decode(SyncPlatform.gzipDecode(bytes))) as Map)
              .cast<String, Object?>());
}
