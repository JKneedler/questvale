import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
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

// A v26 database: today's schema minus the two v27 columns.
Future<Database> _v26Db() async {
  final db = await _freshDb();
  await db.execute(
      'ALTER TABLE ${Character.characterTableName} DROP COLUMN ${Character.createdAtColumnName}');
  await db.execute(
      'ALTER TABLE ${Character.characterTableName} DROP COLUMN ${Character.lastPlayedAtColumnName}');
  return db;
}

Character _character(String id, String name, {int level = 1}) => Character(
      id: id,
      name: name,
      characterClass: CharacterClass.mage,
      level: level,
      gold: 1997,
      currentExp: 40,
      currentHealth: 61,
      actionPoints: 12,
      themeId: 'violet-dusk',
    );

void main() {
  sqfliteFfiInit();

  group('v27 migration', () {
    test('the existing character survives untouched and becomes active',
        () async {
      final db = await _v26Db();
      await db.insert(Character.characterTableName,
          _character('doug', 'Doug', level: 12).toMap());
      final before = (await db.query(Character.characterTableName)).single;

      await QuestvaleDB.upgradeTables(db, 26, 27);

      final after = (await db.query(Character.characterTableName)).single;
      for (final key in before.keys) {
        expect(after[key], before[key], reason: key);
      }
      expect(after[Character.createdAtColumnName], isNotNull);
      expect(after[Character.lastPlayedAtColumnName], isNotNull);
      final repo = CharacterRepository(db: db);
      expect(await repo.getActiveCharacterId(), 'doug');
      final summaries = await repo.getCharacterSummaries();
      expect(summaries.single.name, 'Doug');
      expect(summaries.single.level, 12);
      await db.close();
    });

    test('keeps the first-read character active when there are several',
        () async {
      final db = await _v26Db();
      await db.insert(
          Character.characterTableName, _character('a', 'First').toMap());
      await db.insert(
          Character.characterTableName, _character('b', 'Second').toMap());
      await QuestvaleDB.migrateMultipleCharacters(db);
      final repo = CharacterRepository(db: db);
      expect(await repo.getActiveCharacterId(), 'a');
      expect((await repo.getCharacterSummaries()).map((c) => c.id), ['a', 'b']);
      await db.close();
    });

    test('running it twice changes nothing', () async {
      final db = await _v26Db();
      await db.insert(
          Character.characterTableName, _character('doug', 'Doug').toMap());
      await QuestvaleDB.migrateMultipleCharacters(db,
          now: DateTime(2026, 12, 27));
      final once = await db.query(Character.characterTableName);
      await QuestvaleDB.migrateMultipleCharacters(db,
          now: DateTime(2027, 1, 1));
      expect(await db.query(Character.characterTableName), once);
      await db.close();
    });
  });

  group('fresh install', () {
    test('seeds no character, so the select page shows', () async {
      final db = await _freshDb();
      final repo = CharacterRepository(db: db);
      expect(await repo.getActiveCharacter(), isNull);
      expect(await repo.countCharacters(), 0);
      await db.close();
    });
  });

  group('creating characters', () {
    test('a new Mage starts at level 1 with its starter kit and is active',
        () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      final created = await service.create(
          name: '  Work  ',
          characterClass: CharacterClass.mage,
          themeId: 'sunrise-peach');
      expect(created.name, 'Work');
      expect(created.level, 1);
      expect(created.gold, 0);
      expect(created.actionPoints, 0);
      expect(created.themeId, 'sunrise-peach');
      expect(created.equippedWeapon?.type, EquipmentType.staff);
      expect(created.activeSkillSlot1?.skillId, 'mage-1-arcane_bolt');
      expect(created.currentHealth, CharacterClass.mage.baseMaxHealth);
      expect(await service.characterRepository.getMageMotes(created.id),
          isNotNull);
      expect(
          await service.characterRepository.getActiveCharacterId(), created.id);
      await db.close();
    });

    test('the cap is 5: the sixth is refused', () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      for (var i = 0; i < maxCharacters; i++) {
        await service.create(name: 'C$i', characterClass: CharacterClass.mage);
      }
      expect(await service.characterRepository.countCharacters(), 5);
      await expectLater(
        service.create(name: 'Six', characterClass: CharacterClass.mage),
        throwsA(isA<CharacterCreationException>()
            .having((e) => e.block, 'block', CharacterCreationBlock.atCap)),
      );
      expect(await service.characterRepository.countCharacters(), 5);
      await db.close();
    });

    test('classes that are not built yet are refused', () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      for (final c in [CharacterClass.warrior, CharacterClass.rogue]) {
        await expectLater(
          service.create(name: 'X', characterClass: c),
          throwsA(isA<CharacterCreationException>().having(
              (e) => e.block, 'block', CharacterCreationBlock.classNotReady)),
        );
      }
      expect(await service.characterRepository.countCharacters(), 0);
      await db.close();
    });

    test('blockFor checks the cap, the class and the name', () {
      CharacterCreationBlock? block(int count, String name,
              [CharacterClass c = CharacterClass.mage]) =>
          CharacterCreationService.blockFor(
              existingCount: count, name: name, characterClass: c);
      expect(block(0, 'Home'), isNull);
      expect(block(4, 'Home'), isNull);
      expect(block(5, 'Home'), CharacterCreationBlock.atCap);
      expect(block(0, '   '), CharacterCreationBlock.emptyName);
      expect(block(0, 'a' * maxCharacterNameLength), isNull);
      expect(block(0, 'a' * (maxCharacterNameLength + 1)),
          CharacterCreationBlock.nameTooLong);
      expect(block(0, 'Home', CharacterClass.warrior),
          CharacterCreationBlock.classNotReady);
    });

    test('only the Mage is playable today', () {
      expect(CharacterClass.playable, {CharacterClass.mage});
      for (final c in CharacterClass.playable) {
        expect(c.starterSkillId, isNotNull, reason: '$c needs a starter skill');
      }
    });
  });

  group('switching', () {
    test('playing a character makes it active; order stays creation order',
        () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      final repo = service.characterRepository;
      final home = await service.create(
          name: 'Home',
          characterClass: CharacterClass.mage,
          now: DateTime(2026, 12, 1));
      final work = await service.create(
          name: 'Work',
          characterClass: CharacterClass.mage,
          now: DateTime(2026, 12, 2));
      expect(await repo.getActiveCharacterId(), work.id);

      await repo.markPlayed(home.id, now: DateTime(2026, 12, 3));
      expect((await repo.getActiveCharacter())?.name, 'Home');
      expect((await repo.getCharacterSummaries()).map((c) => c.name),
          ['Home', 'Work']);
      await db.close();
    });

    test('a running quest shows as In a quest', () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      final c = await service.create(
          name: 'Home', characterClass: CharacterClass.mage);
      await db.insert(Quest.questTableName, {
        Quest.idColumnName: 'q',
        Quest.characterIdColumnName: c.id,
        Quest.zoneColumnName: 'fieldlands',
        Quest.numFloorsColumnName: 1,
        Quest.numEncountersCurFloorColumnName: 1,
        Quest.curFloorColumnName: 1,
        Quest.curEncounterNumColumnName: 1,
        Quest.createdAtColumnName: DateTime.now().millisecondsSinceEpoch,
      });
      expect(
          (await service.characterRepository.getCharacterSummaries())
              .single
              .inQuest,
          isTrue);
      await db.close();
    });
  });
}
