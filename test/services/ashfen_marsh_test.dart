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
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Ashfen Marsh (B11, C8): Sucking mud's Stuck, Mirefang, and the Bog Hag's
// Cauldron and Boil Over.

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

  late QuestZone marsh;
  setUpAll(() {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    marsh = data.questZones.firstWhere((z) => z.id == 'ashfen-marsh');
  });

  test('the zone data: roster, modifier, Mirefang and the Bog Hag', () {
    expect(marsh.modifier!.id, ZoneModifiers.suckingMud);
    expect(marsh.normalEnemies.map((e) => e.id).toSet(), {
      'bog-leech',
      'mire-toad',
      'bilespitter',
      'reedstalker',
      'marsh-wisp',
    });
    expect(marsh.miniBoss!.id, 'mirefang');
    final hag = marsh.boss!;
    expect(hag.traitId, 'cauldron');
    expect(hag.breaks.single.hook, 'boilOver');
    final swarm = hag.attacks.firstWhere((a) => a.name == 'Leech Swarm');
    expect(swarm.effects.single.kind, EnemyAttackEffectKind.summon);
    expect(swarm.effects.single.enemy, 'bog-leech');
    expect(hag.attacks.firstWhere((a) => a.isUltimate).name, witchsBrew);
  });

  group('in a fight', () {
    late Database db;
    late Character player;
    late EnemyAttackSchedulingService engine;
    late StatusEffectService statuses;
    late EnemyRepository enemies;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      player = await CharacterCreationService(db: db)
          .create(name: 'Lab', characterClass: CharacterClass.mage);
      engine = EnemyAttackSchedulingService(db: db);
      statuses = engine.combatService.statusEffectService;
      enemies = EnemyRepository(db: db);
    });

    tearDown(() => db.close());

    Future<Enemy> insert(String id, String dataId, int health,
        {int position = 0}) async {
      final enemy = Enemy(
          id: id,
          enemyDataId: dataId,
          encounterId: 'enc',
          currentHealth: health,
          position: position);
      await enemies.insertEnemy(enemy);
      return enemy;
    }

    Future<Encounter> encounter() async => Encounter(
        id: 'enc',
        encounterType: EncounterType.genericCombat,
        questId: 'q',
        createdAt: Clock.now(),
        enemies: await enemies.getEnemiesByEncounterId('enc'));

    PlayerCombatStats stats() => PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: player.equippedEquipmentList);

    EnemyData? dataFor(Enemy e) => marsh.dataFor(e);

    Future<void> arm(Enemy enemy, String move) async => engine.scheduleNextMove(
        enemy: enemy,
        enemyData: dataFor(enemy)!,
        encounter: await encounter(),
        move: move);

    Future<int> attackNow(Enemy enemy) async {
      await engine.forceAttackNow(enemy.id);
      final before =
          (await CharacterRepository(db: db).getCharacterById(player.id))
              .currentHealth;
      final result = await engine.reconcile(
          encounter: await encounter(),
          character:
              await CharacterRepository(db: db).getCharacterById(player.id),
          playerCombatStats: stats(),
          enemyDataFor: dataFor,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.suckingMud);
      return before - result.character.currentHealth;
    }

    Future<void> startFight() async => ZoneModifiers.onFightStart(
        ZoneModifiers.suckingMud,
        statuses,
        await enemies.getEnemiesByEncounterId('enc'),
        'enc');

    group('Sucking mud', () {
      test('every enemy starts Stuck: Slowed, its attack timer slowed',
          () async {
        final toad = await insert('toad', 'mire-toad', 29);
        await arm(toad, 'Tongue Lash');
        await startFight();
        expect(await statuses.has('toad', StatusEffectType.slow), isTrue);
        expect(await statuses.isCharged('toad', StatusEffectType.slow), isTrue);
        expect(
            await statuses.hasMarker('toad', CombatMarkerType.stuck), isTrue);
        final timer = await engine.scheduledTimerRepository
            .getTimerForOwner('toad', ScheduledTimerKind.enemyMove);
        expect(timer!.currentRate, lessThan(1));
      });

      test('the first attack lunges at +50%, then Stuck ends', () async {
        final toad = await insert('toad', 'mire-toad', 29);
        await arm(toad, 'Tongue Lash');
        await startFight();
        final lash =
            dataFor(toad)!.attacks.firstWhere((a) => a.name == 'Tongue Lash');
        expect((await engine.withEnrage('toad', lash)).damage, 6);
        final first = await attackNow(toad);
        expect(
            await statuses.hasMarker('toad', CombatMarkerType.stuck), isFalse);
        expect(await statuses.has('toad', StatusEffectType.slow), isFalse);
        // The second hits as listed.
        final second = await attackNow(toad);
        expect(first, greaterThan(second));
        expect((await engine.withEnrage('toad', lash)).damage, 4);
      });

      test('a Slow you put on it since stays when Stuck ends', () async {
        final toad = await insert('toad', 'mire-toad', 29);
        await arm(toad, 'Tongue Lash');
        await startFight();
        await statuses.applySlow(
            targetId: 'toad',
            encounterId: 'enc',
            affectedTimerKind: ScheduledTimerKind.enemyMove,
            duration: const Duration(hours: 4));
        await attackNow(toad);
        expect(await statuses.has('toad', StatusEffectType.slow), isTrue);
      });

      test('only the mud\'s own Slow counts as Stuck (cleanses skip it)',
          () async {
        final toad = await insert('toad', 'mire-toad', 29);
        await arm(toad, 'Tongue Lash');
        expect(await ZoneModifiers.isStuckSlow(statuses, 'toad'), isFalse);
        await startFight();
        expect(await ZoneModifiers.isStuckSlow(statuses, 'toad'), isTrue);
        // Your Slow replaces it: no longer the mud's.
        await statuses.applySlow(
            targetId: 'toad',
            encounterId: 'enc',
            affectedTimerKind: ScheduledTimerKind.enemyMove,
            duration: const Duration(hours: 4));
        expect(await ZoneModifiers.isStuckSlow(statuses, 'toad'), isFalse);
      });
    });

    group('the Bog Hag\'s Cauldron', () {
      Future<int> ingredients() => cauldronIngredients(engine, 'hag');

      test('each attack but Witch\'s Brew adds one, up to 4', () async {
        final hag = await insert('hag', 'bog-hag', 184);
        for (var i = 1; i <= 5; i++) {
          await arm(hag, 'Bog Bolt');
          await attackNow(hag);
          expect(await ingredients(), min(i, 4));
        }
      });

      test('Witch\'s Brew: 6 + 6 per ingredient, a Poison stack each; empties',
          () async {
        final hag = await insert('hag', 'bog-hag', 184);
        final data = dataFor(hag)!;
        final brew = data.attacks.firstWhere((a) => a.name == witchsBrew);
        expect((await engine.withEnrage('hag', brew, data: data)).damage, 6);
        expect((await engine.withEnrage('hag', brew, data: data)).effects,
            isEmpty);
        await statuses.setMarker('hag', CombatMarkerType.cauldron, stacks: 3);
        final shaped = await engine.withEnrage('hag', brew, data: data);
        expect(shaped.damage, 24);
        final poison = shaped.effects.single;
        expect(poison.kind, EnemyAttackEffectKind.poison);
        expect(poison.stacks, 3);
        expect(poison.total, 12);
        await arm(hag, witchsBrew);
        await attackNow(hag);
        expect(await ingredients(), 0);
        expect(await statuses.poisonStacks(player.id), 3);
      });

      test('every 10% of her health lost spills one', () async {
        final hag = await insert('hag', 'bog-hag', 184);
        final data = dataFor(hag)!;
        await statuses.setMarker('hag', CombatMarkerType.cauldron, stacks: 4);
        // 9% down: nothing yet.
        await enemies.updateEnemy(hag.copyWith(currentHealth: 168));
        expect(await syncCauldron(engine, hag, data), isFalse);
        expect(await ingredients(), 4);
        // 25% down: two spill.
        await enemies.updateEnemy(hag.copyWith(currentHealth: 138));
        expect(await syncCauldron(engine, hag, data), isTrue);
        expect(await ingredients(), 2);
        // Healed back above 20%, then down again: spills again.
        await enemies.updateEnemy(hag.copyWith(currentHealth: 160));
        await syncCauldron(engine, hag, data);
        await enemies.updateEnemy(hag.copyWith(currentHealth: 138));
        await syncCauldron(engine, hag, data);
        expect(await ingredients(), 1);
      });

      test('Boil Over at 50% adds 2 (after any spill)', () async {
        await insert('hag', 'bog-hag', 92);
        await statuses.setMarker('hag', CombatMarkerType.cauldron, stacks: 4);
        await engine.resolveFightRules(
            encounter: await encounter(),
            characterId: player.id,
            playerCombatStats: stats(),
            enemyDataFor: dataFor,
            random: _NoRolls());
        // 50% down spills all 4, then the break adds 2.
        expect(await ingredients(), 2);
        expect(
            (await statuses.getMarker('hag', CombatMarkerType.breaksFired))!
                .stacks,
            1);
      });
    });
  });
}
