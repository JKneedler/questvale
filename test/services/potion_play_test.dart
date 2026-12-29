import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/potion_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Misc potions in play (vault: Potions/Overview; C3): the loadout, one
// drink per quest, buffs that count fights, and each effect in its pool.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  QuestPotion drunk(String id, {int level = 1, int fights = 3}) => QuestPotion(
      questId: 'q',
      characterId: 'c',
      potionId: id,
      level: level,
      fightsLeft: fights);

  group('bonuses', () {
    test('only running buffs count; every resist adds to all three', () {
      final bonuses = PotionBonuses.of([
        drunk('voidmoss-elixir', level: 5),
        drunk('wildheart-tonic'),
        drunk('stoneskin-draught', fights: 0),
      ]);
      expect(bonuses.fireResist, closeTo(0.20, 1e-9));
      expect(bonuses.iceResist, closeTo(0.20, 1e-9));
      expect(bonuses.poisonResist, closeTo(0.20, 1e-9));
      expect(bonuses.damageReduction, closeTo(0.10, 1e-9));
      expect(bonuses.damage, closeTo(0.10, 1e-9));
      expect(PotionBonuses.of([]).isEmpty, isTrue);
    });

    test('stats add them under the usual caps', () {
      PlayerCombatStats stats(PotionBonuses b) => PlayerCombatStats(
          playerLevel: 20,
          characterClass: CharacterClass.mage,
          equipments: const [],
          potionBonuses: b);
      expect(
          stats(const PotionBonuses(fireResist: 0.3))
              .resistFor(DamageType.fire),
          closeTo(0.3, 1e-9));
      expect(
          stats(const PotionBonuses(fireResist: 0.9))
              .resistFor(DamageType.fire),
          closeTo(0.75, 1e-9));
      expect(
          stats(const PotionBonuses(fireResist: 0.3))
              .resistFor(DamageType.physical),
          0);
      expect(stats(const PotionBonuses(tenacity: 0.5)).tenacityMultiplier,
          closeTo(0.5, 1e-9));
      expect(stats(const PotionBonuses(tenacity: 2)).tenacityMultiplier,
          closeTo(0.25, 1e-9));
      expect(
          stats(const PotionBonuses(statusDuration: 0.3))
              .statusDurationMultiplier,
          closeTo(1.3, 1e-9));
    });
  });

  group('with a character', () {
    late Database db;
    late String characterId;
    late PotionService potions;
    late PotionRepository repository;
    late StatusEffectService statuses;
    late CharacterRepository characters;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characterId = (await CharacterCreationService(db: db)
              .create(name: 'Brewer', characterClass: CharacterClass.mage))
          .id;
      potions = PotionService(db: db);
      repository = PotionRepository(db: db);
      statuses = StatusEffectService(db: db);
      characters = CharacterRepository(db: db);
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

    Future<void> startFight() =>
        EncounterRepository(db: db).insertEncounter(Encounter(
            id: 'enc',
            encounterType: EncounterType.genericCombat,
            questId: 'q',
            createdAt: DateTime(2026)));

    Future<void> endQuest() async {
      final quest = (await QuestRepository(db: db).getQuest(characterId))!;
      await QuestRepository(db: db)
          .updateQuest(quest.copyWith(completedAt: DateTime(2026, 2)));
    }

    // Brews [ids] at [level] and equips them in order.
    Future<void> carry(List<String> ids, {int level = 1}) async {
      for (var i = 0; i < ids.length; i++) {
        await repository.setPotionLevel(characterId, ids[i], level);
        await repository.setSlot(characterId, ids[i], i);
      }
    }

    Future<PotionDrinkResult> drink(String id, {int characterLevel = 40}) =>
        potions.drink(characterId, id,
            characterLevel: characterLevel, maxHealth: 100, shieldCap: 100);

    test('slots: none below level 20, then by Brewing Rank', () async {
      await repository.setPotionLevel(characterId, 'wildheart-tonic', 1);
      expect((await potions.loadoutOf(characterId, 19)).slotCount, 0);
      expect((await potions.loadoutOf(characterId, 20)).slotCount, 1);
      expect(
          await potions.equip(characterId, 'wildheart-tonic', 1,
              characterLevel: 20),
          isFalse);
      expect(
          await potions.equip(characterId, 'wildheart-tonic', 0,
              characterLevel: 20),
          isTrue);
      expect((await potions.loadoutOf(characterId, 20)).slots.single?.potionId,
          'wildheart-tonic');
      await repository.setPotionLevel(characterId, 'mireleaf-antidote', 9);
      expect((await potions.loadoutOf(characterId, 20)).slotCount, 2);
    });

    test('a slot holds one potion; the loadout is locked in a quest', () async {
      await repository.setPotionLevel(characterId, 'wildheart-tonic', 5);
      await repository.setPotionLevel(characterId, 'mireleaf-antidote', 5);
      await potions.equip(characterId, 'wildheart-tonic', 0,
          characterLevel: 40);
      await potions.equip(characterId, 'mireleaf-antidote', 0,
          characterLevel: 40);
      final loadout = await potions.loadoutOf(characterId, 40);
      expect(loadout.slots.first?.potionId, 'mireleaf-antidote');
      expect(
          loadout.owned.firstWhere((p) => p.potionId == 'wildheart-tonic').slot,
          isNull);
      await startQuest();
      expect(
          await potions.equip(characterId, 'wildheart-tonic', 1,
              characterLevel: 40),
          isFalse);
    });

    test('drunk once per quest, ready again in the next', () async {
      await carry(['wildheart-tonic']);
      expect(
          (await drink('wildheart-tonic')).outcome, PotionDrinkOutcome.noQuest);
      await startQuest();
      expect((await drink('mireleaf-antidote')).outcome,
          PotionDrinkOutcome.notEquipped);
      expect((await drink('wildheart-tonic')).drank, isTrue);
      expect((await drink('wildheart-tonic')).outcome, PotionDrinkOutcome.used);
      expect(
          (await potions.bonusesFor(characterId)).damage, closeTo(0.10, 1e-9));
      // The quest ends: its buffs end with it.
      await endQuest();
      expect((await potions.bonusesFor(characterId)).isEmpty, isTrue);
      await QuestRepository(db: db)
          .deleteQuest((await QuestRepository(db: db).getQuest(characterId))!);
      await startQuest('q2');
      expect((await drink('wildheart-tonic')).drank, isTrue);
      expect(await repository.getQuestPotions('q'), isEmpty);
    });

    test('a buff lasts three won fights', () async {
      await carry(['wildheart-tonic']);
      await startQuest();
      await drink('wildheart-tonic');
      for (var left = 2; left >= 0; left--) {
        await potions.countDownFight(characterId);
        final row = (await repository.getQuestPotions('q')).single;
        expect(row.fightsLeft, left);
      }
      expect((await potions.bonusesFor(characterId)).isEmpty, isTrue);
    });

    test('+% damage and damage reduction join their pools', () async {
      await carry(['prism-draught'], level: 5);
      await startQuest();
      await drink('prism-draught');
      expect(
          await statuses.selfBuffDamageBonus(characterId), closeTo(0.16, 1e-9));
      // Reduction only on hits the player takes.
      expect(
          await statuses.damageReductionSources(
              attackerId: 'enemy', defenderId: characterId),
          contains(closeTo(0.10, 1e-9)));
      expect(
          await statuses.damageReductionSources(
              attackerId: characterId, defenderId: 'enemy'),
          isEmpty);
    });

    test('Fieldgrass Tonic cleanses the longest status first', () async {
      await carry(['fieldgrass-tonic']);
      await startQuest();
      await startFight();
      await statuses.applySlow(
          targetId: characterId,
          encounterId: 'enc',
          affectedTimerKind: ScheduledTimerKind.skillCooldown,
          duration: const Duration(hours: 1));
      await statuses.applyWeakness(
          targetId: characterId,
          encounterId: 'enc',
          damageType: DamageType.fire,
          amount: 0.1,
          duration: const Duration(hours: 5));
      final result = await drink('fieldgrass-tonic');
      expect(result.cleansed, 1);
      final left = await statuses.statusEffectRepository
          .getInstancesForOwner(characterId);
      expect(left.map((e) => e.effectType), [StatusEffectType.slow]);
      // A pure cleanse leaves no buff.
      expect((await repository.getQuestPotions('q')).single.fightsLeft, 0);
    });

    test('Nightshade Purge clears the timed marks too', () async {
      await carry(['nightshade-purge']);
      await startQuest();
      await statuses.setMarker(characterId, CombatMarkerType.condemned,
          stacks: 6, setAt: DateTime.now());
      final result = await drink('nightshade-purge');
      expect(result.cleansed, 1);
      expect(await statuses.getMarker(characterId, CombatMarkerType.condemned),
          isNull);
      expect((await potions.bonusesFor(characterId)).damageReduction,
          closeTo(0.05, 1e-9));
    });

    test('Brine Elixir: a Shield that carries what is left between fights',
        () async {
      await carry(['brine-elixir']);
      await startQuest();
      await startFight();
      final result = await drink('brine-elixir');
      expect(result.shield, 10);
      Future<int> shield() async =>
          (await statuses.statusEffectRepository
                  .getInstance(characterId, StatusEffectType.shield))
              ?.magnitude
              .round() ??
          0;
      expect(await shield(), 10);
      // Half of it is absorbed, then the fight is won.
      await statuses.stripShield(characterId, 4);
      await potions.countDownFight(characterId);
      expect((await repository.getQuestPotions('q')).single.shieldLeft, 6);
      // Next fight: what's left comes back.
      await statuses.removeEffect(characterId, StatusEffectType.shield);
      await potions.onFightStart(characterId, 'enc2', shieldCap: 100);
      expect(await shield(), 6);
    });

    test('drunk outside a fight, the Shield waits for the next one', () async {
      await carry(['brine-elixir'], level: 5);
      await startQuest();
      expect((await drink('brine-elixir')).shield, 20);
      expect(
          await statuses.statusEffectRepository
              .getInstance(characterId, StatusEffectType.shield),
          isNull);
      await potions.onFightStart(characterId, 'enc', shieldCap: 100);
      expect(
          (await statuses.statusEffectRepository
                  .getInstance(characterId, StatusEffectType.shield))!
              .magnitude,
          20);
    });

    test('Unmake ends the running potion with the most fights left', () async {
      await carry(['wildheart-tonic', 'mireleaf-antidote'], level: 5);
      await repository.setPotionLevel(characterId, 'stoneskin-draught', 5);
      await startQuest();
      await drink('wildheart-tonic');
      await potions.countDownFight(characterId);
      await drink('mireleaf-antidote');
      await statuses.unmakeSelfBuff(characterId);
      final rows = {
        for (final r in await repository.getQuestPotions('q'))
          r.potionId: r.fightsLeft
      };
      expect(rows, {'wildheart-tonic': 2, 'mireleaf-antidote': 0});
    });

    test('deleting the character deletes its drinks', () async {
      await carry(['wildheart-tonic']);
      await startQuest();
      await drink('wildheart-tonic');
      await characters.deleteCharacter(characterId);
      expect(await repository.getQuestPotions('q'), isEmpty);
    });
  });

  test('the v43 migration is safe twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await QuestvaleDB.migrateQuestPotions(db);
    await QuestvaleDB.migrateQuestPotions(db);
    expect(await PotionRepository(db: db).getQuestPotions('q'), isEmpty);
    await db.close();
  });
}
