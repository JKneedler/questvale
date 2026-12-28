import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Howling Steppe (B11, C8): Howling wind (quick timers, off balance),
// Pack lunges, Greymane's Alpha's Fury, Howl's limit and The Hunt Begins,
// and Khara's opening return.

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

  late QuestZone steppe;
  setUpAll(() {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    steppe = data.questZones.firstWhere((z) => z.id == 'howling-steppe');
  });

  test('the zone data: roster, Howling wind, Khara and Greymane', () {
    expect(steppe.modifier!.id, ZoneModifiers.howlingWind);
    expect(steppe.normalEnemies.map((e) => e.id).toSet(), {
      'steppe-jackal',
      'thunder-bison',
      'dire-wolf',
      'nomad-skirmisher',
      'wind-shaman',
    });
    for (final id in ['steppe-jackal', 'dire-wolf']) {
      expect(steppe.enemies.firstWhere((e) => e.id == id).traitId, pack);
    }
    final khara = steppe.miniBoss!;
    expect(khara.traitId, pack);
    expect(khara.withReturns(1).openingMoveFor(1), 'Rally the Band');
    final greymane = steppe.boss!;
    expect(greymane.traitId, 'alphasFury');
    expect(greymane.companions, ['greymanes-kin', 'greymanes-kin']);
    expect(greymane.breaks.single.hook, 'huntBegins');
    final howlMove = greymane.attacks.firstWhere((a) => a.name == howl);
    expect(howlMove.effects.single.limit, 2);
  });

  group('in a fight', () {
    late Database db;
    late Character player;
    late EnemyAttackSchedulingService engine;
    late StatusEffectService statuses;
    late EnemyRepository enemies;
    var outcome = EnemyAttackOutcome.hit;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      player = await CharacterCreationService(db: db)
          .create(name: 'Lab', characterClass: CharacterClass.mage);
      outcome = EnemyAttackOutcome.hit;
      engine = EnemyAttackSchedulingService(
          db: db, decideAttack: (enemy, attack) async => outcome)
        ..zoneModifierId = ZoneModifiers.howlingWind;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.howlingWind;
      enemies = EnemyRepository(db: db);
    });

    tearDown(() => db.close());

    Future<Enemy> insert(String id, String dataId, int health,
        {int position = 0, int returnCount = 0}) async {
      final enemy = Enemy(
          id: id,
          enemyDataId: dataId,
          encounterId: 'enc',
          currentHealth: health,
          position: position,
          returnCount: returnCount);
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

    EnemyData? dataFor(Enemy e) => steppe.dataFor(e);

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
          zoneTier: 3,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.howlingWind);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.howlingWind);

    Future<ScheduledTimer> timerOf(String id) async =>
        (await engine.scheduledTimerRepository
            .getTimerForOwner(id, ScheduledTimerKind.enemyMove))!;

    Future<void> kill(String id) async => enemies.updateEnemy(
        (await enemies.getEnemyById(id)).copyWith(currentHealth: 0));

    group('Howling wind', () {
      test('every base timer runs at ×0.8', () async {
        final jackal = await insert('jackal', 'steppe-jackal', 21);
        final timer = await arm(jackal);
        expect(timer.remainingWorkMs, const Duration(hours: 2).inMilliseconds);
        engine.zoneModifierId = null;
        expect((await arm(jackal)).remainingWorkMs,
            const Duration(hours: 2, minutes: 30).inMilliseconds);
      });

      test('a hit leaves its attacker off balance until its next attack',
          () async {
        final bison = await insert('bison', 'thunder-bison', 54);
        await attackNow(bison, 'Trample');
        expect(await statuses.hasMarker('bison', CombatMarkerType.offBalance),
            isTrue);
        outcome = EnemyAttackOutcome.missed;
        await attackNow(bison, 'Trample');
        expect(await statuses.hasMarker('bison', CombatMarkerType.offBalance),
            isFalse);
      });

      test('retaliation and redirects on it deal +25%; casts get nothing',
          () async {
        await insert('wolf', 'dire-wolf', 36);
        await insert('bison', 'thunder-bison', 54, position: 1);
        final combat = CombatService(db: db, questZone: steppe);
        Future<int> retaliate() async => (await combat.applySelfFiringDamage(
                raw: 8,
                damageType: DamageType.physical,
                playerCombatStats: stats(),
                enemyId: 'wolf',
                ignoreArmor: true,
                cause: CombatEventCause.retaliation))
            .damageDone;
        expect(await retaliate(), 8);
        await statuses.setMarker('wolf', CombatMarkerType.offBalance);
        expect(await retaliate(), 10);

        final rend =
            dataFor(await enemies.getEnemyById('bison'))!.attacks.single;
        final redirected = await combat.applyRedirectedAttack(
            attackerId: 'bison',
            targetId: 'wolf',
            attack: rend,
            playerCombatStats: stats());
        expect(redirected.damageDone, 9); // 7 × 1.25, rounded
        expect(
            await ZoneModifiers.offBalanceDamage(null, statuses, 'wolf', 8), 8);

        // A cast hit is the same either way.
        final cast =
            DamageData(damageMultiplier: 1, damageType: SkillDamageType.fire);
        await enemies.updateEnemy(
            (await enemies.getEnemyById('wolf')).copyWith(currentHealth: 36));
        final offBalance =
            await combat.applyDamage(cast, stats(), 'wolf', isCrit: false);
        await enemies.updateEnemy(
            (await enemies.getEnemyById('wolf')).copyWith(currentHealth: 36));
        await statuses.clearMarker('wolf', CombatMarkerType.offBalance);
        final steady =
            await combat.applyDamage(cast, stats(), 'wolf', isCrit: false);
        expect(offBalance.damageDone, steady.damageDone);
      });
    });

    group('Pack', () {
      test('a Pack death makes the other Pack enemies lunge, once', () async {
        final jackal = await insert('jackal', 'steppe-jackal', 21);
        final wolf = await insert('wolf', 'dire-wolf', 36, position: 1);
        final bison = await insert('bison', 'thunder-bison', 54, position: 2);
        for (final e in [jackal, wolf, bison]) {
          await arm(e);
        }
        await kill('jackal');
        expect(await resolve(), isTrue);
        final now = Clock.now();
        final lunge = await timerOf('wolf');
        expect(
            lunge.nextTriggerAt
                .isAfter(now.add(packLungeWithin + const Duration(seconds: 1))),
            isFalse);
        final rend =
            await engine.withEnrage('wolf', dataFor(wolf)!.attacks.single);
        expect(rend.damage, 11); // 7 × 1.5, rounded
        // The bison isn't Pack.
        expect(
            (await timerOf('bison'))
                .nextTriggerAt
                .isAfter(now.add(const Duration(hours: 1))),
            isTrue);
        expect(await statuses.hasMarker('jackal', CombatMarkerType.fallen),
            isTrue);

        // Answered once: a later pass doesn't pull it again.
        await arm(wolf);
        await resolve();
        expect(
            (await timerOf('wolf'))
                .nextTriggerAt
                .isAfter(Clock.now().add(const Duration(hours: 1))),
            isTrue);
      });

      test('a non-Pack death draws no lunge', () async {
        await insert('bison', 'thunder-bison', 54);
        final wolf = await insert('wolf', 'dire-wolf', 36, position: 1);
        await arm(wolf);
        await kill('bison');
        await resolve();
        expect(
            (await timerOf('wolf'))
                .nextTriggerAt
                .isAfter(Clock.now().add(const Duration(hours: 1))),
            isTrue);
      });
    });

    group('Greymane', () {
      Future<Enemy> pack3() async {
        final boss = await insert('greymane', 'greymane', 200);
        await insert('kin1', 'greymanes-kin', 70, position: 1);
        await insert('kin2', 'greymanes-kin', 70, position: 2);
        return boss;
      }

      test('Alpha\'s Fury: +25% per living kin', () async {
        final boss = await pack3();
        final maul = dataFor(boss)!.attacks.firstWhere((a) => a.name == 'Maul');
        expect(
            (await engine.withEnrage('greymane', maul, data: dataFor(boss)))
                .damage,
            15);
        await kill('kin1');
        expect(
            (await engine.withEnrage('greymane', maul, data: dataFor(boss)))
                .damage,
            12); // 12.5, half to even
      });

      test('a kin falling queues Howl after the move it shows', () async {
        final boss = await pack3();
        final shown = await arm(boss, move: 'Maul');
        await kill('kin1');
        await resolve();
        expect((await timerOf('greymane')).payload, shown.payload);
        expect(
            (await statuses.getMarker('greymane', CombatMarkerType.nextMove))
                ?.refId,
            howl);
        // Its next arm is the Howl.
        expect((await arm(boss)).payload, howl);
      });

      test('Howl calls kin into fallen places, at most 2 a fight', () async {
        final boss = await pack3();
        Future<int> living() async =>
            (await enemies.getEnemiesByEncounterId('enc'))
                .where((e) => e.currentHealth > 0)
                .length;
        for (var i = 0; i < 3; i++) {
          final dead = (await enemies.getEnemiesByEncounterId('enc'))
              .firstWhere((e) =>
                  e.enemyDataId == 'greymanes-kin' && e.currentHealth > 0);
          await kill(dead.id);
          expect(await living(), 2);
          await attackNow(boss, howl);
          expect(await living(), i < 2 ? 3 : 2);
        }
        expect(
            (await statuses.getMarker('greymane', CombatMarkerType.summons))
                ?.stacks,
            2);
      });

      test('The Hunt Begins pulls it and every living kin to 10 minutes',
          () async {
        final boss = await pack3();
        for (final e in await enemies.getEnemiesByEncounterId('enc')) {
          await arm(e);
        }
        await enemies.updateEnemy(boss.copyWith(currentHealth: 99));
        await resolve();
        final by = Clock.now().add(huntWithin + const Duration(seconds: 1));
        for (final id in ['greymane', 'kin1', 'kin2']) {
          expect((await timerOf(id)).nextTriggerAt.isAfter(by), isFalse,
              reason: id);
        }
      });
    });
  });
}
