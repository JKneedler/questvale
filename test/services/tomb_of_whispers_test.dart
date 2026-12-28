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
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/services/zone_reward_budget.dart';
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

// Tomb of Whispers (B11, C8): Mindless dead (rises and +50% redirects),
// the Grave Priest's Raise, the Gravekeeper's Toll the Bell, Ice Weakness,
// and the Hollow Lich's Deathless, Raise Dead and Unending.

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

  late QuestZone tomb;
  late SkillService skills;
  setUpAll(() async {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    tomb = data.questZones.firstWhere((z) => z.id == 'tomb-of-whispers');
    skills = SkillService(gameData: await GameData.load());
  });

  test('the zone data: roster, Mindless dead, the Gravekeeper and the lich',
      () {
    expect(tomb.modifier!.id, ZoneModifiers.mindlessDead);
    expect(tomb.normalEnemies.map((e) => e.id).toSet(), {
      'bone-rattler',
      'barrow-warden',
      'whispering-shade',
      'crypt-spider',
      'grave-priest',
    });
    expect(tomb.miniBoss!.returns.map((r) => r.name),
        ['Last Rites', 'Toll the Bell', 'Open the Crypt']);
    final lich = tomb.boss!;
    expect(lich.traitId, 'deathless');
    expect(lich.companions, ['bone-thrall', 'bone-thrall']);
    expect(lich.resistFor(DamageType.poison), 1.0);
  });

  test('rises count in the fight health, but rewards pay first lives', () {
    final paid = ZoneRewardBudget.paidFightHealth(tomb);
    expect(
        ZoneRewardBudget.averageFightHealth(tomb), closeTo(paid * 1.25, 1e-9));
    expect(ZoneRewardBudget.averageFightHealth(tomb), closeTo(153.6, 0.1));
    expect(ZoneRewardBudget.paidHealth(tomb, tomb.boss!), closeTo(1229.0, 0.1));
    // The run pays its enemy budget exactly over the paid health.
    expect(
        ZoneRewardBudget.expPerHealth(10, tomb) *
            ZoneRewardBudget.expectedEnemyHealthPerRun(tomb),
        closeTo(
            ZoneRewardBudget.enemyExpPerRun(
                10, ZoneRewardBudget.expectedApPerRun(tomb)),
            1e-6));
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
        ..zoneModifierId = ZoneModifiers.mindlessDead;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.mindlessDead;
      enemies = EnemyRepository(db: db);
      zone = tomb;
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
          zoneTier: 5,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.mindlessDead);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.mindlessDead);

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

    Future<void> kill(String id) async => enemies.updateEnemy(
        (await enemies.getEnemyById(id)).copyWith(currentHealth: 0));

    group('Mindless dead', () {
      test('a normal enemy rises once at 25%, wiped clean, with a fresh timer',
          () async {
        final rattler = await insert('r', 'bone-rattler', 38);
        await insert('w', 'barrow-warden', 97, position: 1);
        await statuses.applySlow(
            targetId: 'r',
            encounterId: 'enc',
            affectedTimerKind: ScheduledTimerKind.enemyMove,
            duration: const Duration(hours: 4));
        await statuses.setMarker('r', CombatMarkerType.rigged, stacks: 1);
        await kill('r');
        expect(await resolve(), isTrue);
        expect(await hp('r'), 10); // 25% of 38, rounded half to even: 9.5 → 10
        expect(await statuses.has('r', StatusEffectType.slow), isFalse);
        expect(await statuses.hasMarker('r', CombatMarkerType.rigged), isFalse);
        expect(await statuses.hasMarker('r', CombatMarkerType.risen), isTrue);
        expect(
            await ScheduledTimerRepository(db: db)
                .getTimerForOwner(rattler.id, ScheduledTimerKind.enemyMove),
            isNotNull);
        // The second death is final.
        await kill('r');
        await resolve();
        expect(await hp('r'), 0);
      });

      test('a real cast kill, then the fight-rules pass: it rises', () async {
        await insert('r', 'bone-rattler', 1);
        await cast('mage-1-firebolt', 'r');
        expect(await hp('r'), 0);
        await resolve();
        expect(await hp('r'), 10);
      });

      test('an Elite rises as an Elite; summons and bosses stay down',
          () async {
        await insert('e', 'bone-rattler', 0, isElite: true);
        await insert('s', 'bone-rattler', 0, position: 1, isSummoned: true);
        await insert('k', 'the-gravekeeper', 0, position: 2);
        await resolve();
        final elite = await enemies.getEnemyById('e');
        expect(elite.isElite, isTrue);
        expect(elite.currentHealth, (dataFor(elite)!.health * 0.25).round());
        expect(await hp('s'), 0);
        expect(await hp('k'), 0);
      });

      test('nothing rises once the final boss is down', () async {
        await insert('lich', 'the-hollow-lich', 0);
        await insert('r', 'bone-rattler', 0, position: 1);
        await resolve();
        expect(await hp('r'), 0);
      });

      test('a rise pays nothing again: a fight pays each enemy once', () async {
        // Rewards are rolled per enemy in the encounter, so a risen one
        // counts once; nothing to add. Its paid health is its own.
        expect(
            ZoneRewardBudget.paidHealth(
                zone, dataFor(await insert('r', 'bone-rattler', 38))!),
            38);
      });

      test('redirected enemy attacks deal +50%', () async {
        await insert('a', 'bone-rattler', 38);
        await insert('b', 'barrow-warden', 97, position: 1);
        await insert('c', 'barrow-warden', 97, position: 2);
        final combat =
            CombatService(db: db, questZone: zone, random: _NoRolls());
        final attack = dataFor(await enemies.getEnemyById('b'))!.attacks.first;
        combat.statusEffectService.zoneModifierId = null;
        final plain = await combat.applyRedirectedAttack(
            attackerId: 'b',
            targetId: 'a',
            attack: attack,
            playerCombatStats: stats());
        await enemies.updateEnemy(
            (await enemies.getEnemyById('a')).copyWith(currentHealth: 38));
        combat.statusEffectService.zoneModifierId = ZoneModifiers.mindlessDead;
        final tomb = await combat.applyRedirectedAttack(
            attackerId: 'c',
            targetId: 'a',
            attack: attack,
            playerCombatStats: stats());
        expect(plain.damageDone, 19);
        expect(tomb.damageDone, closeTo(28.5, 0.6));
      });
    });

    group('raises', () {
      test('Raise brings the last to fall back at 50%; else Shields 20',
          () async {
        final priest = await insert('p', 'grave-priest', 73);
        // A summon (no rise of its own) fell after an older summon.
        await insert('old', 'bone-rattler', 0, position: 1, isSummoned: true);
        await statuses.setMarker('old', CombatMarkerType.grave,
            setAt: Clock.now().subtract(const Duration(hours: 2)));
        await insert('new', 'bone-rattler', 0, position: 1, isSummoned: true);
        await statuses.setMarker('new', CombatMarkerType.grave,
            setAt: Clock.now().subtract(const Duration(hours: 1)));
        await attackNow(priest, 'Raise');
        expect(await hp('new'), 19);
        expect(await hp('old'), 0);
        expect(
            await statuses.hasMarker('new', CombatMarkerType.returned), isTrue);
        // With 'new' back and 'old' unable to take a place... raise again.
        await kill('new');
        await attackNow(priest, 'Raise');
        expect(await hp('new'), 0, reason: 'one return per enemy');
        expect(await hp('old'), 19);
        await attackNow(priest, 'Raise');
        expect(
            (await statuses.statusEffectRepository
                    .getInstance('p', StatusEffectType.shield))!
                .magnitude,
            20);
      });

      test('Toll the Bell raises every fallen enemy up to the cap', () async {
        final keeper =
            await insert('k', 'the-gravekeeper', 590, returnCount: 2);
        await insert('a', 'bone-rattler', 0, position: 1, isSummoned: true);
        await insert('b', 'bone-rattler', 0, position: 2, isSummoned: true);
        await insert('c', 'bone-rattler', 0, position: 1, isSummoned: true);
        await attackNow(keeper, 'Toll the Bell');
        final up = [
          for (final e in await enemies.getEnemiesByEncounterId('enc'))
            if (e.currentHealth > 0) e
        ];
        expect(up.length, 3);
        expect(up.where((e) => e.id != 'k').every((e) => e.currentHealth == 10),
            isTrue);
      });
    });

    group('the Hollow Lich', () {
      late Enemy lich;
      setUp(() async {
        lich = await insert('lich', 'the-hollow-lich', 630);
        await insert('t1', 'bone-thrall', 120, position: 1);
        await insert('t2', 'bone-thrall', 120, position: 2);
      });

      test('Deathless: floors at its next break while a thrall stands',
          () async {
        final combat =
            CombatService(db: db, questZone: zone, random: _NoRolls());
        final big = EnemyAttackData(
            name: 'Test',
            damage: 5000,
            damageType: DamageType.physical,
            cooldown: 1,
            weight: 1);
        await combat.applyRedirectedAttack(
            attackerId: 't1',
            targetId: 'lich',
            attack: big,
            playerCombatStats: stats());
        expect(await hp('lich'), 415);
        await resolve(); // Bone Wall fires; the floor moves to 33%.
        expect(await statuses.hasMarker('lich', CombatMarkerType.deathless),
            isTrue);
        await statuses.stripShield('lich', 1000);
        await combat.applyRedirectedAttack(
            attackerId: 't1',
            targetId: 'lich',
            attack: big,
            playerCombatStats: stats());
        expect(await hp('lich'), 207);
        await kill('t1');
        await kill('t2');
        await resolve(); // Unending raises both, so it's floored again.
        expect(await hp('t1'), 120);
        await statuses.stripShield('lich', 1000);
        await combat.applyRedirectedAttack(
            attackerId: 't1',
            targetId: 'lich',
            attack: big,
            playerCombatStats: stats());
        expect(await hp('lich'), 1);
        await kill('t1');
        await kill('t2');
        await resolve();
        expect(await statuses.hasMarker('lich', CombatMarkerType.deathless),
            isFalse);
        expect(
            await statuses.healthFloor(
                await enemies.getEnemyById('lich'), dataFor(lich)),
            0);
      });

      test('Bone Wall Shields every enemy 40', () async {
        await enemies.updateEnemy(lich.copyWith(currentHealth: 400));
        await resolve();
        for (final id in ['lich', 't1', 't2']) {
          expect(
              (await statuses.statusEffectRepository
                      .getInstance(id, StatusEffectType.shield))!
                  .magnitude,
              40);
        }
      });

      test('Raise Dead: a fallen thrall at full health, at most 2 a fight',
          () async {
        await enemies.updateEnemy(lich.copyWith(currentHealth: 500));
        for (var i = 0; i < 3; i++) {
          await kill('t1');
          await attackNow(await enemies.getEnemyById('lich'), 'Raise Dead');
          expect(await hp('t1'), i < 2 ? 120 : 0);
        }
      });

      test('Death Knell lowers your Ice resist 50 for 8h', () async {
        await attackNow(lich, 'Death Knell');
        expect(await statuses.weaknessAmount(player.id, DamageType.ice), 0.5);
      });
    });
  });
}
