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
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Verdant Hollow (B11, C8): Living wood, the Thornwarden, the Crystal
// Spriggan's Pixie light and its Call the Glade break.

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

  late GameData data;
  late QuestZone hollow;
  setUpAll(() {
    data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    hollow = data.questZones.firstWhere((z) => z.id == 'verdant-hollow');
  });

  group('the zone data', () {
    test('roster, modifier, mini-boss and boss', () {
      expect(hollow.modifier!.id, ZoneModifiers.livingWood);
      expect(hollow.normalEnemies.map((e) => e.id).toSet(), {
        'sporeling',
        'bramble-bear',
        'mossback-tortoise',
        'glade-dryad',
        'thorn-creeper',
      });
      expect(hollow.miniBoss!.id, 'thornwarden');
      final spriggan = hollow.boss!;
      expect(spriggan.id, 'crystal-spriggan');
      expect(spriggan.traitId, 'pixieLight');
      expect(spriggan.companions, ['verdant-pixie', 'verdant-pixie']);
      expect(spriggan.breaks.single.hook, 'callTheGlade');
      expect(spriggan.attacks.where((a) => a.isUltimate), hasLength(1));
      // Pixies are companions: never in a normal fight, and they pay nothing.
      final pixie = hollow.enemies.firstWhere((e) => e.id == 'verdant-pixie');
      expect(pixie.role, EnemyRole.companion);
      expect(pixie.experience, 0);
      expect(pixie.maxGold, 0);
    });

    test('heals name their targets', () {
      EnemyAttackEffect healOf(String enemy, String attack) => hollow.enemies
          .firstWhere((e) => e.id == enemy)
          .attacks
          .firstWhere((a) => a.name == attack)
          .effects
          .single;
      expect(healOf('glade-dryad', 'Mend').healTarget, 'all');
      expect(healOf('glade-dryad', 'Mend').amount, 6);
      expect(healOf('thornwarden', 'Sap Drink').target, 'self');
      expect(healOf('verdant-pixie', 'Mend').target, 'boss');
      expect(healOf('verdant-pixie', 'Mend').summary, 'Heals its boss for 4');
    });

    test('Old Tusk\'s Mud Wallow heals only itself', () {
      final wallow = data.questZones.first.boss!.breaks.single;
      expect(
          wallow.effects
              .firstWhere((e) => e.kind == EnemyAttackEffectKind.heal)
              .target,
          'self');
    });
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

    Future<Enemy> insert(String id, String dataId, int health, int position,
        {bool summoned = false}) async {
      final enemy = Enemy(
          id: id,
          enemyDataId: dataId,
          encounterId: 'enc',
          currentHealth: health,
          position: position,
          isSummoned: summoned);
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

    EnemyData? dataFor(Enemy e) => hollow.dataFor(e);

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.livingWood);

    // [enemy]'s [attack], made now.
    Future<void> attackNow(Enemy enemy, String attack) async {
      await engine.scheduleNextMove(
          enemy: enemy,
          enemyData: dataFor(enemy)!,
          encounter: await encounter(),
          move: attack);
      await engine.forceAttackNow(enemy.id);
      await engine.reconcile(
          encounter: await encounter(),
          character:
              await CharacterRepository(db: db).getCharacterById(player.id),
          playerCombatStats: stats(),
          enemyDataFor: dataFor,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.livingWood);
    }

    Future<int> health(String id) async =>
        (await enemies.getEnemyById(id)).currentHealth;

    test('Living wood: a hit on your health heals the attacker 2', () async {
      final bear = await insert('bear', 'bramble-bear', 10, 0);
      await attackNow(bear, 'Swipe');
      expect(await health('bear'), 12);
    });

    test('Living wood: a hit a Shield soaks heals nothing', () async {
      final bear = await insert('bear', 'bramble-bear', 10, 0);
      await statuses.applyShield(
          targetId: player.id,
          encounterId: 'enc',
          magnitude: 50,
          duration: const Duration(hours: 6),
          maxMagnitude: 50);
      await attackNow(bear, 'Swipe');
      expect(await health('bear'), 10);
    });

    test('Burning or Poisoned enemies can\'t be healed by anything', () async {
      final bear = await insert('bear', 'bramble-bear', 10, 0);
      final dryad = await insert('dryad', 'glade-dryad', 10, 1);
      await statuses.applyBurn(
          targetId: bear.id,
          encounterId: 'enc',
          tickDamage: 1,
          applicationDuration: const Duration(hours: 6));
      await attackNow(bear, 'Swipe');
      expect(await health('bear'), 10);
      // The Dryad's Mend heals her (and her own hit's heal-on-hit) but not
      // the Burning bear.
      await attackNow(dryad, 'Mend');
      expect(await health('bear'), 10);
      expect(await health('dryad'), 18);
    });

    test('a pixie\'s Mend heals only the Spriggan', () async {
      await insert('spriggan', 'crystal-spriggan', 30, 0);
      final pixie = await insert('p1', 'verdant-pixie', 10, 1);
      await attackNow(pixie, 'Mend');
      expect(await health('spriggan'), 34);
      // Its own heal-on-hit (Living wood) still lands on the pixie.
      expect(await health('p1'), 12);
    });

    test('Pixie light halves the Spriggan\'s damage while a pixie lives',
        () async {
      await insert('spriggan', 'crystal-spriggan', 70, 0);
      final p1 = await insert('p1', 'verdant-pixie', 21, 1);
      final p2 = await insert('p2', 'verdant-pixie', 21, 2);
      expect(await resolve(), isTrue);
      expect(await statuses.hasMarker('spriggan', CombatMarkerType.pixieLight),
          isTrue);
      expect(await statuses.takenBy('spriggan', 10), 5);
      // The pixies themselves take full damage.
      expect(await statuses.takenBy('p1', 10), 10);
      // One pixie down: still lit. Both down: the light goes out at once,
      // even before the marker catches up.
      await enemies.updateEnemy(p1.copyWith(currentHealth: 0));
      expect(await statuses.takenBy('spriggan', 10), 5);
      await enemies.updateEnemy(p2.copyWith(currentHealth: 0));
      expect(await statuses.takenBy('spriggan', 10), 10);
      expect(await resolve(), isTrue);
      expect(await statuses.hasMarker('spriggan', CombatMarkerType.pixieLight),
          isFalse);
    });

    test('Call the Glade: a pixie into a fallen one\'s place, relit', () async {
      await insert('spriggan', 'crystal-spriggan', 35, 0);
      await insert('p1', 'verdant-pixie', 0, 1);
      await insert('p2', 'verdant-pixie', 0, 2);
      expect(await resolve(), isTrue);
      final present = await enemies.getEnemiesByEncounterId('enc');
      final add = present.singleWhere((e) => e.isSummoned);
      expect(add.enemyDataId, 'verdant-pixie');
      expect(add.position, 1);
      expect(add.currentHealth, 21);
      expect(await statuses.takenBy('spriggan', 10), 5);
      expect(await statuses.hasMarker('spriggan', CombatMarkerType.pixieLight),
          isTrue);
    });

    test('Call the Glade with no pixie fallen heals every enemy 6', () async {
      await insert('spriggan', 'crystal-spriggan', 35, 0);
      await insert('p1', 'verdant-pixie', 10, 1);
      await insert('p2', 'verdant-pixie', 10, 2);
      await statuses.applyPoison(
          targetId: 'p2',
          encounterId: 'enc',
          tickDamage: 1,
          applicationDuration: const Duration(hours: 6));
      await resolve();
      expect(await health('spriggan'), 41);
      expect(await health('p1'), 16);
      // Poisoned: Living wood blocks it.
      expect(await health('p2'), 10);
      expect(
          (await enemies.getEnemiesByEncounterId('enc'))
              .where((e) => e.isSummoned),
          isEmpty);
    });
  });
}
