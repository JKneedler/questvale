import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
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

// Heart of the Abyss (B11, C8): the Abyssal pull, the Hollow Echo's split,
// the Herald's Abyssal Ward, Unmake and Devour, and the Heart's Heartbeat,
// Adaptation and Heartstop.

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

  late QuestZone heart;
  late SkillService skills;
  setUpAll(() async {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    heart = data.questZones.firstWhere((z) => z.id == 'heart-of-the-abyss');
    skills = SkillService(gameData: await GameData.load());
  });

  test('the zone data: roster, Abyssal pull, the Herald and the Heart', () {
    expect(heart.modifier!.id, ZoneModifiers.abyssalPull);
    expect(heart.miniBoss!.returns.map((r) => r.name),
        ['Abyssal Ward', 'Unmake', 'Devour', "Herald's Call"]);
    expect(heart.boss!.traitId, 'heartbeat');
    final echo = heart.enemies.firstWhere((e) => e.id == 'hollow-echo');
    expect(echo.splitsInto, 'echo-fragment');
    expect(echo.asElite().splitsInto, 'echo-fragment');
    // The fragment never spawns on its own.
    expect(
        heart.enemies.firstWhere((e) => e.id == 'echo-fragment').spawnRate, 0);
  });

  test("the Echo's fragment counts in the fight health", () {
    expect(ZoneRewardBudget.averageFightHealth(heart), closeTo(230.9, 0.05));
    expect(
        ZoneRewardBudget.paidHealth(heart, heart.boss!), closeTo(2078.1, 0.1));
  });

  test('the abyss clock: first pull 6h in, then every 12h, open 3h', () {
    final t0 = DateTime(2026, 12, 28, 8);
    final marker = CombatMarker(
        ownerId: 'p',
        markerType: CombatMarkerType.abyss,
        stacks: 1,
        refId: '${t0.millisecondsSinceEpoch};0');
    final before =
        ZoneModifiers.abyssFrom(marker, t0.add(const Duration(hours: 5)))!;
    expect(before.index, -1);
    expect(before.nextPull, t0.add(const Duration(hours: 6)));
    final during =
        ZoneModifiers.abyssFrom(marker, t0.add(const Duration(hours: 8)))!;
    expect(during.index, 0);
    expect(during.open(t0.add(const Duration(hours: 8))), isTrue);
    expect(during.nextPull, t0.add(const Duration(hours: 18)));
    final after =
        ZoneModifiers.abyssFrom(marker, t0.add(const Duration(hours: 10)))!;
    expect(after.open(t0.add(const Duration(hours: 10))), isFalse);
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
        ..zoneModifierId = ZoneModifiers.abyssalPull;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.abyssalPull;
      enemies = EnemyRepository(db: db);
      zone = heart;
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

    // The fight began [fightAge] ago.
    var fightAge = Duration.zero;
    Future<Encounter> encounter() async => Encounter(
        id: 'enc',
        encounterType: EncounterType.finalBoss,
        questId: 'q',
        createdAt: Clock.now().subtract(fightAge),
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
          zoneModifierId: ZoneModifiers.abyssalPull);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.abyssalPull);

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

    // The abyss clock, started [ago] before now.
    Future<void> abyssStarted(Duration ago) =>
        statuses.setMarker(player.id, CombatMarkerType.abyss,
            refId: '${Clock.now().subtract(ago).millisecondsSinceEpoch};0');

    Future<ScheduledTimer?> timerOf(String id) =>
        ScheduledTimerRepository(db: db)
            .getTimerForOwner(id, ScheduledTimerKind.enemyMove);

    group('the Abyssal pull', () {
      test('pulls every next attack to land 10 minutes after the pull',
          () async {
        final a = await insert('a', 'void-spawn', 73);
        final b = await insert('b', 'abyssal-behemoth', 181, position: 1);
        final c = await insert('c', 'dread-eye', 97, position: 2);
        await arm(a);
        await arm(b);
        await arm(c);
        await statuses.applyFreeze(
            targetId: 'c',
            encounterId: 'enc',
            duration: const Duration(hours: 2));
        fightAge = const Duration(hours: 2);
        await abyssStarted(const Duration(hours: 6, minutes: 2));
        await resolve();
        for (final id in ['a', 'b']) {
          final left =
              (await timerOf(id))!.nextTriggerAt.difference(Clock.now());
          expect(left.inMinutes, inInclusiveRange(7, 8));
        }
        // Frozen: Freeze wins.
        expect((await timerOf('c'))!.isPaused, isTrue);
        // Once per pull.
        await arm(a);
        await resolve();
        expect(
            (await timerOf('a'))!.nextTriggerAt.difference(Clock.now()).inHours,
            greaterThanOrEqualTo(2));
      });

      test("never an Ultimate; a pull before the fight does nothing", () async {
        final h = await insert('h', 'the-heart', 2000);
        await arm(h, move: 'Heartstop');
        fightAge = const Duration(hours: 1);
        await abyssStarted(const Duration(hours: 6, minutes: 5));
        await resolve();
        expect(
            (await timerOf('h'))!.nextTriggerAt.difference(Clock.now()).inHours,
            greaterThanOrEqualTo(7));
        final s = await insert('s', 'void-spawn', 73, position: 1);
        await arm(s);
        await abyssStarted(const Duration(hours: 18, minutes: 5));
        fightAge = Duration.zero; // this pull came before the fight
        await statuses.setMarker(player.id, CombatMarkerType.abyss,
            refId:
                '${Clock.now().subtract(const Duration(hours: 18, minutes: 5)).millisecondsSinceEpoch};1');
        await resolve();
        expect(
            (await timerOf('s'))!.nextTriggerAt.difference(Clock.now()).inHours,
            greaterThanOrEqualTo(2));
      });

      test('the open window: cast hits +50%', () async {
        await insert('a', 'abyssal-behemoth', 1000);
        await insert('b', 'abyssal-behemoth', 1000, position: 1);
        await abyssStarted(const Duration(hours: 1));
        await cast('mage-1-firebolt', 'a');
        await abyssStarted(const Duration(hours: 7));
        await cast('mage-1-firebolt', 'b');
        final closed = 1000 - await hp('a');
        final open = 1000 - await hp('b');
        expect(open, closeTo(closed * 1.5, 1.5));
      });
    });

    test('a fallen Echo splits into a paying fragment, once', () async {
      await insert('e', 'hollow-echo', 0, position: 1);
      await resolve();
      final fight = await enemies.getEnemiesByEncounterId('enc');
      final fragment =
          fight.firstWhere((x) => x.enemyDataId == 'echo-fragment');
      expect(fragment.currentHealth, 36);
      expect(fragment.position, 1);
      expect(fragment.isSummoned, isFalse);
      await resolve();
      expect(
          (await enemies.getEnemiesByEncounterId('enc'))
              .where((x) => x.enemyDataId == 'echo-fragment')
              .length,
          1);
    });

    group('the Herald', () {
      test('Abyssal Ward Shields it 15% of its health', () async {
        final herald =
            await insert('h', 'herald-of-the-void', 950, returnCount: 1);
        await attackNow(herald, 'Abyssal Ward');
        expect(await shieldOn('h'), 142);
      });

      test('Unmake ends your self-buff with the most time left', () async {
        final herald =
            await insert('h', 'herald-of-the-void', 950, returnCount: 2);
        await statuses.applySelfBuff(
            targetId: player.id,
            encounterId: 'enc',
            buff: StatusEffectType.warCry,
            duration: const Duration(hours: 2));
        await statuses.applySelfBuff(
            targetId: player.id,
            encounterId: 'enc',
            buff: StatusEffectType.braced,
            duration: const Duration(hours: 12));
        await attackNow(herald, 'Unmake');
        final braced = await ScheduledTimerRepository(db: db).getTimerForOwner(
            StatusEffectService.timerOwnerId(
                player.id, StatusEffectType.braced),
            ScheduledTimerKind.statusEffectExpiry);
        final warCry = await ScheduledTimerRepository(db: db).getTimerForOwner(
            StatusEffectService.timerOwnerId(
                player.id, StatusEffectType.warCry),
            ScheduledTimerKind.statusEffectExpiry);
        expect(braced!.nextTriggerAt.isAfter(Clock.now()), isFalse);
        expect(warCry!.nextTriggerAt.isAfter(Clock.now()), isTrue);
      });

      test('Devour eats a Void Spawn and Enrages; alone, just the hit',
          () async {
        final herald =
            await insert('h', 'herald-of-the-void', 950, returnCount: 3);
        await attackNow(herald, 'Devour');
        expect(
            await statuses.hasMarker('h', CombatMarkerType.enraged), isFalse);
        await insert('s', 'void-spawn', 73, position: 1, isSummoned: true);
        await attackNow(await enemies.getEnemyById('h'), 'Devour');
        expect(await hp('s'), 0);
        expect((await statuses.getMarker('h', CombatMarkerType.enraged))?.refId,
            '50');
      });
    });

    group('the Heart', () {
      test('Heartbeat: 8h, 7h, 6h, 5h, 5h; a break resets it', () async {
        final h = await insert('h', 'the-heart', 2000);
        final hours = <int>[];
        for (var i = 0; i < 5; i++) {
          await attackNow(await enemies.getEnemyById('h'), 'Pulse');
          final t = (await timerOf('h'))!;
          hours.add((t.remainingWorkMs / Duration.millisecondsPerHour).round());
        }
        expect(hours, [7, 6, 5, 5, 5]);
        await enemies.updateEnemy(
            (await enemies.getEnemyById('h')).copyWith(currentHealth: 1300));
        await resolve();
        expect(await statuses.hasMarker(h.id, CombatMarkerType.heartbeat),
            isFalse);
      });

      test('Adaptation: hardens against the phase leader, then the next',
          () async {
        final h = await insert('h', 'the-heart', 2000);
        final data = dataFor(h)!;
        await statuses.noteDamage(h, data, DamageType.fire, 300);
        await statuses.noteDamage(h, data, DamageType.physical, 200);
        await enemies.updateEnemy(h.copyWith(currentHealth: 1300));
        await resolve(); // Systole
        var live = (await statuses.liveDefenses('h', data))!;
        expect(live.resistFor(DamageType.fire), 1.0);
        final pulse =
            await engine.withEnrage('h', data.attacks.first, data: data);
        expect(pulse.damageType, DamageType.fire);
        final spray = await engine.withEnrage(
            'h', data.attacks.firstWhere((a) => a.name == 'Arterial Spray'),
            data: data);
        expect(spray.effects.single.kind, EnemyAttackEffectKind.burn);
        // Two Void Spawn came with Systole.
        expect(
            (await enemies.getEnemiesByEncounterId('enc'))
                .where((e) => e.enemyDataId == 'void-spawn')
                .length,
            2);
        // Diastole: Physical led this phase, so Armor 300 and no immunity.
        await statuses.noteDamage(h, data, DamageType.physical, 500);
        await enemies.updateEnemy(
            (await enemies.getEnemyById('h')).copyWith(currentHealth: 600));
        await resolve();
        live = (await statuses.liveDefenses('h', data))!;
        expect(live.resistFor(DamageType.fire), 0);
        expect(live.armor, 300);
        expect(
            (await statuses.getMarker('h', CombatMarkerType.nextMove))?.refId,
            'Heartstop');
      });

      test('a real cast counts in the tally', () async {
        await insert('h', 'the-heart', 2000);
        await cast('mage-1-firebolt', 'h');
        final tally =
            await statuses.getMarker('h', CombatMarkerType.adaptTally);
        expect(tally!.refId!.split(';')[DamageType.fire.index], isNot('0'));
      });

      test('Heartstop ignores your damage reduction', () async {
        final h = await insert('h', 'the-heart', 2000);
        await statuses.applySlow(
            targetId: 'h',
            encounterId: 'enc',
            affectedTimerKind: ScheduledTimerKind.enemyMove,
            duration: const Duration(hours: 4));
        final data = dataFor(h)!;
        Future<double> reduction(String move) => engine.attackDamageReduction(
            attack: data.attacks.firstWhere((a) => a.name == move),
            attackerId: 'h',
            defenderId: player.id,
            cap: 0.75,
            controlledReduction: 0.5,
            livingEnemyIds: const ['h']);
        expect(await reduction('Pulse'), 0.5);
        expect(await reduction('Heartstop'), 0);
      });
    });
  });
}
