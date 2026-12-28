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

// Ember Caverns (B11, C8): Heat, the Kiln Keeper's Stoke, Cinderback's
// return, and Forgeheart's Temper and shell.

class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

CastHitSize _hit(int landed, {DamageType type = DamageType.physical}) =>
    CastHitSize(raw: landed, landed: landed, damageType: type);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  late QuestZone ember;
  setUpAll(() {
    final data = GameData.fromJson(
      materialsJson:
          jsonDecode(File('data/materials.json').readAsStringSync()) as List,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
    );
    ember = data.questZones.firstWhere((z) => z.id == 'ember-caverns');
  });

  test('the zone data: roster, Heat, Cinderback and Forgeheart', () {
    expect(ember.modifier!.id, ZoneModifiers.heat);
    expect(ember.normalEnemies.map((e) => e.id).toSet(), {
      'cinder-bat',
      'basalt-brute',
      'flame-imp',
      'kiln-keeper',
      'cinder-hound',
    });
    final imp = ember.enemies.firstWhere((e) => e.id == 'flame-imp');
    expect(imp.resistFor(DamageType.fire), 1.0);
    expect(ember.miniBoss!.returns.single.name, 'Eruption');
    final heart = ember.boss!;
    expect(heart.traitId, 'temper');
    expect(heart.resistFor(DamageType.fire), 1.0);
    expect(heart.breaks.single.hook, 'shellCracks');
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
      statuses.zoneModifierId = ZoneModifiers.heat;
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

    EnemyData? dataFor(Enemy e) => ember.dataFor(e);

    Future<void> attackNow(Enemy enemy, String move) async {
      await engine.scheduleNextMove(
          enemy: enemy,
          enemyData: dataFor(enemy)!,
          encounter: await encounter(),
          move: move);
      await engine.forceAttackNow(enemy.id);
      await engine.reconcile(
          encounter: await encounter(),
          character:
              await CharacterRepository(db: db).getCharacterById(player.id),
          playerCombatStats: stats(),
          enemyDataFor: dataFor,
          zoneTier: 3,
          random: _NoRolls(),
          zoneModifierId: ZoneModifiers.heat);
    }

    Future<void> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.heat);

    group('Heat', () {
      test('every Burn is sized 50% harder when applied, both ways', () async {
        await insert('bat', 'cinder-bat', 18);
        await statuses.applyBurn(
            targetId: 'bat',
            encounterId: 'enc',
            tickDamage: 2,
            applicationDuration: const Duration(hours: 4));
        expect(
            (await statuses.statusEffectRepository
                    .getInstance('bat', StatusEffectType.burn))!
                .magnitude,
            3.0);
        await statuses.applyBurn(
            targetId: player.id,
            encounterId: 'enc',
            tickDamage: 0,
            exactTickDamage: 1,
            targetIsPlayer: true,
            applicationDuration: const Duration(hours: 4));
        expect(
            (await statuses.statusEffectRepository
                    .getInstance(player.id, StatusEffectType.burn))!
                .magnitude,
            1.5);
      });

      test('a Frozen enemy takes more damage, not less', () async {
        await insert('brute', 'basalt-brute', 44);
        final combat = CombatService(db: db, questZone: ember);
        final hit =
            DamageData(damageMultiplier: 3, damageType: SkillDamageType.fire);
        final warm =
            await combat.applyDamage(hit, stats(), 'brute', isCrit: false);
        await enemies.updateEnemy(
            (await enemies.getEnemyById('brute')).copyWith(currentHealth: 44));
        await combat.statusEffectService.applyFreeze(
            targetId: 'brute',
            encounterId: 'enc',
            duration: const Duration(hours: 2));
        final frozen =
            await combat.applyDamage(hit, stats(), 'brute', isCrit: false);
        expect(frozen.damageDone, greaterThan(warm.damageDone));
        expect(ZoneModifiers.frozenTaken(null), 0.75);
      });
    });

    test('the Kiln Keeper\'s Stoke shields every living enemy', () async {
      final keeper = await insert('keeper', 'kiln-keeper', 33);
      await insert('bat', 'cinder-bat', 18, position: 1);
      await insert('dead', 'cinder-bat', 0, position: 2);
      await attackNow(keeper, 'Stoke');
      Future<bool> shielded(String id) =>
          statuses.has(id, StatusEffectType.shield);
      expect(await shielded('keeper'), isTrue);
      expect(await shielded('bat'), isTrue);
      expect(await shielded('dead'), isFalse);
    });

    group('Cinderback\'s Eruption (on its return)', () {
      test('Shields itself only if you were already Burning', () async {
        final back = await insert('back', 'cinderback', 160, returnCount: 1);
        expect(dataFor(back)!.attacks.map((a) => a.name), contains('Eruption'));
        await attackNow(back, 'Eruption');
        expect(await statuses.has('back', StatusEffectType.shield), isFalse);
        // Now you're Burning (from that Eruption): the next one feeds.
        expect(await statuses.has(player.id, StatusEffectType.burn), isTrue);
        await attackNow(back, 'Eruption');
        expect(await statuses.has('back', StatusEffectType.shield), isTrue);
      });
    });

    group('Forgeheart\'s Temper', () {
      Future<int> temper() => temperOf(statuses, 'heart');

      test('each attack adds 1 (up to 3); each makes its hits +25%', () async {
        final heart = await insert('heart', 'forgeheart', 295);
        final data = dataFor(heart)!;
        final fist = data.attacks.firstWhere((a) => a.name == 'Hammer Fist');
        expect((await engine.withEnrage('heart', fist, data: data)).damage, 20);
        for (var i = 1; i <= 4; i++) {
          await attackNow(heart, 'Hammer Fist');
          expect(await temper(), min(i, 3));
        }
        // 20 × 1.75 = 35.
        expect((await engine.withEnrage('heart', fist, data: data)).damage, 35);
        expect(roundHalfToEven(22.5), 22);
        expect(roundHalfToEven(23.5), 24);
      });

      test('Meltdown: 30 + 10 per Temper, and spends it', () async {
        final heart = await insert('heart', 'forgeheart', 295);
        final data = dataFor(heart)!;
        await statuses.setMarker('heart', CombatMarkerType.temper, stacks: 3);
        final melt = data.attacks.firstWhere((a) => a.name == meltdown);
        expect((await engine.withEnrage('heart', melt, data: data)).damage, 60);
        await attackNow(heart, meltdown);
        expect(await temper(), 0);
      });

      test('Ice or 20+ hits vent 1; a Freeze vents all', () async {
        final heart = await insert('heart', 'forgeheart', 295);
        final data = dataFor(heart)!;
        final vent = BossTraits.castHitSizeHooks['temper']!;
        await statuses.setMarker('heart', CombatMarkerType.temper, stacks: 3);
        await vent(statuses, heart, data, _hit(19));
        expect(await temper(), 3);
        await vent(statuses, heart, data, _hit(20));
        expect(await temper(), 2);
        await vent(statuses, heart, data, _hit(4, type: DamageType.ice));
        expect(await temper(), 1);
        await statuses.setMarker('heart', CombatMarkerType.temper, stacks: 3);
        await statuses.applyFreeze(
            targetId: 'heart',
            encounterId: 'enc',
            duration: const Duration(hours: 1));
        await resolve();
        expect(await temper(), 0);
      });

      test('Shell Cracks: loses Fire immunity, +2 Temper', () async {
        final heart = await insert('heart', 'forgeheart', 295);
        expect(await statuses.isImmuneToDot('heart', StatusEffectType.burn),
            isFalse,
            reason: 'enemyDataFor is unset on this service');
        final combatStatuses =
            CombatService(db: db, questZone: ember).statusEffectService;
        expect(
            await combatStatuses.isImmuneToDot('heart', StatusEffectType.burn),
            isTrue);
        await enemies.updateEnemy(heart.copyWith(currentHealth: 147));
        await resolve();
        expect(await temper(), 2);
        final live = await statuses.liveDefenses('heart', dataFor(heart));
        expect(live!.resistFor(DamageType.fire), -0.5);
        expect(
            await combatStatuses.isImmuneToDot('heart', StatusEffectType.burn),
            isFalse);
      });
    });
  });
}
