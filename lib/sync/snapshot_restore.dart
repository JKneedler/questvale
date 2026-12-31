import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/character_unit.dart';
import 'package:questvale/sync/safety_copy.dart';
import 'package:sqflite/sqflite.dart';

// A snapshot from a newer app: the player must update before playing it
// here (vault: Cloud Sync, "DB versions").
class SnapshotTooNewException extends SnapshotException {
  final int snapshotVersion;
  const SnapshotTooNewException(this.snapshotVersion)
      : super('Snapshot is from DB v$snapshotVersion; update the app');
}

// Writes a snapshot's character into the real DB, replacing whatever this
// device had of that character. Every restore goes the same way:
//
// 1. Rebuild the snapshot's own tables in an in-memory scratch DB and put
//    its rows in.
// 2. If the snapshot is older than the app, run the app's own migrations
//    over the scratch DB (QuestvaleDB.upgradeTables), so a restored
//    character goes through exactly what a live save did.
// 3. Read the unit back out, then swap it into the real DB in one
//    transaction, after an optional local safety copy.
//
// Nothing touches the real DB until steps 1 and 2 have worked, so a bad
// snapshot fails without changing anything.
class SnapshotRestorer {
  final DatabaseFactory scratchFactory;
  final int appVersion;

  SnapshotRestorer({DatabaseFactory? scratchFactory, int? appVersion})
      : scratchFactory = scratchFactory ?? databaseFactory,
        appVersion = appVersion ?? QuestvaleDB.version;

  Future<void> restore(Database db, CharacterSnapshot snapshot,
      {String? safetyCopyPath}) async {
    if (snapshot.dbVersion > appVersion) {
      throw SnapshotTooNewException(snapshot.dbVersion);
    }
    final characters = snapshot.rows['Characters'] ?? const [];
    if (characters.length != 1 ||
        characters.single['id'] != snapshot.characterId) {
      throw const SnapshotException('Snapshot has no character row');
    }
    if ((characters.single['isTest'] as int? ?? 0) == 1) {
      throw const SnapshotException('Test characters are never restored');
    }

    final rows = await _migrate(snapshot);

    if (safetyCopyPath != null) {
      await SafetyCopy.make(db, safetyCopyPath);
    }
    await db.transaction((txn) async {
      await CharacterUnit.delete(txn, snapshot.characterId);
      final batch = txn.batch();
      for (final entry in rows.entries) {
        for (final row in entry.value) {
          // Replace on a key clash: ids are UUIDs, so a clash can only be an
          // orphan of this character the delete couldn't reach through its
          // parent (a reminder whose to-do was removed, say).
          batch.insert(entry.key, row,
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Map<String, List<Map<String, Object?>>>> _migrate(
      CharacterSnapshot snapshot) async {
    final scratch = await scratchFactory.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    try {
      for (final sql in snapshot.schema.values) {
        await scratch.execute(sql);
      }
      final batch = scratch.batch();
      for (final entry in snapshot.rows.entries) {
        for (final row in entry.value) {
          batch.insert(entry.key, row);
        }
      }
      await batch.commit(noResult: true);
      if (snapshot.dbVersion < appVersion) {
        await QuestvaleDB.upgradeTables(
            scratch, snapshot.dbVersion, appVersion);
      }
      return await CharacterUnit.read(scratch, snapshot.characterId);
    } finally {
      await scratch.close();
    }
  }
}
