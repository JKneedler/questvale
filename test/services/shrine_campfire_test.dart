import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/shrine_blessing.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Shrine blessings and the Campfire (vault: Quests/Overview, "Shrine Room"
// and "Campfire"; decided 2026-12-28, C6).

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('offerFor', () {
    test('offers two different blessings, the same two every time', () {
      for (var i = 0; i < 200; i++) {
        final offer = ShrineBlessing.offerFor('enc-$i');
        expect(offer, hasLength(2));
        expect(offer[0], isNot(offer[1]));
        expect(ShrineBlessing.offerFor('enc-$i'), offer);
      }
    });

    test('every blessing turns up across shrines', () {
      final seen = <ShrineBlessing>{};
      for (var i = 0; i < 200; i++) {
        seen.addAll(ShrineBlessing.offerFor('enc-$i'));
      }
      expect(seen, ShrineBlessing.values.toSet());
    });
  });

  test('a Campfire heals half of max health, never past it', () {
    expect(QuestEncounterCubit.campfireHealth(10, 50), 35);
    expect(QuestEncounterCubit.campfireHealth(40, 50), 50);
    expect(QuestEncounterCubit.campfireHealth(0, 51), 26);
  });

  group('with a character', () {
    late GameData gameData;
    setUpAll(() async => gameData = await GameData.load());

    late Database db;
    late StatusEffectService effects;
    late String characterId;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      effects = StatusEffectService(db: db);
      characterId = (await CharacterCreationService(db: db)
              .create(name: 'Lab', characterClass: CharacterClass.mage))
          .id;
    });

    tearDown(() => db.close());

    Encounter fight() => Encounter(
        id: 'enc',
        encounterType: EncounterType.genericCombat,
        questId: 'q',
        createdAt: DateTime(2026));

    test('a blessing lasts three won fights, then goes', () async {
      await effects.bless(characterId, ShrineBlessing.fortune);
      expect(await effects.blessingOf(characterId), ShrineBlessing.fortune);
      expect(await effects.blessingFightsLeft(characterId), 3);
      for (var left = 2; left >= 0; left--) {
        await effects.countDownBlessing(characterId);
        expect(await effects.blessingFightsLeft(characterId), left);
      }
      expect(await effects.blessingOf(characterId), isNull);
    });

    test('a new blessing replaces the old one', () async {
      await effects.bless(characterId, ShrineBlessing.might);
      await effects.countDownBlessing(characterId);
      await effects.bless(characterId, ShrineBlessing.haste);
      expect(await effects.blessingOf(characterId), ShrineBlessing.haste);
      expect(await effects.blessingFightsLeft(characterId), 3);
    });

    test('each blessing does only its own thing', () async {
      Future<List<double>> numbers() async => [
            await effects.selfBuffDamageBonus(characterId),
            (await effects.damageReductionSources(
                    attackerId: 'enemy', defenderId: characterId))
                .fold<double>(0, (a, b) => a + b),
            await effects.blessingCooldownReduction(characterId),
            await effects.blessingFightGain(characterId),
          ];
      expect(await numbers(), [0, 0, 0, 0]);
      await effects.bless(characterId, ShrineBlessing.might);
      expect(await numbers(), [0.20, 0, 0, 0]);
      await effects.bless(characterId, ShrineBlessing.warding);
      expect(await numbers(), [0, 0.15, 0, 0]);
      await effects.bless(characterId, ShrineBlessing.haste);
      expect(await numbers(), [0, 0, 0.20, 0]);
      await effects.bless(characterId, ShrineBlessing.fortune);
      expect(await numbers(), [0, 0, 0, 0.25]);
      // Warding guards the player, not an enemy the player hits.
      expect(
          await effects.damageReductionSources(
              attackerId: characterId, defenderId: 'enemy'),
          isEmpty);
    });

    test('Haste shortens the cooldowns of casts', () async {
      await CharacterRepository(db: db).updateCharacter(
          (await CharacterRepository(db: db).getCharacterById(characterId))
              .copyWith(actionPoints: 10));
      await effects.bless(characterId, ShrineBlessing.haste);
      final character =
          await CharacterRepository(db: db).getCharacterById(characterId);
      final result = await CombatService(db: db).castSkill(
        skill:
            SkillService(gameData: gameData).getSkillById('mage-1-frost_armor'),
        character: character,
        playerCombatStats: PlayerCombatStats(
            playerLevel: 1,
            characterClass: CharacterClass.mage,
            equipments: character.equippedEquipmentList),
        targets: const [],
        encounterId: 'enc',
      );
      expect(result.wasCast, isTrue);
      final cooldown = await ScheduledTimerRepository(db: db).getTimerForOwner(
          CombatService.cooldownOwnerId(characterId, 'mage-1-frost_armor'),
          ScheduledTimerKind.skillCooldown);
      // Frost Armor's 6h, 20% shorter.
      expect(cooldown!.remainingWorkMs,
          closeTo(const Duration(hours: 6).inMilliseconds * 0.8, 1000));
    });

    test('a blessing and Plague outlast a fight, but not the quest', () async {
      await effects.bless(characterId, ShrineBlessing.might);
      await effects.setMarker(characterId, CombatMarkerType.plague, refId: 'q');
      await effects.setMarker(characterId, CombatMarkerType.undyingSpent);

      await effects.clearEncounterEffects(fight(), characterId);
      expect(await effects.blessingOf(characterId), ShrineBlessing.might);
      expect(await effects.getMarker(characterId, CombatMarkerType.plague),
          isNotNull);
      // Fight-long markers still go.
      expect(
          await effects.getMarker(characterId, CombatMarkerType.undyingSpent),
          isNull);

      await effects.clearEncounterEffects(fight(), characterId,
          endingQuest: true);
      expect(await effects.blessingOf(characterId), isNull);
      expect(await effects.getMarker(characterId, CombatMarkerType.plague),
          isNull);
    });

    test('clearQuestMarkers ends only the quest-long markers', () async {
      await effects.bless(characterId, ShrineBlessing.might);
      await effects.setMarker(characterId, CombatMarkerType.undyingSpent);
      await effects.clearQuestMarkers(characterId);
      expect(await effects.blessingOf(characterId), isNull);
      expect(
          await effects.getMarker(characterId, CombatMarkerType.undyingSpent),
          isNotNull);
    });
  });

  test('the v36 migration adds the room-floor columns, and runs twice',
      () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await db.execute('CREATE TABLE ${Quest.questTableName} (id TEXT)');
    await db.insert(Quest.questTableName, {'id': 'q'});
    await QuestvaleDB.migrateQuestRoomFloors(db);
    await QuestvaleDB.migrateQuestRoomFloors(db);
    final columns =
        (await db.rawQuery('PRAGMA table_info(${Quest.questTableName})'))
            .map((c) => c['name'])
            .toSet();
    expect(
        columns,
        containsAll(
            [Quest.shrineFloorColumnName, Quest.campfireFloorColumnName]));
    final row = (await db.query(Quest.questTableName)).single;
    expect(row[Quest.shrineFloorColumnName], isNull);
    await db.close();
  });
}
