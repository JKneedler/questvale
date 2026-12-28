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
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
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

// Cragspire Foothills (B11, C8): Rockfall, Skyrend's Stoop (a self pull),
// and Granitemaw's Stone skin, Rally and Crack.

CastHitSize _hit(int raw) =>
    CastHitSize(raw: raw, landed: raw, damageType: DamageType.physical);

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

  late QuestZone crags;
  setUpAll(() {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    crags = data.questZones.firstWhere((z) => z.id == 'cragspire-foothills');
  });

  test('the zone data: roster, Rockfall, Skyrend and Granitemaw', () {
    expect(crags.modifier!.id, ZoneModifiers.rockfall);
    expect(crags.normalEnemies.map((e) => e.id).toSet(), {
      'scree-kobold',
      'crag-ogre',
      'shale-golem',
      'ridge-harpy',
      'cliff-ram',
    });
    EnemyData byId(String id) => crags.enemies.firstWhere((e) => e.id == id);
    expect(byId('crag-ogre').enemyType, EnemyType.giant);
    expect(byId('shale-golem').enemyType, EnemyType.construct);
    expect(byId('shale-golem').armor, 36);
    final stoop =
        crags.miniBoss!.attacks.firstWhere((a) => a.name == 'Stoop').effects;
    expect(stoop.map((e) => e.kind),
        [EnemyAttackEffectKind.enrage, EnemyAttackEffectKind.pull]);
    expect(stoop.last.target, 'self');
    final maw = crags.boss!;
    expect(maw.id, 'granitemaw');
    expect(maw.armor, 40);
    expect(maw.traitId, 'stoneSkin');
    expect(maw.companions, ['giantkin-slinger', 'giantkin-slinger']);
    expect(maw.breaks.single.hook, 'crack');
    expect(byId('giantkin-slinger').traitId, 'packStone');
    expect(byId('giantkin-slinger').role, EnemyRole.companion);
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
        encounterType: EncounterType.finalBoss,
        questId: 'q',
        createdAt: Clock.now(),
        enemies: await enemies.getEnemiesByEncounterId('enc'));

    PlayerCombatStats stats() => PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: player.equippedEquipmentList);

    EnemyData? dataFor(Enemy e) => crags.dataFor(e);

    Future<void> arm(Enemy enemy, String move) async => engine.scheduleNextMove(
        enemy: enemy,
        enemyData: dataFor(enemy)!,
        encounter: await encounter(),
        move: move);

    Future<int> reconcile() async {
      final before =
          (await CharacterRepository(db: db).getCharacterById(player.id))
              .currentHealth;
      final result = await engine.reconcile(
          encounter: await encounter(),
          character:
              await CharacterRepository(db: db).getCharacterById(player.id),
          playerCombatStats: stats(),
          enemyDataFor: dataFor,
          zoneTier: 2,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.rockfall);
      return before - result.character.currentHealth;
    }

    Future<void> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.rockfall);

    Future<Duration> untilAttack(String id) async {
      final timer = await engine.scheduledTimerRepository
          .getTimerForOwner(id, ScheduledTimerKind.enemyMove);
      return timer!.nextTriggerAt.difference(Clock.now());
    }

    test('Stoop: Enrages +100% and pulls its own next attack to 1h', () async {
      final sky = await insert('sky', 'skyrend', 107);
      await arm(sky, 'Stoop');
      await engine.forceAttackNow('sky');
      await reconcile();
      final left = await untilAttack('sky');
      expect(left, lessThanOrEqualTo(const Duration(hours: 1)));
      expect(left, greaterThan(const Duration(minutes: 50)));
      final enraged = await statuses.getMarker('sky', CombatMarkerType.enraged);
      expect(enraged!.refId, '100');
      expect(enraged.stacks, 1);
    });

    test('Rally pulls each living slinger to land in 10 minutes', () async {
      final maw = await insert('maw', 'granitemaw', 150);
      final s1 = await insert('s1', 'giantkin-slinger', 32, position: 1);
      await arm(s1, 'Sling Stone');
      await statuses.setMarker('s1', CombatMarkerType.staggered);
      expect(await untilAttack('s1'), greaterThan(const Duration(hours: 3)));
      await engine.completeAttack(
          enemy: maw,
          enemyData: dataFor(maw)!,
          encounter: await encounter(),
          attack: dataFor(maw)!.attacks.firstWhere((a) => a.name == 'Rally'),
          enemyDataFor: dataFor,
          random: _NoRolls());
      expect(await untilAttack('s1'),
          lessThanOrEqualTo(const Duration(minutes: 10, seconds: 1)));
      // A pull clears Stagger.
      expect(
          await statuses.hasMarker('s1', CombatMarkerType.staggered), isFalse);
    });

    group('Stone skin', () {
      Future<double> armor() async => statuses.liveArmor('maw', crags.boss);

      test('starts at 40; hits of 20+ chip 5; slinger hits pack 5 back',
          () async {
        final maw = await insert('maw', 'granitemaw', 150);
        final s1 = await insert('s1', 'giantkin-slinger', 32, position: 1);
        await resolve();
        expect(
            (await statuses.getMarker('maw', CombatMarkerType.stoneSkin))!
                .refId,
            '40');
        final chip = BossTraits.castHitSizeHooks['stoneSkin']!;
        await chip(statuses, maw, crags.boss!, _hit(19));
        expect(await armor(), 40);
        await chip(statuses, maw, crags.boss!, _hit(20));
        await chip(statuses, maw, crags.boss!, _hit(60));
        expect(await armor(), 30);
        // A slinger's hit that lands packs 5 back, up to 40.
        await arm(s1, 'Sling Stone');
        await engine.forceAttackNow('s1');
        await reconcile();
        expect(await armor(), 35);
      });

      test('hits on it go through its live Armor', () async {
        await insert('maw', 'granitemaw', 150);
        final combat = CombatService(db: db, questZone: crags);
        final hit = DamageData(
            damageMultiplier: 4, damageType: SkillDamageType.physical);
        await statuses.setMarker('maw', CombatMarkerType.stoneSkin,
            refId: '40');
        final armored =
            await combat.applyDamage(hit, stats(), 'maw', isCrit: false);
        await statuses.setMarker('maw', CombatMarkerType.stoneSkin, refId: '0');
        final bare =
            await combat.applyDamage(hit, stats(), 'maw', isCrit: false);
        expect(bare.damageDone, greaterThan(armored.damageDone));
      });

      test('Crack at 50% drops it to 0 for good, and Enrages', () async {
        await insert('maw', 'granitemaw', 75);
        final s1 = await insert('s1', 'giantkin-slinger', 32, position: 1);
        await resolve();
        expect(await armor(), 0);
        expect(
            (await statuses.getMarker('maw', CombatMarkerType.enraged))!.refId,
            '50');
        await arm(s1, 'Sling Stone');
        await engine.forceAttackNow('s1');
        await reconcile();
        expect(await armor(), 0);
      });
    });

    group('Rockfall', () {
      test('the clock starts with the fight; nothing falls before 6h',
          () async {
        final kobold = await insert('k', 'scree-kobold', 14);
        await ZoneModifiers.onFightStart(
            ZoneModifiers.rockfall, statuses, [kobold], 'enc',
            characterId: player.id);
        expect(await reconcile(), 0);
        final next = ZoneModifiers.nextRockfall(await statuses
            .combatMarkerRepository
            .getMarkersForOwner(player.id));
        expect(next!.difference(Clock.now()).inMinutes, closeTo(360, 1));
      });

      test('rocks hit you and every Staggered enemy, once per reconcile',
          () async {
        await insert('k', 'scree-kobold', 14);
        await insert('ogre', 'crag-ogre', 36, position: 1);
        await insert('maw', 'granitemaw', 150, position: 2);
        await statuses.setMarker('k', CombatMarkerType.staggered);
        await statuses.setMarker('maw', CombatMarkerType.staggered);
        // Two falls came due: they collapse into one.
        final start = Clock.now()
            .subtract(const Duration(hours: 12, minutes: 1))
            .millisecondsSinceEpoch;
        await statuses.setMarker(player.id, CombatMarkerType.rockfall,
            refId: '$start;0');
        final taken = await reconcile();
        expect(taken, inInclusiveRange(1, 7));
        Future<int> health(String id) async =>
            (await enemies.getEnemyById(id)).currentHealth;
        expect(await health('k'), 13); // 10% of 14, rounded
        expect(await health('ogre'), 36); // not Staggered
        expect(await health('maw'), 142); // 5% of 150 for a boss
        // Not due again until the next 6h.
        expect(await reconcile(), 0);
        expect(await health('k'), 13);
      });
    });
  });
}
