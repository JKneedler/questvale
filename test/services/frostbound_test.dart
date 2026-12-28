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
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Frostbound Expanse (B11, C8): Snowstorm, the Yeti's Mend, the Pale
// Stalker's Snow Veil, and the Rimewyrm's Rimefrost, Rime Shell and
// Avalanche.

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

  late QuestZone frost;
  late SkillService skills;
  setUpAll(() async {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    frost = data.questZones.firstWhere((z) => z.id == 'frostbound-expanse');
    skills = SkillService(gameData: await GameData.load());
  });

  test('the zone data: roster, Snowstorm, the Pale Stalker and the Rimewyrm',
      () {
    expect(frost.modifier!.id, ZoneModifiers.snowstorm);
    expect(frost.normalEnemies.map((e) => e.id).toSet(), {
      'rime-sprite',
      'tundra-mammoth',
      'frost-wraith',
      'icebound-reaver',
      'yeti-elder',
    });
    expect(
        frost.enemies
            .firstWhere((e) => e.id == 'frost-wraith')
            .resistFor(DamageType.ice),
        1.0);
    expect(frost.miniBoss!.returns.map((r) => r.name),
        ['Snow Veil', 'Call the Litter']);
    final wyrm = frost.boss!;
    expect(wyrm.traitId, 'rimefrost');
    expect(wyrm.breaks.first.nextMove, 'Glacial Breath');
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
      player = await CharacterRepository(db: db)
          .updateCharacter(player.copyWith(actionPoints: 30));
      engine = EnemyAttackSchedulingService(db: db)
        ..zoneModifierId = ZoneModifiers.snowstorm;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.snowstorm;
      enemies = EnemyRepository(db: db);
      zone = frost;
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
          zoneTier: 4,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.snowstorm);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.snowstorm);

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

    // The storm's clock, started [ago] before now.
    Future<void> stormStarted(Duration ago) =>
        statuses.setMarker(player.id, CombatMarkerType.snowstorm,
            refId: '${Clock.now().subtract(ago).millisecondsSinceEpoch};0');

    Future<int> lost(String id, int from) async =>
        from - (await enemies.getEnemyById(id)).currentHealth;

    Future<int> frostOn() async =>
        (await statuses.getMarker(player.id, CombatMarkerType.rimefrost))
            ?.stacks ??
        0;

    group('Snowstorm', () {
      test('every 6h from 3h in, 2h long; Slows the player once per storm',
          () async {
        final t0 = Clock.now();
        await ZoneModifiers.onFightStart(
            ZoneModifiers.snowstorm, statuses, const [], 'enc',
            characterId: player.id, now: t0);
        Future<StormState> at(Duration d) async => ZoneModifiers.stormFrom(
            await statuses.getMarker(player.id, CombatMarkerType.snowstorm),
            t0.add(d))!;
        expect((await at(const Duration(hours: 1))).blowing, isFalse);
        expect(
            (await at(const Duration(hours: 1)))
                .changesAt
                .millisecondsSinceEpoch,
            t0.add(const Duration(hours: 3)).millisecondsSinceEpoch);
        expect((await at(const Duration(hours: 4))).blowing, isTrue);
        expect(
            (await at(const Duration(hours: 5, minutes: 1))).blowing, isFalse);
        expect(
            (await at(const Duration(hours: 9, minutes: 30))).blowing, isTrue);

        final mid = t0.add(const Duration(hours: 3, minutes: 30));
        expect(
            await ZoneModifiers.keepSnowstorm(
                ZoneModifiers.snowstorm, statuses, player.id, 'enc', mid),
            isTrue);
        expect(await statuses.has(player.id, StatusEffectType.slow), isTrue);
        expect(
            await ZoneModifiers.keepSnowstorm(ZoneModifiers.snowstorm, statuses,
                player.id, 'enc', mid.add(const Duration(minutes: 5))),
            isFalse);
      });

      test('Fire cast hits +50% while it blows', () async {
        await insert('a', 'rime-sprite', 1000);
        await insert('b', 'rime-sprite', 1000, position: 1);
        await stormStarted(const Duration(hours: 1));
        await cast('mage-1-firebolt', 'a');
        await stormStarted(const Duration(hours: 3, minutes: 30));
        await cast('mage-1-firebolt', 'b');
        final calm = await lost('a', 1000);
        final storm = await lost('b', 1000);
        expect(storm, greaterThan(calm));
        expect(storm, closeTo(calm * 1.5, 1.5));
      });

      test('Burns the player applies in a storm are sized +50%', () async {
        await insert('a', 'rime-sprite', 1000);
        statuses.stormBurn = true;
        await statuses.applyBurn(
            targetId: 'a',
            encounterId: 'enc',
            tickDamage: 2,
            applicationDuration: const Duration(hours: 4));
        statuses.stormBurn = false;
        expect(
            (await statuses.statusEffectRepository
                    .getInstance('a', StatusEffectType.burn))!
                .magnitude,
            3.0);
      });
    });

    test('Mend heals the most-hurt other enemy 25% of its health', () async {
      final yeti = await insert('yeti', 'yeti-elder', 40);
      await insert('sprite', 'rime-sprite', 10, position: 1);
      await insert('reaver', 'icebound-reaver', 50, position: 2);
      await attackNow(yeti, 'Mend');
      expect((await enemies.getEnemyById('sprite')).currentHealth, 20);
      expect((await enemies.getEnemyById('reaver')).currentHealth, 50);
      expect((await enemies.getEnemyById('yeti')).currentHealth, 40);
    });

    test('Snow Veil: the next cast on it does nothing, then lifts', () async {
      final cat = await insert('cat', 'the-pale-stalker', 500, returnCount: 1);
      await attackNow(cat, 'Snow Veil');
      expect(await statuses.hasMarker('cat', CombatMarkerType.veil), isTrue);
      await cast('mage-1-firebolt', 'cat');
      expect(await lost('cat', 500), 0);
      expect(await statuses.hasMarker('cat', CombatMarkerType.veil), isFalse);
      await cast('mage-1-firebolt', 'cat');
      expect(await lost('cat', 500), greaterThan(0));
    });

    group('Rimewyrm', () {
      // Big enough to live through its hits, so their riders land.
      setUp(() async {
        player = await CharacterRepository(db: db)
            .updateCharacter(player.copyWith(currentHealth: 5000));
      });

      test('Rimefrost: 10% slower each, times Slow, floor ×0.25', () async {
        expect(await statuses.cooldownRate(player.id), 1.0);
        await statuses.addRimefrost(player.id, 3);
        expect(await statuses.cooldownRate(player.id), closeTo(0.7, 1e-9));
        await statuses.applySlow(
            targetId: player.id,
            encounterId: 'enc',
            affectedTimerKind: ScheduledTimerKind.skillCooldown,
            duration: const Duration(hours: 4));
        expect(await statuses.cooldownRate(player.id), closeTo(0.35, 1e-9));
        await statuses.addRimefrost(player.id, 9);
        expect(await frostOn(), 5);
        expect(await statuses.cooldownRate(player.id), 0.25);
      });

      test('its hits add Rimefrost; Fire or a big hit melts 1', () async {
        final wyrm = await insert('wyrm', 'rimewyrm', 880);
        final data = dataFor(wyrm)!;
        await attackNow(wyrm, 'Frost Fang');
        expect(await frostOn(), 1);
        await attackNow(wyrm, 'Tail Crash');
        expect(await frostOn(), 3);
        final melt = BossTraits.castHitSizeHooks['rimefrost']!;
        CastHitSize hit(int landed, DamageType type) => CastHitSize(
            raw: landed, landed: landed, damageType: type, casterId: player.id);
        await melt(statuses, wyrm, data, hit(10, DamageType.ice));
        expect(await frostOn(), 3);
        await melt(statuses, wyrm, data, hit(5, DamageType.fire));
        expect(await frostOn(), 2);
        await melt(statuses, wyrm, data, hit(88, DamageType.physical));
        expect(await frostOn(), 1);
      });

      test('opens in its Rime Shell: Ice-immune while a Shield holds',
          () async {
        final wyrm = await insert('wyrm', 'rimewyrm', 880);
        final data = dataFor(wyrm)!;
        await resolve();
        expect(
            (await statuses.statusEffectRepository
                    .getInstance('wyrm', StatusEffectType.shield))!
                .magnitude,
            60);
        expect(
            (await statuses.liveDefenses('wyrm', data))!
                .resistFor(DamageType.ice),
            1.0);
        await statuses.absorbDamage('wyrm', 60);
        await resolve();
        expect(
            (await statuses.liveDefenses('wyrm', data))!
                .resistFor(DamageType.ice),
            0.5);
      });

      test('Avalanche gives every running cooldown 2h more', () async {
        final wyrm = await insert('wyrm', 'rimewyrm', 880);
        final now = Clock.now();
        await ScheduledTimerRepository(db: db).insertTimer(ScheduledTimer(
            id: 'cd',
            ownerId: '${player.id}:skill',
            encounterId: 'enc',
            kind: ScheduledTimerKind.skillCooldown,
            payload: 'skill',
            remainingWorkMs: const Duration(hours: 1).inMilliseconds,
            segmentStartedAt: now,
            currentRate: 1.0,
            nextTriggerAt: now.add(const Duration(hours: 1)),
            recurring: false));
        await attackNow(wyrm, 'Avalanche');
        final cd = (await ScheduledTimerRepository(db: db)
            .getSkillCooldownsForCharacter(player.id))['skill']!;
        // 3h of work left; its own hit's Rimefrost (×0.9) then stretches it.
        expect(Duration(milliseconds: cd.remainingWorkMs).inMinutes,
            inInclusiveRange(178, 180));
        expect(cd.currentRate, closeTo(0.9, 1e-9));
      });

      test('Heart of Winter: 2 Rimefrost and a 2-attack Enrage', () async {
        final wyrm = await insert('wyrm', 'rimewyrm', 880);
        await arm(wyrm, move: 'Frost Fang');
        await enemies.updateEnemy(wyrm.copyWith(currentHealth: 250));
        await resolve();
        expect(await frostOn(), 2);
        final marker =
            await statuses.getMarker('wyrm', CombatMarkerType.enraged);
        expect(marker?.stacks, 2);
        expect(marker?.refId, '50');
      });
    });
  });
}
