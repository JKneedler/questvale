import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Boss rooms built for B11's zones (vault: Combat Overview, Enemy
// Vocabulary, "Kit shape"; Quests/Overview, "Mini-Boss"): breaks,
// companions, a boss's death ending the fight, mini-boss returns and zone
// modifiers.

class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

EnemyAttackData _attack(String name, {int damage = 4}) => EnemyAttackData(
    name: name,
    damage: damage,
    damageType: DamageType.physical,
    cooldown: 6,
    weight: 1);

EnemyData _enemy(String id,
        {int health = 100,
        EnemyRole role = EnemyRole.normal,
        List<EnemyAttackData>? attacks,
        List<EnemyBreak> breaks = const [],
        List<String> companions = const [],
        List<EnemyAttackData> returns = const [],
        Set<int> returnOpeners = const {}}) =>
    EnemyData(
        id: id,
        name: id,
        rarity: Rarity.common,
        enemyType: EnemyType.beast,
        experience: 50,
        health: health,
        minGold: 5,
        maxGold: 5,
        spawnRate: role == EnemyRole.normal ? 1 : 0,
        role: role,
        attacks: attacks ?? [_attack('Gore'), _attack('Root Up')],
        drops: const [],
        breaks: breaks,
        companions: companions,
        returns: returns,
        returnOpeners: returnOpeners);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  test('zone data reads modifiers, traits, breaks, companions and returns', () {
    final data = GameData.fromJson(materialsJson: const [], questZonesJson: [
      {
        'id': 'z',
        'name': 'Z',
        'requiredLevel': 1,
        'maxLevel': 10,
        'minFloors': 1,
        'maxFloors': 2,
        'minEncountersPerFloor': 5,
        'maxEncountersPerFloor': 5,
        'completionMinGold': 0,
        'completionMaxGold': 0,
        'completionExp': 0,
        'modifier': {
          'id': 'living-wood',
          'name': 'Living wood',
          'description': 'Enemies heal 2 when they hit you.'
        },
        'enemies': [
          {
            'id': 'boss',
            'name': 'Boss',
            'rarity': 0,
            'enemyType': 5,
            'role': 'boss',
            'experience': 1,
            'health': 80,
            'minGold': 0,
            'maxGold': 0,
            'spawnRate': 0.0,
            'trait': {'name': 'Riled', 'description': 'It charges.'},
            'companions': ['pixie', 'pixie'],
            'breaks': [
              {'at': 0.33, 'name': 'Second'},
              {
                'at': 0.66,
                'name': 'First',
                'nextMove': 'Gore',
                'effects': [
                  {'type': 'shield', 'amount': 10, 'hours': 6.0}
                ]
              },
            ],
            'attacks': [
              {
                'name': 'Gore',
                'damage': 9,
                'damageType': 0,
                'cooldown': 6.0,
                'weight': 1.0
              }
            ],
            'returns': [
              {
                'name': 'Ride Down',
                'damage': 5,
                'damageType': 0,
                'cooldown': 5.0,
                'weight': 1.0,
                'opens': true
              }
            ],
            'drops': []
          },
          {
            'id': 'old',
            'name': 'Old',
            'rarity': 0,
            'enemyType': 5,
            'experience': 1,
            'health': 8,
            'minGold': 0,
            'maxGold': 0,
            'spawnRate': 0.3,
            'retired': true,
            'attacks': [
              {
                'name': 'Bite',
                'damage': 2,
                'damageType': 0,
                'cooldown': 3.0,
                'weight': 1.0
              }
            ],
            'drops': []
          },
        ],
      }
    ]);
    final zone = data.questZones.single;
    expect(zone.modifier!.name, 'Living wood');
    final boss = zone.boss!;
    expect(boss.traitName, 'Riled');
    expect(boss.companions, ['pixie', 'pixie']);
    // Highest first, whatever order the data gives.
    expect(boss.breaks.map((b) => b.name), ['First', 'Second']);
    expect(boss.breaks.first.atLabel, '66%');
    expect(boss.breaks.first.effects.single.kind, EnemyAttackEffectKind.shield);
    expect(boss.returns.single.name, 'Ride Down');
    expect(boss.openingMoveFor(1), 'Ride Down');
    expect(boss.openingMoveFor(0), isNull);
    // A retired placeholder never fights or shows.
    expect(zone.normalEnemies, isEmpty);
    expect(zone.shownEnemies.map((e) => e.id), ['boss']);
    expect(zone.enemies, hasLength(2));
  });

  group('boss rooms', () {
    final pixie = _enemy('pixie', health: 21, role: EnemyRole.companion);
    final spriggan = _enemy('spriggan',
        health: 70, role: EnemyRole.boss, companions: ['pixie', 'pixie']);
    final warden = _enemy('warden',
        health: 55,
        role: EnemyRole.miniBoss,
        returns: [_attack('Lunge'), _attack('Howl')],
        returnOpeners: {1});
    final zone = QuestZone(
      id: 'z',
      name: 'Z',
      requiredLevel: 1,
      maxLevel: 10,
      minFloors: 3,
      maxFloors: 3,
      minEncountersPerFloor: 5,
      maxEncountersPerFloor: 5,
      completionMinGold: 0,
      completionMaxGold: 0,
      completionExp: 0,
      enemies: [_enemy('rat', health: 10), pixie, spriggan, warden],
    );
    final service = QuestService(db: _UnusedDatabase(), random: _NoRolls());
    Quest quest(int floor) => Quest(
          id: 'q',
          zoneId: 'z',
          characterId: 'c',
          numFloors: 3,
          numEncountersCurFloor: 5,
          curFloor: floor,
          curEncounterNum: 5,
          createdAt: DateTime(2026),
        );

    test('a final boss starts with its companions beside it', () async {
      final room = await service.generateEncounter(quest(3), zone);
      expect(room.encounterType, EncounterType.finalBoss);
      expect(room.enemies.map((e) => e.enemyDataId),
          ['spriggan', 'pixie', 'pixie']);
      expect(room.enemies.map((e) => e.position), [0, 1, 2]);
      // Companions aren't normal enemies.
      expect(zone.normalEnemies.map((e) => e.id), ['rat']);
    });

    test('companions pay nothing: the boss pays the room', () async {
      final room = await service.generateEncounter(quest(3), zone);
      final reward = service.generateEncounterReward(
          const Character(
              id: 'c',
              name: 'Test',
              characterClass: CharacterClass.mage,
              level: 1,
              gold: 0,
              currentExp: 0,
              currentHealth: 10,
              actionPoints: 0),
          room,
          quest(3),
          zone);
      expect(reward.xp, 50);
      // The boss's Rune Dust (8 × tier I); no rune on this roll (C5).
      expect(reward.materialRewards.map((m) => m.materialId), ['rune-dust']);
      expect(reward.materialRewards.single.quantity, 8);
      expect(reward.runeRewards, isEmpty);
    });

    test('a mini-boss comes back with one more special each floor', () async {
      expect(QuestService.miniBossReturnsFor(quest(1)), 0);
      final second = await service.generateEncounter(quest(2), zone);
      expect(second.encounterType, EncounterType.miniBoss);
      final enemy = second.enemies.single;
      expect(enemy.returnCount, 1);
      expect(zone.dataFor(enemy)!.attacks.map((a) => a.name),
          ['Gore', 'Root Up', 'Lunge']);
      expect(warden.openingMoveFor(1), isNull);
      expect(warden.openingMoveFor(2), 'Howl');
      expect(
          zone.dataFor(enemy.copyWith(returnCount: 5))!.attacks, hasLength(4));
    });
  });

  group('in a fight', () {
    late Database db;
    late Character player;
    late EnemyAttackSchedulingService engine;
    final fired = <String>[];
    final tusk = _enemy('tusk', health: 80, role: EnemyRole.boss, breaks: [
      const EnemyBreak(
          at: 0.5,
          name: 'Mud Wallow',
          nextMove: 'Root Up',
          hook: 'test-hook',
          effects: [
            EnemyAttackEffect(kind: EnemyAttackEffectKind.heal, amount: 8),
            EnemyAttackEffect(kind: EnemyAttackEffectKind.slow, hours: 2),
          ]),
    ]);
    final twoBreaks =
        _enemy('colossus', health: 90, role: EnemyRole.boss, breaks: const [
      EnemyBreak(at: 0.66, name: 'First'),
      EnemyBreak(at: 0.33, name: 'Second'),
    ]);
    final pixie = _enemy('pixie', health: 21, role: EnemyRole.companion);
    final all = {
      for (final e in [tusk, twoBreaks, pixie]) e.id: e
    };
    EnemyData? dataFor(Enemy e) => all[e.enemyDataId];

    setUp(() async {
      fired.clear();
      BossTraits.breakHooks['test-hook'] =
          (context, b) async => fired.add('${context.enemy.id}:${b.name}');
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      player = await CharacterCreationService(db: db)
          .create(name: 'Lab', characterClass: CharacterClass.mage);
      engine = EnemyAttackSchedulingService(db: db);
    });

    tearDown(() {
      BossTraits.breakHooks.remove('test-hook');
      return db.close();
    });

    Encounter encounter(List<Enemy> enemies) => Encounter(
        id: 'enc',
        encounterType: EncounterType.finalBoss,
        questId: 'q',
        createdAt: Clock.now(),
        enemies: enemies);

    PlayerCombatStats stats() => PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: player.equippedEquipmentList);

    Future<bool> resolve(List<Enemy> enemies) => engine.resolveFightRules(
        encounter: encounter(enemies),
        characterId: player.id,
        playerCombatStats: stats(),
        enemyDataFor: dataFor,
        random: _NoRolls());

    Future<Enemy> insert(
        String id, String dataId, int health, int position) async {
      final enemy = Enemy(
          id: id,
          enemyDataId: dataId,
          encounterId: 'enc',
          currentHealth: health,
          position: position);
      await EnemyRepository(db: db).insertEnemy(enemy);
      return enemy;
    }

    test('crossing 50% fires the break once, at once', () async {
      var boss = await insert('b', 'tusk', 41, 0);
      await engine.scheduleNextMove(
          enemy: boss,
          enemyData: tusk,
          encounter: encounter([boss]),
          move: 'Gore');
      expect(await resolve([boss]), isFalse);
      boss = boss.copyWith(currentHealth: 40);
      await EnemyRepository(db: db).updateEnemy(boss);
      expect(await resolve([boss]), isTrue);
      // Healed 8, Slowed you without a hit, swapped its pending move and
      // set off its hook.
      expect(
          (await EnemyRepository(db: db).getEnemyById('b')).currentHealth, 48);
      expect(
          await engine.combatService.statusEffectService
              .has(player.id, StatusEffectType.slow),
          isTrue);
      final timer = await ScheduledTimerRepository(db: db)
          .getTimerForOwner('b', ScheduledTimerKind.enemyMove);
      expect(timer!.payload, 'Root Up');
      expect(fired, ['b:Mud Wallow']);
      // Back under 50% later: it doesn't fire again.
      await EnemyRepository(db: db)
          .updateEnemy(boss.copyWith(currentHealth: 10));
      expect(await resolve([boss]), isFalse);
      expect(fired, hasLength(1));
    });

    test('two breaks crossed at once fire highest first', () async {
      final boss = await insert('c', 'colossus', 20, 0);
      await resolve([boss]);
      final marker = await engine.combatService.statusEffectService
          .getMarker('c', CombatMarkerType.breaksFired);
      expect(marker!.stacks, 2);
    });

    test('a boss killed outright fires no break', () async {
      final boss = await insert('b', 'tusk', 0, 0);
      expect(await resolve([boss]), isFalse);
      expect(fired, isEmpty);
    });

    test('a final boss\'s death wins the fight', () async {
      final boss = await insert('b', 'tusk', 0, 0);
      final left = await insert('p1', 'pixie', 21, 1);
      await engine.scheduleNextMove(
          enemy: left, enemyData: pixie, encounter: encounter([boss, left]));
      expect(await resolve([boss, left]), isTrue);
      expect(
          (await EnemyRepository(db: db).getEnemyById('p1')).currentHealth, 0);
      expect(
          await ScheduledTimerRepository(db: db)
              .getTimerForOwner('p1', ScheduledTimerKind.enemyMove),
          isNull);
    });

    test('Riled: the third cast hit turns a pending Gore into Charge',
        () async {
      final riled = EnemyData(
          id: 'tusk',
          name: 'Old Tusk',
          rarity: Rarity.common,
          enemyType: EnemyType.beast,
          experience: 0,
          health: 80,
          minGold: 0,
          maxGold: 0,
          spawnRate: 0,
          role: EnemyRole.boss,
          traitId: 'riled',
          attacks: [
            _attack('Gore', damage: 9),
            _attack('Root Up'),
            EnemyAttackData(
                name: 'Charge',
                damage: 12,
                damageType: DamageType.physical,
                cooldown: 6,
                weight: 0),
          ],
          drops: const []);
      final boss = await insert('b', 'tusk', 80, 0);
      await engine.scheduleNextMove(
          enemy: boss,
          enemyData: riled,
          encounter: encounter([boss]),
          move: 'Gore');
      Future<String?> pending() async => (await ScheduledTimerRepository(db: db)
              .getTimerForOwner('b', ScheduledTimerKind.enemyMove))
          ?.payload;
      for (var cast = 1; cast <= 3; cast++) {
        await engine.noteCastHits(
            enemyIds: {'b'},
            encounter: encounter([boss]),
            enemyDataFor: (_) => riled);
        expect(await pending(), cast < 3 ? 'Gore' : 'Charge',
            reason: 'cast $cast');
      }
      // Charge is never picked on its own.
      for (var i = 0; i < 20; i++) {
        expect(
            EnemyAttackSchedulingService.selectMove(riled.attacks, Random(i))
                .name,
            isNot('Charge'));
      }
    });

    test('a queued move is used when the next attack is armed', () async {
      final boss = await insert('b', 'tusk', 80, 0);
      await engine.queueMove('b', tusk, 'Root Up');
      final timer = await engine.scheduleNextMove(
          enemy: boss, enemyData: tusk, encounter: encounter([boss]));
      expect(timer.payload, 'Root Up');
      // Used up.
      expect(
          await engine.combatService.statusEffectService
              .getMarker('b', CombatMarkerType.nextMove),
          isNull);
    });
  });

  test('the v38 migration adds returnCount, and runs twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await db.execute('CREATE TABLE ${Enemy.enemyTableName} (id TEXT)');
    await db.insert(Enemy.enemyTableName, {'id': 'e'});
    await QuestvaleDB.migrateEnemyReturnCount(db);
    await QuestvaleDB.migrateEnemyReturnCount(db);
    final row = (await db.query(Enemy.enemyTableName)).single;
    expect(row[Enemy.returnCountColumnName], 0);
    await db.close();
  });
}

class _UnusedDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('database not expected in these tests');
}
