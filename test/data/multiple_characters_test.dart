import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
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

const _allTables = [
  'Characters',
  'Todos',
  'TodoTags',
  'TodoReminders',
  'CharacterTags',
  'CharacterStats',
  'MageMotes',
  'CharacterSkill',
  'Quests',
  'Encounters',
  'EncounterRewards',
  'Equipments',
  'EquipmentEncounterRewards',
  'StatModifiers',
  'Enemies',
  'ScheduledTimers',
  'StatusEffectInstances',
  'CharacterMaterials',
  'EncounterRewardMaterials',
  'CombatMarkers',
];

Future<Map<String, int>> _counts(Database db) async => {
      for (final t in _allTables)
        t: (await db.rawQuery('SELECT COUNT(*) AS n FROM $t')).first['n']
            as int,
    };

// Gives a character a row in every table it can own: a tagged to-do with a
// reminder, a quest mid-fight (enemy, attack and cooldown timers, statuses
// and markers on both sides, a reward with an item and a material), gear
// with a modifier, and materials.
Future<void> _fill(Database db, String c, String p) async {
  final now = DateTime(2026, 12, 27).millisecondsSinceEpoch;
  await db.insert('Todos', {'id': '${p}todo', 'characterId': c, 'name': 'T'});
  await db.insert(
      'CharacterTags', {'id': '${p}tag', 'characterId': c, 'name': 'Work'});
  await db.insert('TodoTags',
      {'id': '${p}tt', 'todoId': '${p}todo', 'characterTagId': '${p}tag'});
  await db.insert('TodoReminders',
      {'id': '${p}rem', 'todoId': '${p}todo', 'dateTime': now});
  await db.insert('Quests', {
    'id': '${p}q',
    'characterId': c,
    'zone': 'fieldlands',
    'numFloors': 1,
    'numEncountersCurFloor': 1,
    'curFloor': 1,
    'curEncounterNum': 1,
    'createdAt': now,
  });
  await db.insert('Encounters', {
    'id': '${p}enc',
    'encounterType': 0,
    'questId': '${p}q',
    'createdAt': now
  });
  await db.insert('Enemies', {
    'id': '${p}enemy',
    'enemyDataId': 'rat',
    'encounterId': '${p}enc',
    'currentHealth': 5,
    'position': 0
  });
  for (final t in [
    ['${p}move', '${p}enemy', ScheduledTimerKind.enemyMove.index],
    ['${p}cd', '$c:mage-1-arcane_bolt', ScheduledTimerKind.skillCooldown.index],
  ]) {
    await db.insert('ScheduledTimers', {
      'id': t[0],
      'ownerId': t[1],
      'encounterId': '${p}enc',
      'kind': t[2],
      'payload': '',
      'remainingWorkMs': 1,
      'segmentStartedAt': now,
      'nextTriggerAt': now,
    });
  }
  for (final owner in [c, '${p}enemy']) {
    await db
        .insert('StatusEffectInstances', {'ownerId': owner, 'effectType': 0});
    await db.insert('CombatMarkers', {'ownerId': owner, 'markerType': 0});
  }
  await db.insert('EncounterRewards', {
    'id': '${p}rw',
    'encounterId': '${p}enc',
    'questId': '${p}q',
    'xp': 1,
    'gold': 1
  });
  await db.insert('Equipments', {
    'id': '${p}gear',
    'characterId': c,
    'rarity': 0,
    'type': 0,
    'tier': 1,
    'attackPower': 1,
    'damageType': 0,
    'armorValue': 0,
  });
  await db.insert('StatModifiers',
      {'id': '${p}mod', 'location': 0, 'equipmentId': '${p}gear', 'type': 0});
  await db.insert('EquipmentEncounterRewards', {
    'id': '${p}eer',
    'encounterRewardId': '${p}rw',
    'equipmentId': '${p}gear'
  });
  await db.insert('EncounterRewardMaterials', {
    'id': '${p}erm',
    'encounterRewardId': '${p}rw',
    'questId': '${p}q',
    'materialId': 'copper-shard',
    'quantity': 1
  });
  await db.insert('CharacterMaterials',
      {'characterId': c, 'materialId': 'copper-shard', 'quantity': 3});
}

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
      for (final c in [CharacterClass.rogue]) {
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
      expect(block(0, 'Home', CharacterClass.warrior), isNull);
      expect(block(0, 'Home', CharacterClass.rogue),
          CharacterCreationBlock.classNotReady);
    });

    test('the Mage and the Warrior are playable (the Rogue waits on C11)', () {
      expect(CharacterClass.playable,
          {CharacterClass.mage, CharacterClass.warrior});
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

  group('deleting a character', () {
    test('removes every row it owns and leaves the other character alone',
        () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      final repo = service.characterRepository;
      final keep = await service.create(
          name: 'Home', characterClass: CharacterClass.mage);
      await _fill(db, keep.id, 'keep-');
      final before = await _counts(db);

      final gone = await service.create(
          name: 'Work', characterClass: CharacterClass.mage);
      await _fill(db, gone.id, 'gone-');
      final deletion = await repo.deleteCharacter(gone.id);

      expect(await _counts(db), before);
      expect(deletion.reminderIds, ['gone-rem']);
      expect(deletion.enemyWarningTimerIds, ['gone-move']);
      final kept = await repo.getCharacterById(keep.id);
      expect(kept.name, 'Home');
      expect(await repo.getActiveCharacterId(), keep.id);
      await db.close();
    });

    test('deleting the last character leaves none, freeing a slot', () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      final repo = service.characterRepository;
      final ids = [
        for (var i = 0; i < maxCharacters; i++)
          (await service.create(
                  name: 'C$i', characterClass: CharacterClass.mage))
              .id,
      ];
      await repo.deleteCharacter(ids.first);
      expect(await repo.countCharacters(), maxCharacters - 1);
      await service.create(name: 'New', characterClass: CharacterClass.mage);
      for (final id in [...ids.skip(1)]) {
        await repo.deleteCharacter(id);
      }
      expect(await repo.countCharacters(), 1);
      await db.close();
    });
  });

  group('renaming', () {
    test('changes only the name', () async {
      final db = await _freshDb();
      final service = CharacterCreationService(db: db);
      final c = await service.create(
          name: 'Home', characterClass: CharacterClass.mage);
      await service.characterRepository.renameCharacter(c.id, 'House');
      final after = await service.characterRepository.getCharacterById(c.id);
      expect(after.name, 'House');
      expect(after.toMap(), c.copyWith(name: 'House').toMap());
      await db.close();
    });
  });
}
