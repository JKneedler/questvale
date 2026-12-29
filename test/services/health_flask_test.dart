import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/potions/potions_sheet.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/flask_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The Health Flask (vault: Potions/Overview, "Health Flask"; C3).

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('tiers', () {
    test('six tiers, 25% x2 up to 35% x5', () {
      expect(HealthFlask.tiers, hasLength(6));
      final totals = [
        for (final f in HealthFlask.tiers) (f.heal * f.charges * 100).round()
      ];
      expect(totals, [50, 75, 90, 120, 140, 175]);
      expect(HealthFlask.ofTier(0).tier, 1);
      expect(HealthFlask.ofTier(9).tier, 6);
    });

    test('Flask Potency multiplies the sip, rounded half to even', () {
      final flask = HealthFlask.ofTier(1);
      expect(flask.sipFor(100), 25);
      expect(flask.sipFor(100, potency: 0.1), 28); // 27.5 -> 28
      expect(flask.sipFor(60), 15);
      expect(flask.sipFor(62), 16); // 15.5 -> 16
      expect(flask.sipFor(58), 14); // 14.5 -> 14
    });
  });

  group('with a character in a quest', () {
    late Database db;
    late String characterId;
    late CharacterRepository characters;
    late FlaskService flask;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characterId = (await CharacterCreationService(db: db)
              .create(name: 'Lab', characterClass: CharacterClass.mage))
          .id;
      characters = CharacterRepository(db: db);
      flask = FlaskService(db: db);
    });

    tearDown(() => db.close());

    Future<void> startQuest([String id = 'q']) =>
        QuestRepository(db: db).insertQuest(Quest(
            id: id,
            zoneId: 'fieldlands',
            characterId: characterId,
            numFloors: 1,
            numEncountersCurFloor: 6,
            curFloor: 1,
            curEncounterNum: 1,
            createdAt: DateTime(2026)));

    Future<void> setHealth(int hp) async {
      final c = await characters.getCharacterById(characterId);
      await characters.updateCharacter(c.copyWith(currentHealth: hp));
    }

    test('a new character starts with a Tier I flask', () async {
      expect((await flask.flaskOf(characterId)).tier, 1);
    });

    test('only in a running quest', () async {
      await setHealth(10);
      final result = await flask.drink(characterId, maxHealth: 60);
      expect(result.outcome, FlaskDrinkOutcome.noQuest);
      expect((await flask.statusOf(characterId)).inQuest, isFalse);
    });

    test('heals a share of max health and spends a charge', () async {
      await startQuest();
      await setHealth(10);
      final result = await flask.drink(characterId, maxHealth: 60);
      expect(result.outcome, FlaskDrinkOutcome.drank);
      expect(result.healed, 15);
      expect(result.chargesLeft, 1);
      expect(
          (await characters.getCharacterById(characterId)).currentHealth, 25);
    });

    test('the Citadel\'s Eclipse heals half again (through healCharacter)',
        () async {
      final gameData = await GameData.load();
      final citadel = gameData.zoneById('eclipsed-citadel')!;
      await startQuest();
      await setHealth(10);
      final result = await FlaskService(db: db, questZone: citadel)
          .drink(characterId, maxHealth: 60);
      expect(result.healed, 22); // 15 x 1.5 = 22.5 -> 22
    });

    test('never past max health', () async {
      await startQuest();
      await setHealth(55);
      final result = await flask.drink(characterId, maxHealth: 60);
      expect(result.healed, 5);
      expect(
          (await characters.getCharacterById(characterId)).currentHealth, 60);
    });

    test('not at full health, and not once defeated', () async {
      await startQuest();
      await setHealth(60);
      expect((await flask.drink(characterId, maxHealth: 60)).outcome,
          FlaskDrinkOutcome.fullHealth);
      await setHealth(0);
      expect((await flask.drink(characterId, maxHealth: 60)).outcome,
          FlaskDrinkOutcome.defeated);
      expect((await flask.statusOf(characterId)).chargesLeft, 2);
    });

    test('runs dry, refills at a Campfire', () async {
      await startQuest();
      await setHealth(1);
      await flask.drink(characterId, maxHealth: 60);
      await flask.drink(characterId, maxHealth: 60);
      expect((await flask.drink(characterId, maxHealth: 60)).outcome,
          FlaskDrinkOutcome.empty);
      await flask.refill(characterId);
      expect((await flask.statusOf(characterId)).chargesLeft, 2);
    });

    test('a new quest starts full', () async {
      await startQuest();
      await setHealth(1);
      await flask.drink(characterId, maxHealth: 60);
      final quest = (await QuestRepository(db: db).getQuest(characterId))!;
      await QuestRepository(db: db).deleteQuest(quest);
      await startQuest('q2');
      expect((await flask.statusOf(characterId)).chargesLeft, 2);
    });

    test('saving an older quest object can\'t refill the flask', () async {
      await startQuest();
      final stale = (await QuestRepository(db: db).getQuest(characterId))!;
      await setHealth(1);
      await flask.drink(characterId, maxHealth: 60);
      await QuestRepository(db: db)
          .updateQuest(stale.copyWith(curEncounterNum: 2));
      expect((await flask.statusOf(characterId)).chargesLeft, 1);
    });

    test('a higher tier has more charges; character saves keep the tier',
        () async {
      await PotionRepository(db: db).setFlaskTier(characterId, 6);
      final c = await characters.getCharacterById(characterId);
      await characters.updateCharacter(c.copyWith(gold: 5));
      final status = await flask.statusOf(characterId);
      expect(status.flask.tier, 6);
      expect(status.chargesLeft, 5);
    });

    test('block reasons', () {
      final status = FlaskStatus(
          flask: HealthFlask.ofTier(1), chargesLeft: 2, inQuest: true);
      expect(
          flaskBlockReason(status, currentHealth: 10, maxHealth: 60), isNull);
      expect(flaskBlockReason(status, currentHealth: 60, maxHealth: 60),
          isNotNull);
      expect(
          flaskBlockReason(
              FlaskStatus(
                  flask: HealthFlask.ofTier(1), chargesLeft: 0, inQuest: true),
              currentHealth: 10,
              maxHealth: 60),
          isNotNull);
    });
  });

  test('the v41 migration adds both columns, twice safely', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
            version: 1,
            singleInstance: false,
            onCreate: (db, _) async {
              await db.execute(
                  'CREATE TABLE ${Character.characterTableName}(id VARCHAR PRIMARY KEY)');
              await db.execute(
                  'CREATE TABLE ${Quest.questTableName}(id VARCHAR PRIMARY KEY)');
              await db.insert(Character.characterTableName, {'id': 'c'});
            }));
    await QuestvaleDB.migrateHealthFlask(db);
    await QuestvaleDB.migrateHealthFlask(db);
    expect(await PotionRepository(db: db).getFlaskTier('c'), 1);
    await db.close();
  });
}
