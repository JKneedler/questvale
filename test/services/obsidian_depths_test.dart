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

// Obsidian Depths (B11, C8): Resonance, reflection (Prism Sentinel,
// Geodeheart's Facet Shield, the Obsidian Colossus's Black Mirror) and the
// Colossus's breaks.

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

  late QuestZone depths;
  // The same zone with a tiny Prism Sentinel, so a level 1 cast is "big".
  late QuestZone smallPrism;
  late SkillService skills;
  setUpAll(() async {
    QuestZone load({int? prismHealth}) {
      final zones =
          jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List;
      if (prismHealth != null) {
        final zone = zones.firstWhere((z) => z['id'] == 'obsidian-depths');
        final prism = (zone['enemies'] as List)
            .firstWhere((e) => e['id'] == 'prism-sentinel');
        prism['health'] = prismHealth;
      }
      final data = GameData.fromJson(
        materialsJson:
            jsonDecode(File('data/materials.json').readAsStringSync()) as List,
        questZonesJson: zones,
      );
      return data.questZones.firstWhere((z) => z.id == 'obsidian-depths');
    }

    depths = load();
    smallPrism = load(prismHealth: 4);
    skills = SkillService(gameData: await GameData.load());
  });

  test('the zone data: roster, Resonance, Geodeheart and the Colossus', () {
    expect(depths.modifier!.id, ZoneModifiers.resonance);
    expect(depths.normalEnemies.map((e) => e.id).toSet(), {
      'shard-mite',
      'obsidian-golem',
      'prism-sentinel',
      'acid-crawler',
      'shardfang-lurker',
    });
    final geode = depths.miniBoss!;
    expect(geode.traitId, 'facets');
    expect(geode.withReturns(2).attacks.map((a) => a.name),
        containsAll(['Facet Shield', 'Amethyst Pulse']));
    final colossus = depths.boss!;
    expect(colossus.traitId, 'blackMirror');
    expect(colossus.armor, 150);
    expect(colossus.breaks.map((b) => b.hook),
        ['firstPlateFalls', 'heartExposed']);
  });

  test('reflection: the share of what a hit removed above the threshold', () {
    int r(int raw, int removed) => CombatService.reflectedAmount(reflective,
        raw: raw, removed: removed, maxHealth: 100);
    expect(r(20, 20), 0); // under 25
    expect(r(45, 45), 6); // 30% of 20
    expect(r(45, 30), 2); // capped at what it removed: 30% of 5 (1.5 → 2)
    expect(r(200, 200), 52); // 30% of 175 (52.5 → 52)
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
        ..zoneModifierId = ZoneModifiers.resonance;
      statuses = engine.combatService.statusEffectService;
      statuses.zoneModifierId = ZoneModifiers.resonance;
      enemies = EnemyRepository(db: db);
      zone = depths;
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
          zoneModifierId: ZoneModifiers.resonance);
    }

    Future<bool> resolve() async => engine.resolveFightRules(
        encounter: await encounter(),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls(),
        zoneModifierId: ZoneModifiers.resonance);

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

    Future<int> resonanceOf(String id) async =>
        (await statuses.getMarker(id, CombatMarkerType.resonance))?.stacks ?? 0;

    group('Resonance', () {
      test('same elemental type charges; a switch pays +25%', () async {
        await insert('crawler', 'acid-crawler', 1000);
        expect(
            await ZoneModifiers.resonate(
                ZoneModifiers.resonance, statuses, 'crawler', DamageType.fire),
            0);
        expect(await resonanceOf('crawler'), 0);
        await ZoneModifiers.resonate(
            ZoneModifiers.resonance, statuses, 'crawler', DamageType.fire);
        expect(await resonanceOf('crawler'), 1);
        expect(
            await ZoneModifiers.resonate(ZoneModifiers.resonance, statuses,
                'crawler', DamageType.physical),
            ZoneModifiers.resonanceSwitch);
        // Physical never charges; switching doesn't clear.
        await ZoneModifiers.resonate(
            ZoneModifiers.resonance, statuses, 'crawler', DamageType.physical);
        expect(await resonanceOf('crawler'), 1);
        // Elsewhere it's nothing.
        expect(
            await ZoneModifiers.resonate(
                null, statuses, 'crawler', DamageType.ice),
            0);
      });

      test('real casts: two Firebolts charge, up to 3', () async {
        await insert('crawler', 'acid-crawler', 1000);
        for (var i = 0; i < 5; i++) {
          await cast('mage-1-firebolt', 'crawler');
        }
        expect(await resonanceOf('crawler'), 3);
        await cast('mage-1-arcane_bolt', 'crawler');
        expect(await resonanceOf('crawler'), 3);
        expect(
            (await statuses.getMarker('crawler', CombatMarkerType.lastHitType))
                ?.refId,
            '${DamageType.physical.index}');
      });

      test('each stack adds 15% to its next attack, beside Enrage; spent',
          () async {
        final crawler = await insert('crawler', 'acid-crawler', 43);
        await statuses.setMarker('crawler', CombatMarkerType.resonance,
            stacks: 2);
        await statuses.setMarker('crawler', CombatMarkerType.enraged,
            stacks: 1, refId: '50');
        final spit = await engine.withEnrage(
            'crawler', dataFor(crawler)!.attacks.single,
            data: dataFor(crawler));
        expect(spit.damage, 13); // 7 × 1.8
        await attackNow(crawler, 'Acid Spit');
        expect(await resonanceOf('crawler'), 0);
      });
    });

    group('Reflection', () {
      test('a big cast hit on a Prism Sentinel comes back, never below 1',
          () async {
        zone = smallPrism;
        await insert('prism', 'prism-sentinel', 1000);
        final repo = CharacterRepository(db: db);
        final before = (await repo.getCharacterById(player.id)).currentHealth;
        await cast('mage-1-firebolt', 'prism');
        final after = (await repo.getCharacterById(player.id)).currentHealth;
        expect(after, lessThan(before));

        await repo.updateCharacter((await repo.getCharacterById(player.id))
            .copyWith(currentHealth: 1));
        await cast('mage-1-firebolt', 'prism');
        expect((await repo.getCharacterById(player.id)).currentHealth, 1);
      });

      test('Geodeheart reflects only while its Facet Shield holds', () async {
        final geode = await insert('geode', 'geodeheart', 300, returnCount: 1);
        expect(await BossTraits.reflectionFor(statuses, geode, dataFor(geode)!),
            isNull);
        await statuses.applyShield(
            targetId: 'geode',
            encounterId: 'enc',
            magnitude: 50,
            duration: const Duration(hours: 6),
            maxMagnitude: 300);
        expect(
            (await BossTraits.reflectionFor(statuses, geode, dataFor(geode)!))
                ?.share,
            0.30);
      });

      test('Black Mirror steps down per break', () async {
        final colossus = await insert('colossus', 'obsidian-colossus', 540);
        final data = dataFor(colossus)!;
        expect(
            (await BossTraits.reflectionFor(statuses, colossus, data))!.share,
            0.30);
        await statuses.setMarker('colossus', CombatMarkerType.breaksFired,
            stacks: 1);
        expect(
            (await BossTraits.reflectionFor(statuses, colossus, data))!.share,
            0.15);
        await statuses.setMarker('colossus', CombatMarkerType.breaksFired,
            stacks: 2);
        expect(
            await BossTraits.reflectionFor(statuses, colossus, data), isNull);
      });
    });

    group('The Colossus', () {
      test('First Plate Falls: the next attack adds what it reflected',
          () async {
        final colossus = await insert('colossus', 'obsidian-colossus', 540);
        final data = dataFor(colossus)!;
        await BossTraits.noteReflected(statuses, colossus, data, 7);
        await BossTraits.noteReflected(statuses, colossus, data, 5);
        await arm(colossus, move: 'Obsidian Fist');
        await enemies.updateEnemy(colossus.copyWith(currentHealth: 300));
        await resolve();
        final fist = data.attacks.firstWhere((a) => a.name == 'Obsidian Fist');
        expect(
            (await engine.withEnrage('colossus', fist, data: data)).damage, 68);
        await attackNow(
            await enemies.getEnemyById('colossus'), 'Obsidian Fist');
        expect(
            (await engine.withEnrage('colossus', fist, data: data)).damage, 56);
      });

      test('Heart Exposed: Armor 75 and two whole-Shield strips', () async {
        final colossus = await insert('colossus', 'obsidian-colossus', 540);
        final data = dataFor(colossus)!;
        await arm(colossus, move: 'Obsidian Fist');
        await enemies.updateEnemy(colossus.copyWith(currentHealth: 150));
        await resolve();
        expect((await statuses.liveDefenses('colossus', data))!.armor, 75);
        for (var i = 0; i < 2; i++) {
          await statuses.applyShield(
              targetId: player.id,
              encounterId: 'enc',
              magnitude: 40,
              duration: const Duration(hours: 8),
              maxMagnitude: 1000);
          await attackNow(
              await enemies.getEnemyById('colossus'), 'Glass Storm');
          expect(
              (await statuses.statusEffectRepository
                      .getInstance(player.id, StatusEffectType.shield))
                  ?.magnitude,
              isNull,
              reason: 'strip ${i + 1}');
        }
        final fist = data.attacks.firstWhere((a) => a.name == 'Obsidian Fist');
        expect(
            (await engine.withEnrage('colossus', fist, data: data))
                .effects
                .any((e) => e.kind.name == 'strip'),
            isFalse);
      });
    });
  });
}
