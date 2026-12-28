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
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Shattered Coast (B11, C8): the Tide, Shield strips and Shield-ignoring
// hits, the Siren's Song of Wrath, and the Kraken's Regrowing Arms and
// breaks.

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

  late QuestZone coast;
  setUpAll(() {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    coast = data.questZones.firstWhere((z) => z.id == 'shattered-coast');
  });

  test('the zone data: roster, Tide, Captain Brine and the Kraken', () {
    expect(coast.modifier!.id, ZoneModifiers.tide);
    expect(coast.normalEnemies.map((e) => e.id).toSet(), {
      'wreck-gull',
      'reef-troll',
      'shellcracker-crab',
      'drowned-deckhand',
      'siren',
    });
    expect(coast.miniBoss!.returns.single.name, 'Keelhaul');
    final kraken = coast.boss!;
    expect(kraken.traitId, 'regrowingArms');
    expect(kraken.breaks.map((b) => b.name), ['Ink Cloud', 'The Deep Rises']);
    expect(kraken.breaks.last.nextMove, 'Maelstrom');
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
      engine = EnemyAttackSchedulingService(db: db)
        ..zoneModifierId = ZoneModifiers.tide;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.tide;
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

    EnemyData? dataFor(Enemy e) => coast.dataFor(e);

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
          zoneModifierId: ZoneModifiers.tide);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.tide);

    Future<ScheduledTimer> timerOf(String id) async =>
        (await engine.scheduledTimerRepository
            .getTimerForOwner(id, ScheduledTimerKind.enemyMove))!;

    Future<void> kill(String id) async => enemies.updateEnemy(
        (await enemies.getEnemyById(id)).copyWith(currentHealth: 0));

    Future<int> shieldOf(String id) async =>
        (await statuses.statusEffectRepository
                .getInstance(id, StatusEffectType.shield))
            ?.magnitude
            .round() ??
        0;

    Future<void> shield(String id, int amount) => statuses.applyShield(
        targetId: id,
        encounterId: 'enc',
        magnitude: amount,
        duration: const Duration(hours: 12),
        maxMagnitude: 1000);

    // The tide's clock, started [ago] before now.
    Future<void> tideStarted(Duration ago) =>
        statuses.setMarker(player.id, CombatMarkerType.tide,
            refId: '${Clock.now().subtract(ago).millisecondsSinceEpoch}');

    Future<int> living(String dataId) async =>
        (await enemies.getEnemiesByEncounterId('enc'))
            .where((e) => e.enemyDataId == dataId && e.currentHealth > 0)
            .length;

    group('Shield strips and ignoring hits', () {
      test('Pry strips half the Shield before its hit (half to even)',
          () async {
        final crab = await insert('crab', 'shellcracker-crab', 44);
        await shield(player.id, 15);
        final result = await engine.combatService.applyEnemyAttackDamage(
            dataFor(crab)!.attacks.single,
            await CharacterRepository(db: db).getCharacterById(player.id),
            stats());
        // 7.5 rounds half to even to 8 stripped; the hit then meets the 7
        // left.
        expect(result.shieldAbsorbed + await shieldOf(player.id), 7);
      });

      test('a whole strip ends Braced; Block strips nothing', () async {
        final brine = await insert('brine', 'captain-brine', 290);
        await shield(player.id, 30);
        await statuses.applySelfBuff(
            targetId: player.id,
            encounterId: 'enc',
            buff: StatusEffectType.braced,
            duration: const Duration(hours: 6));
        await attackNow(brine, 'Boarding Hook');
        expect(await shieldOf(player.id), 0);
        expect(await statuses.has(player.id, StatusEffectType.braced), isFalse);
      });

      test('Brine Grasp ignores the Shield, which stays', () async {
        final hand = await insert('hand', 'drowned-deckhand', 35);
        await shield(player.id, 20);
        final before =
            (await CharacterRepository(db: db).getCharacterById(player.id))
                .currentHealth;
        await attackNow(hand, 'Brine Grasp');
        expect(await shieldOf(player.id), 20);
        expect(
            (await CharacterRepository(db: db).getCharacterById(player.id))
                .currentHealth,
            lessThan(before));
      });

      test('Song of Wrath Enrages every other enemy, not the Siren', () async {
        final siren = await insert('siren', 'siren', 49);
        final gull = await insert('gull', 'wreck-gull', 26, position: 1);
        await arm(gull);
        await attackNow(siren, 'Song of Wrath');
        expect(await statuses.hasMarker('siren', CombatMarkerType.enraged),
            isFalse);
        final peck =
            await engine.withEnrage('gull', dataFor(gull)!.attacks.single);
        expect(peck.damage, 9);
      });
    });

    group('Tide', () {
      test('high tide Shields 25%, never stacking; low tide Exposes', () async {
        final crab = await insert('crab', 'shellcracker-crab', 44);
        final t0 = Clock.now();
        await ZoneModifiers.onFightStart(
            ZoneModifiers.tide, statuses, [crab], 'enc',
            characterId: player.id, now: t0);
        Future<bool> keep(DateTime at) async => ZoneModifiers.keepTide(
            ZoneModifiers.tide,
            statuses,
            await enemies.getEnemiesByEncounterId('enc'),
            dataFor,
            'enc',
            player.id,
            at);

        expect(await keep(t0), isTrue);
        expect(await shieldOf('crab'), 11);
        expect(await keep(t0.add(const Duration(hours: 1))), isFalse);
        // A hit eats the tide's share first.
        await statuses.absorbDamage('crab', 5);
        await shield('crab', 10);
        expect(await shieldOf('crab'), 16);

        // The ebb: the tide's 6 left goes out, the rest stays; Exposed.
        final ebb = t0.add(const Duration(hours: 6, minutes: 1));
        expect(await keep(ebb), isTrue);
        expect(await shieldOf('crab'), 10);
        expect(await statuses.has('crab', StatusEffectType.exposed), isTrue);
        expect(
            ZoneModifiers.tideOf(await statuses.markersFor(player.id), ebb)!
                .high,
            isFalse);

        // The next flood: a fresh 11 on top of what's left.
        expect(
            await keep(t0.add(const Duration(hours: 12, minutes: 1))), isTrue);
        expect(await shieldOf('crab'), 21);
      });
    });

    group('The Kraken', () {
      Future<Enemy> kraken() async {
        final boss = await insert('kraken', 'the-kraken', 300);
        await insert('arm1', 'kraken-tentacle', 70, position: 1);
        await insert('arm2', 'kraken-tentacle', 70, position: 2);
        return boss;
      }

      test('Submerged while a tentacle lives: cast hits −50%', () async {
        await kraken();
        await resolve();
        expect(await statuses.hasMarker('kraken', CombatMarkerType.submerged),
            isTrue);
        expect(await statuses.castTakenBy('kraken', 20), 10);
        await kill('arm1');
        await kill('arm2');
        // Checked live, before the next pass clears the marker.
        expect(await statuses.castTakenBy('kraken', 20), 20);
        await resolve();
        expect(await statuses.hasMarker('kraken', CombatMarkerType.submerged),
            isFalse);
      });

      test('a cut arm regrows after its next attack, at most 2 a fight',
          () async {
        final boss = await kraken();
        await tideStarted(const Duration(minutes: 1));
        for (var i = 0; i < 3; i++) {
          final arm = (await enemies.getEnemiesByEncounterId('enc')).firstWhere(
              (e) => e.enemyDataId == 'kraken-tentacle' && e.currentHealth > 0);
          await kill(arm.id);
          await resolve();
          expect(await living('kraken-tentacle'), 1);
          await attackNow(boss, 'Crushing Coil');
          expect(await living('kraken-tentacle'), i < 2 ? 2 : 1);
        }
      });

      test('at low tide the cut arm stays cut', () async {
        final boss = await kraken();
        await tideStarted(const Duration(hours: 6, minutes: 1));
        await kill('arm1');
        await resolve();
        await attackNow(boss, 'Crushing Coil');
        expect(await living('kraken-tentacle'), 1);
        expect(await statuses.hasMarker('kraken', CombatMarkerType.regrowth),
            isFalse);
      });

      test('Ink Cloud and The Deep Rises', () async {
        final boss = await kraken();
        await tideStarted(const Duration(minutes: 1));
        await arm(boss);
        await kill('arm1');
        await enemies.updateEnemy(
            (await enemies.getEnemyById('arm2')).copyWith(currentHealth: 10));
        await enemies.updateEnemy(boss.copyWith(currentHealth: 90));
        await resolve();
        // Ink Cloud: Slowed.
        expect(await statuses.has(player.id, StatusEffectType.slow), isTrue);
        // The Deep Rises: both arms up at full health, Maelstrom next.
        expect(await living('kraken-tentacle'), 2);
        expect((await enemies.getEnemyById('arm2')).currentHealth, 70);
        expect((await timerOf('kraken')).payload, 'Maelstrom');
      });
    });
  });
}
