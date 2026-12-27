import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/app_setting.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _freshDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: QuestvaleDB.version,
        singleInstance: false,
        onCreate: (db, _) => QuestvaleDB.createTables(db),
      ),
    );

// A v27 database: today's schema without the v28 columns and table.
Future<Database> _v27Db() async {
  final db = await _freshDb();
  for (final column in [
    Character.isTestColumnName,
    Character.clockOffsetMsColumnName,
    Character.freeCastingColumnName,
  ]) {
    await db.execute(
        'ALTER TABLE ${Character.characterTableName} DROP COLUMN $column');
  }
  await db.execute('DROP TABLE ${AppSetting.tableName}');
  return db;
}

void main() {
  sqfliteFfiInit();

  group('v28 migration', () {
    test('existing characters stay real, and it can run twice', () async {
      final db = await _v27Db();
      await CharacterRepository(db: db).insertCharacter(const Character(
        id: 'doug',
        name: 'Doug',
        characterClass: CharacterClass.mage,
        level: 40,
        gold: 1997,
        currentExp: 40,
        currentHealth: 61,
        actionPoints: 12,
      ));
      final before = await db.query(Character.characterTableName);

      await QuestvaleDB.migrateDevTestKit(db);
      await QuestvaleDB.migrateDevTestKit(db);

      final after = await db.query(Character.characterTableName);
      expect(after.length, 1);
      for (final key in before.first.keys) {
        expect(after.first[key], before.first[key], reason: key);
      }
      expect(after.first[Character.isTestColumnName], 0);
      expect(after.first[Character.clockOffsetMsColumnName], 0);
      expect(after.first[Character.freeCastingColumnName], 0);
      expect(await DevRepository(db: db).getFlags('doug'),
          isA<TestCharacterFlags>().having((f) => f.isTest, 'isTest', false));
      expect(await DevRepository(db: db).getDeveloperMode(), isFalse);
    });
  });

  group('test characters', () {
    late Database db;
    late CharacterCreationService service;

    setUp(() async {
      db = await _freshDb();
      service = CharacterCreationService(db: db);
    });

    test('sit outside the 5 and have their own cap', () async {
      for (var i = 0; i < maxCharacters; i++) {
        await service.create(name: 'R$i', characterClass: CharacterClass.mage);
      }
      for (var i = 0; i < maxTestCharacters; i++) {
        await service.create(
            name: 'T$i', characterClass: CharacterClass.mage, isTest: true);
      }
      await expectLater(
        service.create(
            name: 'T4', characterClass: CharacterClass.mage, isTest: true),
        throwsA(isA<CharacterCreationException>()
            .having((e) => e.block, 'block', CharacterCreationBlock.atCap)),
      );
      await expectLater(
        service.create(name: 'R6', characterClass: CharacterClass.mage),
        throwsA(isA<CharacterCreationException>()
            .having((e) => e.block, 'block', CharacterCreationBlock.atCap)),
      );
      final repo = CharacterRepository(db: db);
      expect(await repo.countCharacters(), maxCharacters);
      expect(await repo.countCharacters(test: true), maxTestCharacters);
      final summaries = await repo.getCharacterSummaries();
      expect(summaries.where((c) => c.isTest).length, maxTestCharacters);
    });

    test('a test character is flagged; a real one ignores dev writes',
        () async {
      final real = await service.create(
          name: 'Home', characterClass: CharacterClass.mage);
      final test = await service.create(
          name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
      final dev = DevRepository(db: db);

      await dev.setFreeCasting(real.id, true);
      await dev.setClockOffset(real.id, const Duration(hours: 5));
      await dev.setFreeCasting(test.id, true);
      await dev.setClockOffset(test.id, const Duration(hours: 5));

      final realFlags = await dev.getFlags(real.id);
      expect(realFlags.isTest, isFalse);
      expect(realFlags.freeCasting, isFalse);
      expect(realFlags.clockOffset, Duration.zero);
      final realRow = (await db.query(Character.characterTableName,
              where: 'id = ?', whereArgs: [real.id]))
          .first;
      expect(realRow[Character.clockOffsetMsColumnName], 0);

      final testFlags = await dev.getFlags(test.id);
      expect(testFlags.isTest, isTrue);
      expect(testFlags.freeCasting, isTrue);
      expect(testFlags.clockOffset, const Duration(hours: 5));
    });

    test('an ordinary character update keeps the test flag', () async {
      final test = await service.create(
          name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
      final repo = CharacterRepository(db: db);
      await repo.updateCharacter(test.copyWith(gold: 500, level: 30));
      expect((await DevRepository(db: db).getFlags(test.id)).isTest, isTrue);
    });
  });

  test('developer mode is a device setting', () async {
    final db = await _freshDb();
    final dev = DevRepository(db: db);
    expect(await dev.getDeveloperMode(), isFalse);
    await dev.setDeveloperMode(true);
    expect(await dev.getDeveloperMode(), isTrue);
    await dev.setDeveloperMode(false);
    expect(await dev.getDeveloperMode(), isFalse);
  });
}
