import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/character_unit.dart';
import 'package:questvale/sync/safety_copy.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_fixtures.dart';

SnapshotRestorer _restorer() =>
    SnapshotRestorer(scratchFactory: databaseFactoryFfi);

int _rowCount(Map<String, List<Map<String, Object?>>> rows) =>
    rows.values.fold(0, (n, r) => n + r.length);

void main() {
  sqfliteFfiInit();

  group('CharacterUnit', () {
    test('every table is either in the unit or device only', () async {
      final db = await freshDb();
      final schema = await CharacterSnapshot.readSchema(db);
      final unit = CharacterUnit.tables.map((t) => t.name).toSet();
      expect(unit.intersection(CharacterUnit.deviceOnlyTables), isEmpty);
      expect(schema.keys.toSet(), unit.union(CharacterUnit.deviceOnlyTables),
          reason: 'A new table must reach a character (CharacterUnit) or '
              'be device only (vault: Accounts and Data Ownership)');
      await db.close();
    });

    test('reads every row a character owns and nothing of another', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 'b', 'b-');
      final a = await CharacterUnit.read(db, 'a');
      final b = await CharacterUnit.read(db, 'b');
      for (final table in CharacterUnit.tables) {
        final all = await db.query(table.name);
        expect(a[table.name], isNotEmpty, reason: table.name);
        expect(a[table.name]!.length + b[table.name]!.length, all.length,
            reason: table.name);
      }
      await db.close();
    });

    test('delete removes what deleteCharacter removes, minus device rows',
        () async {
      final viaUnit = await freshDb();
      final viaRepo = await freshDb();
      for (final db in [viaUnit, viaRepo]) {
        await fillCharacter(db, 'a', 'a-');
        await fillCharacter(db, 'b', 'b-');
      }
      await CharacterUnit.delete(viaUnit, 'a');
      await viaUnit.delete('CombatEvents', where: "characterId = 'a'");
      await viaUnit.delete('CharacterSync', where: "characterId = 'a'");
      await CharacterRepository(db: viaRepo).deleteCharacter('a');
      expect(await dumpDb(viaUnit), await dumpDb(viaRepo));
      expect(_rowCount(await CharacterUnit.read(viaUnit, 'b')), greaterThan(0));
      await viaUnit.close();
      await viaRepo.close();
    });
  });

  group('CharacterSnapshot', () {
    test('round-trips through the gzipped file', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      final snapshot = await CharacterSnapshot.capture(db, 'a');
      final back = CharacterSnapshot.decode(snapshot.encode());
      expect(back.characterId, 'a');
      expect(back.dbVersion, QuestvaleDB.version);
      expect(back.rows, snapshot.rows);
      expect(back.schema, snapshot.schema);
      expect(back.hash, snapshot.hash);
      await db.close();
    });

    test('leaves out device-only rows and test characters', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 't', 't-', isTest: true);
      final snapshot = await CharacterSnapshot.capture(db, 'a');
      for (final table in CharacterUnit.deviceOnlyTables) {
        expect(snapshot.rows.containsKey(table), isFalse, reason: table);
        expect(snapshot.schema.containsKey(table), isTrue, reason: table);
      }
      await expectLater(CharacterSnapshot.capture(db, 't'),
          throwsA(isA<SnapshotException>()));
      await expectLater(CharacterSnapshot.capture(db, 'nobody'),
          throwsA(isA<SnapshotException>()));
      await db.close();
    });

    test('the hash follows the data, not the time it was taken', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      final first = await CharacterSnapshot.capture(db, 'a',
          now: DateTime(2026, 12, 31, 9));
      final again = await CharacterSnapshot.capture(db, 'a',
          now: DateTime(2026, 12, 31, 18));
      expect(again.hash, first.hash);
      await db.update('Characters', {'gold': 101}, where: "id = 'a'");
      final changed = await CharacterSnapshot.capture(db, 'a');
      expect(changed.hash, isNot(first.hash));
      await db.close();
    });
  });

  group('SnapshotRestorer', () {
    test('restores a character onto an empty device exactly', () async {
      final source = await freshDb();
      await fillCharacter(source, 'a', 'a-');
      final snapshot = CharacterSnapshot.decode(
          (await CharacterSnapshot.capture(source, 'a')).encode());

      final target = await freshDb();
      await _restorer().restore(target, snapshot);
      expect(await CharacterUnit.read(target, 'a'),
          await CharacterUnit.read(source, 'a'));
      expect(await target.query('CombatEvents'), isEmpty);
      expect(await target.query('CharacterSync'), isEmpty);
      await source.close();
      await target.close();
    });

    test('replaces this device\'s copy and leaves other characters alone',
        () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 'b', 'b-');
      final saved = await CharacterSnapshot.capture(db, 'a');
      final before = await CharacterUnit.read(db, 'a');
      final otherBefore = await CharacterUnit.read(db, 'b');

      // Play on: gold changes, a to-do goes (leaving its reminder and tag
      // link orphaned, which the restore must cope with), a new one comes.
      await db.update('Characters', {'gold': 999}, where: "id = 'a'");
      await db.delete('Todos', where: "id = 'a-todo'");
      await db
          .insert('Todos', {'id': 'a-new', 'characterId': 'a', 'name': 'N'});

      await _restorer().restore(db, saved);
      expect(await CharacterUnit.read(db, 'a'), before);
      expect(await CharacterUnit.read(db, 'b'), otherBefore);
      // Device rows stay: the restore doesn't touch them.
      expect(await db.query('CombatEvents', where: "characterId = 'a'"),
          hasLength(1));
      await db.close();
    });

    test('refuses a snapshot from a newer app and changes nothing', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      final s = await CharacterSnapshot.capture(db, 'a');
      final newer = CharacterSnapshot(
          characterId: 'a',
          dbVersion: QuestvaleDB.version + 1,
          createdAt: s.createdAt,
          schema: s.schema,
          rows: {
            ...s.rows,
            'Characters': [
              {...s.rows['Characters']!.single, 'gold': 5}
            ],
          });
      final before = await dumpDb(db);
      await expectLater(_restorer().restore(db, newer),
          throwsA(isA<SnapshotTooNewException>()));
      expect(await dumpDb(db), before);
      await db.close();
    });

    test('refuses a test character or a missing character row', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      final s = await CharacterSnapshot.capture(db, 'a');
      final asTest = CharacterSnapshot(
          characterId: 'a',
          dbVersion: s.dbVersion,
          createdAt: s.createdAt,
          schema: s.schema,
          rows: {
            ...s.rows,
            'Characters': [
              {...s.rows['Characters']!.single, 'isTest': 1}
            ],
          });
      final noCharacter = CharacterSnapshot(
          characterId: 'a',
          dbVersion: s.dbVersion,
          createdAt: s.createdAt,
          schema: s.schema,
          rows: {...s.rows, 'Characters': const []});
      for (final bad in [asTest, noCharacter]) {
        await expectLater(
            _restorer().restore(db, bad), throwsA(isA<SnapshotException>()));
      }
      await db.close();
    });

    test('a bad snapshot fails before the real DB is touched', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      final s = await CharacterSnapshot.capture(db, 'a');
      final broken = CharacterSnapshot(
          characterId: 'a',
          dbVersion: s.dbVersion,
          createdAt: s.createdAt,
          schema: s.schema,
          rows: {
            ...s.rows,
            'Todos': [
              {'id': 'x', 'noSuchColumn': 1}
            ],
          });
      final before = await dumpDb(db);
      await expectLater(_restorer().restore(db, broken), throwsA(anything));
      expect(await dumpDb(db), before);
      await db.close();
    });

    test('an older snapshot goes through the real migrations', () async {
      // A v43-shaped DB: no ShopStock (v44), no merchant columns (v45), no
      // CharacterSync (v46).
      final old = await freshDb();
      await fillCharacter(old, 'a', 'a-');
      await old.update('Quests', {'merchantFloor': 1});
      final current = await CharacterSnapshot.capture(old, 'a');
      await old.execute('DROP TABLE ShopStock');
      await old.execute('DROP TABLE CharacterSync');
      await old.execute('ALTER TABLE Quests DROP COLUMN merchantFloor');
      await old.execute('ALTER TABLE Encounters DROP COLUMN merchantBought');
      final oldSchema = await CharacterSnapshot.readSchema(old);
      Map<String, Object?> without(Map<String, Object?> row, String column) =>
          Map.of(row)..remove(column);
      final v43 = CharacterSnapshot(
        characterId: 'a',
        dbVersion: 43,
        createdAt: current.createdAt,
        schema: oldSchema,
        rows: {
          for (final e in current.rows.entries)
            if (e.key != 'ShopStock')
              e.key: [
                for (final row in e.value)
                  without(without(row, 'merchantFloor'), 'merchantBought'),
              ],
        },
      );

      final target = await freshDb();
      await _restorer().restore(target, CharacterSnapshot.decode(v43.encode()));
      final restored = await CharacterUnit.read(target, 'a');
      expect(restored['Quests']!.single['merchantFloor'], isNull);
      expect(restored['Encounters']!.single['merchantBought'], 0);
      expect(restored['ShopStock'], isEmpty);
      expect(restored['Characters'], current.rows['Characters']);
      expect(restored['Todos'], current.rows['Todos']);
      await old.close();
      await target.close();
    });

    test('takes a safety copy first when asked', () async {
      final dir = await Directory.systemTemp.createTemp('q46');
      final db = await databaseFactoryFfi.openDatabase(
          p.join(dir.path, 'questvaledb'),
          options: OpenDatabaseOptions(
              version: QuestvaleDB.version,
              onCreate: (db, _) => QuestvaleDB.createTables(db)));
      await fillCharacter(db, 'a', 'a-');
      final saved = await CharacterSnapshot.capture(db, 'a');
      await db.update('Characters', {'gold': 999}, where: "id = 'a'");
      final copyPath = p.join(dir.path, SafetyCopy.fileName);

      await _restorer().restore(db, saved, safetyCopyPath: copyPath);
      final copy = await databaseFactoryFfi.openDatabase(copyPath,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
      final copied = await copy.query('Characters', where: "id = 'a'");
      expect(copied.single['gold'], 999, reason: 'the copy is from before');
      await copy.close();
      await db.close();
      await dir.delete(recursive: true);
    });
  });

  group('SafetyCopy', () {
    test('replaces the previous copy', () async {
      final dir = await Directory.systemTemp.createTemp('q46');
      final db = await databaseFactoryFfi.openDatabase(
          p.join(dir.path, 'questvaledb'),
          options: OpenDatabaseOptions(
              version: QuestvaleDB.version,
              onCreate: (db, _) => QuestvaleDB.createTables(db)));
      final path = p.join(dir.path, SafetyCopy.fileName);
      await fillCharacter(db, 'a', 'a-');
      await SafetyCopy.make(db, path);
      await fillCharacter(db, 'b', 'b-');
      await SafetyCopy.make(db, path);
      final copy = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
      expect(await copy.query('Characters'), hasLength(2));
      await copy.close();
      await db.close();
      await dir.delete(recursive: true);
    });
  });

  group('v46 bookkeeping', () {
    test('the migration adds CharacterSync and keeps existing data', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      await db.execute('DROP TABLE CharacterSync');
      await QuestvaleDB.upgradeTables(db, 45, 46);
      expect(await db.query('CharacterSync'), isEmpty);
      expect(await db.query('Characters'), hasLength(1));
      await QuestvaleDB.migrateCharacterSync(db);
      await db.close();
    });

    test('deleting a character clears its CharacterSync row', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 'b', 'b-');
      await CharacterRepository(db: db).deleteCharacter('a');
      expect((await db.query('CharacterSync')).map((r) => r['characterId']),
          ['b']);
      await db.close();
    });

    test('SyncRepository keeps stable ids and the device flags', () async {
      final db = await freshDb();
      final repo = SyncRepository(db: db);
      final profile = await repo.getProfileId();
      final device = await repo.getDeviceId();
      expect(profile, isNot(device));
      expect(await repo.getProfileId(), profile);
      expect(await repo.getDeviceId(), device);

      expect(await repo.getAccountUid(), isNull);
      await repo.setAccountUid('uid-1');
      expect(await repo.getAccountUid(), 'uid-1');
      await repo.setAccountUid(null);
      expect(await repo.getAccountUid(), isNull);

      expect(await repo.getBackupNudgeShown(), isFalse);
      await repo.setBackupNudgeShown();
      expect(await repo.getBackupNudgeShown(), isTrue);

      final none = await repo.getCharacterSync('a');
      expect(none.held, isTrue);
      expect(none.lastUploadedHash, isNull);
      final at = DateTime(2026, 12, 31, 12);
      await repo.saveCharacterSync(CharacterSync(
          characterId: 'a',
          held: false,
          lastUploadedHash: 'h',
          lastUploadedAt: at));
      final saved = await repo.getCharacterSync('a');
      expect(saved.held, isFalse);
      expect(saved.lastUploadedHash, 'h');
      expect(saved.lastUploadedAt, at);
      await repo.deleteCharacterSync('a');
      expect((await repo.getCharacterSync('a')).lastUploadedHash, isNull);
      await db.close();
    });
  });
}
