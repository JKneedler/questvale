import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Eclipsed Citadel (B11, C8): Eclipse (+50% heals), the Priest's Smite,
// Close Ranks, the Inquisitor's Purge and Condemn, and the Eclipsed King's
// Kingsguard, The Oath, The Guard Kneels, Royal Decree and Total Eclipse.

class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  late QuestZone citadel;
  late SkillService skills;
  setUpAll(() async {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    citadel = data.questZones.firstWhere((z) => z.id == 'eclipsed-citadel');
    skills = SkillService(gameData: await GameData.load());
  });

  test('the zone data: roster, Eclipse, the Inquisitor and the King', () {
    expect(citadel.modifier!.id, ZoneModifiers.eclipse);
    expect(citadel.normalEnemies.map((e) => e.id).toSet(), {
      'citadel-squire',
      'eclipse-knight',
      'eclipse-priest',
      'standard-bearer',
      'tower-arbalest',
    });
    expect(citadel.miniBoss!.returns.map((r) => r.name),
        ['Purge', 'Condemn', 'Witness']);
    final king = citadel.boss!;
    expect(king.traitId, 'kingsguard');
    expect(king.companions, ['kingsguard', 'kingsguard']);
    expect(king.breaks.last.hook, 'guardKneels');
  });

  group('in a fight', () {
    late Database db;
    late Character player;
    late EnemyAttackSchedulingService engine;
    late StatusEffectService statuses;
    late EnemyRepository enemies;
    late QuestZone zone;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      player = await CharacterCreationService(db: db)
          .create(name: 'Lab', characterClass: CharacterClass.mage);
      player = await CharacterRepository(db: db).updateCharacter(
          player.copyWith(actionPoints: 30, currentHealth: 5000));
      engine = EnemyAttackSchedulingService(db: db)
        ..zoneModifierId = ZoneModifiers.eclipse;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.eclipse;
      enemies = EnemyRepository(db: db);
      zone = citadel;
    });

    tearDown(() => db.close());

    Future<Enemy> insert(String id, String dataId, int health,
        {int position = 0,
        int returnCount = 0,
        bool isSummoned = false,
        bool isElite = false}) async {
      final enemy = Enemy(
          id: id,
          enemyDataId: dataId,
          encounterId: 'enc',
          currentHealth: health,
          position: position,
          returnCount: returnCount,
          isSummoned: isSummoned,
          isElite: isElite);
      await enemies.insertEnemy(enemy);
      return enemy;
    }

    Future<Encounter> encounter() async => Encounter(
        id: 'enc',
        encounterType: EncounterType.finalBoss,
        questId: 'q',
        createdAt: Clock.now(),
        enemies: await enemies.getEnemiesByEncounterId('enc'));

    PlayerCombatStats stats() => PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: player.equippedEquipmentList);

    EnemyData? dataFor(Enemy e) => zone.dataFor(e);

    Future<ScheduledTimer> arm(Enemy enemy, {String? move}) async =>
        engine.scheduleNextMove(
            enemy: enemy,
            enemyData: dataFor(enemy)!,
            encounter: await encounter(),
            move: move);

    Future<void> attackNow(Enemy enemy, String move) async {
      await arm(enemy, move: move);
      await engine.forceAttackNow(enemy.id);
      await engine.reconcile(
          encounter: await encounter(),
          character:
              await CharacterRepository(db: db).getCharacterById(player.id),
          playerCombatStats: stats(),
          enemyDataFor: dataFor,
          zoneTier: 6,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.eclipse);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.eclipse);

    // A real cast of [skillId] on [target], cooldowns cleared first.
    Future<void> cast(String skillId, String target) async {
      await ScheduledTimerRepository(db: db)
          .deleteSkillCooldownsForCharacter(player.id);
      final combat = CombatService(db: db, questZone: zone, random: _NoRolls());
      final current =
          await CharacterRepository(db: db).getCharacterById(player.id);
      await combat.castSkill(
          skill: skills.getSkillById(skillId, level: 1),
          character: current,
          playerCombatStats: stats(),
          targets: [await enemies.getEnemyById(target)],
          encounterId: 'enc');
    }

    Future<int> hp(String id) async =>
        (await enemies.getEnemyById(id)).currentHealth;

    Future<int> shieldOn(String id) async =>
        (await statuses.statusEffectRepository
                .getInstance(id, StatusEffectType.shield))
            ?.magnitude
            .round() ??
        0;

    group('Eclipse', () {
      test('Smite heals the most-hurt other enemy 15%, never a boss', () async {
        final priest = await insert('p', 'eclipse-priest', 99);
        await insert('k', 'eclipse-knight', 50, position: 1);
        await insert('i', 'the-inquisitor', 100, position: 2);
        await attackNow(priest, 'Smite');
        expect(await hp('k'), 72); // 148 × 10% × 1.5 = 22.2 → 22
        expect(await hp('i'), 100);
      });

      test('your heals are +50%; Condemn then halves them', () async {
        final combat =
            CombatService(db: db, questZone: zone, random: _NoRolls());
        var me = await CharacterRepository(db: db)
            .updateCharacter(player.copyWith(currentHealth: 10));
        me = await combat.healCharacter(me, 10, 1000);
        expect(me.currentHealth, 25);
        final inquisitor =
            await insert('i', 'the-inquisitor', 870, returnCount: 2);
        await attackNow(inquisitor, 'Condemn');
        me = await CharacterRepository(db: db).getCharacterById(player.id);
        final before = me.currentHealth;
        me = await combat.healCharacter(me, 10, 100000);
        expect(me.currentHealth - before, 8); // 10 × 1.5 × 0.5 = 7.5 → 8
      });
    });

    test('Close Ranks Shields every other enemy 15% of its health', () async {
      final bearer = await insert('b', 'standard-bearer', 111);
      await insert('k', 'eclipse-knight', 148, position: 1);
      await insert('s', 'citadel-squire', 59, position: 2);
      await attackNow(bearer, 'Close Ranks');
      expect(await shieldOn('k'), 22);
      expect(await shieldOn('s'), 9);
      expect(await shieldOn('b'), 0);
    });

    test('Purge removes every status and mark you put on him', () async {
      final inquisitor =
          await insert('i', 'the-inquisitor', 870, returnCount: 1);
      await statuses.applyFreeze(
          targetId: 'i',
          encounterId: 'enc',
          duration: const Duration(hours: 2));
      await statuses.applyExposed(
          targetId: 'i',
          encounterId: 'enc',
          duration: const Duration(hours: 2));
      await statuses.setMarker('i', CombatMarkerType.open);
      await statuses.setMarker('i', CombatMarkerType.dormantToxin, stacks: 3);
      await attackNow(inquisitor, 'Purge');
      expect(await statuses.isFrozen('i'), isFalse);
      expect(await statuses.isExposed('i'), isFalse);
      expect(await statuses.hasMarker('i', CombatMarkerType.open), isFalse);
      expect(await statuses.hasMarker('i', CombatMarkerType.dormantToxin),
          isFalse);
    });

    test('Total Eclipse drops your damage-reduction cap to 50%', () async {
      final king = await insert('king', 'the-eclipsed-king', 760);
      await statuses.applySlow(
          targetId: 'king',
          encounterId: 'enc',
          affectedTimerKind: ScheduledTimerKind.enemyMove,
          duration: const Duration(hours: 4));
      Future<double> reduction() => engine.attackDamageReduction(
          attackerId: 'king',
          defenderId: player.id,
          cap: 0.75,
          controlledReduction: 0.7,
          livingEnemyIds: const ['king']);
      expect(await reduction(), closeTo(0.7, 1e-9));
      await attackNow(king, 'Total Eclipse');
      expect(await reduction(), 0.5);
    });

    group('the Eclipsed King', () {
      setUp(() async {
        await insert('king', 'the-eclipsed-king', 760);
        await insert('g1', 'kingsguard', 250, position: 1);
        await insert('g2', 'kingsguard', 240, position: 2);
      });

      test('Kingsguard: the healthiest guard that can guard takes the hit',
          () async {
        await cast('mage-1-firebolt', 'king');
        expect(await hp('king'), 760);
        expect(await hp('g1'), lessThan(250));
        expect(await hp('g2'), 240);
        // A Staggered guard can't guard; an Exposed one neither.
        await statuses.setMarker('g1', CombatMarkerType.staggered);
        final g1 = await hp('g1');
        await cast('mage-1-firebolt', 'king');
        expect(await hp('g1'), g1);
        expect(await hp('g2'), lessThan(240));
        await statuses.applyExposed(
            targetId: 'g2',
            encounterId: 'enc',
            duration: const Duration(hours: 2));
        await cast('mage-1-firebolt', 'king');
        expect(await hp('king'), lessThan(760));
      });

      test('The Oath Shields both guards 20%; Royal Decree comes next',
          () async {
        await enemies.updateEnemy(
            (await enemies.getEnemyById('king')).copyWith(currentHealth: 500));
        await resolve();
        expect(await shieldOn('g1'), 50);
        expect(await shieldOn('g2'), 50);
        expect(await shieldOn('king'), 0);
        expect(
            (await statuses.getMarker('king', CombatMarkerType.nextMove))
                ?.refId,
            'Royal Decree');
      });

      test('The Guard Kneels: 80 Shield per living guard, then no guarding',
          () async {
        await enemies.updateEnemy(
            (await enemies.getEnemyById('g2')).copyWith(currentHealth: 0));
        await enemies.updateEnemy(
            (await enemies.getEnemyById('king')).copyWith(currentHealth: 250));
        await resolve();
        expect(await shieldOn('king'), 80);
        expect(
            await statuses.hasMarker('king', CombatMarkerType.knelt), isTrue);
        await statuses.absorbDamage('king', 80);
        await cast('mage-1-firebolt', 'king');
        expect(await hp('king'), lessThan(250));
      });

      test('Eclipse Rite heals every enemy 15% of its health', () async {
        final king = await enemies.getEnemyById('king');
        await enemies.updateEnemy(king.copyWith(currentHealth: 600));
        await enemies.updateEnemy(
            (await enemies.getEnemyById('g1')).copyWith(currentHealth: 100));
        await attackNow(await enemies.getEnemyById('king'), 'Eclipse Rite');
        expect(await hp('king'), 714); // 76 × 1.5 = 114
        expect(await hp('g1'), 138); // 25 × 1.5 = 37.5 → 38
      });

      test('Royal Decree pulls each guard to land within 30 minutes', () async {
        for (final id in ['g1', 'g2']) {
          await arm(await enemies.getEnemyById(id));
        }
        await attackNow(await enemies.getEnemyById('king'), 'Royal Decree');
        for (final id in ['g1', 'g2']) {
          final timer = await ScheduledTimerRepository(db: db)
              .getTimerForOwner(id, ScheduledTimerKind.enemyMove);
          expect(timer!.nextTriggerAt.difference(Clock.now()).inMinutes,
              lessThanOrEqualTo(30));
        }
      });
    });
  });
}
