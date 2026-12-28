import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_page.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Ambushes and Elites (vault: Quests/Overview, "Ambush odds", "Player
// Ambush", "Enemy Ambush", "Elites"; decided 2026-12-28, C6).

class _UnusedDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('database not expected in these tests');
}

// Hands out a fixed sequence of nextDouble values (repeating the last).
class _ScriptedRandom implements Random {
  final List<double> doubles;
  int _i = 0;
  _ScriptedRandom(this.doubles);

  @override
  double nextDouble() => doubles[min(_i++, doubles.length - 1)];

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

QuestService _service(List<double> rolls) =>
    QuestService(db: _UnusedDatabase(), random: _ScriptedRandom(rolls));

const _rat = EnemyData(
  id: 'rat',
  name: 'Rat',
  rarity: Rarity.common,
  enemyType: EnemyType.beast,
  experience: 8,
  health: 10,
  minGold: 1,
  maxGold: 3,
  spawnRate: 1,
  attacks: [
    EnemyAttackData(
        name: 'Bite',
        damage: 3,
        damageType: DamageType.physical,
        cooldown: 2.5,
        weight: 1),
  ],
  drops: [
    EnemyDropData.gear(dropChance: 0.1),
    EnemyDropData.gear(dropChance: 0.7),
  ],
);

final _zone = QuestZone(
  id: 'zone',
  name: 'Zone',
  requiredLevel: 1,
  maxLevel: 10,
  minFloors: 1,
  maxFloors: 1,
  minEncountersPerFloor: 5,
  maxEncountersPerFloor: 5,
  completionMinGold: 0,
  completionMaxGold: 0,
  completionExp: 0,
  enemies: const [_rat],
);

Quest _quest({int curEncounterNum = 1}) => Quest(
      id: 'quest',
      zoneId: 'zone',
      characterId: 'character',
      numFloors: 1,
      numEncountersCurFloor: 5,
      curFloor: 1,
      curEncounterNum: curEncounterNum,
      createdAt: DateTime(2026),
    );

void main() {
  group('ambush odds', () {
    test('a fight is a Player Ambush at 10%, an Enemy Ambush at 15%', () {
      EncounterType roll(double d) => _service([d]).rollFightType();
      expect(roll(0.0), EncounterType.playerAmbush);
      expect(roll(0.099), EncounterType.playerAmbush);
      expect(roll(0.10), EncounterType.enemyAmbush);
      expect(roll(0.249), EncounterType.enemyAmbush);
      expect(roll(0.25), EncounterType.genericCombat);
    });

    test('the first room can be ambushed', () {
      expect(_service([0.0]).rollEncounterType(_quest(), _zone),
          EncounterType.playerAmbush);
    });

    test('a later room rolls for a chest first, then the fight type', () {
      expect(
          _service([0.5, 0.2])
              .rollEncounterType(_quest(curEncounterNum: 2), _zone),
          EncounterType.enemyAmbush);
    });

    test('ambushes are fights and name themselves on the progress chip', () {
      expect(EncounterType.playerAmbush.isCombatEncounter(), isTrue);
      expect(EncounterType.enemyAmbush.isCombatEncounter(), isTrue);
      expect(EncounterType.playerAmbush.label, 'First strike');
      expect(EncounterType.enemyAmbush.label, 'Ambushed');
    });
  });

  group('Enemy Ambush first strike', () {
    test('the first attack lands 30s in; later ones keep the cooldown', () {
      final now = DateTime(2026, 12, 28, 12);
      final enemy = Enemy(
          id: 'e',
          enemyDataId: 'rat',
          encounterId: 'x',
          currentHealth: 10,
          position: 0);
      final ambushed = EnemyAttackSchedulingService.buildInitialTimer(
        enemy: enemy,
        encounterId: 'x',
        move: _rat.attacks.first,
        now: now,
        id: 't',
        lands: QuestService.enemyAmbushFirstStrike,
      );
      expect(ambushed.nextTriggerAt, now.add(const Duration(seconds: 30)));
      final normal = EnemyAttackSchedulingService.buildInitialTimer(
        enemy: enemy,
        encounterId: 'x',
        move: _rat.attacks.first,
        now: now,
        id: 't',
      );
      expect(
          normal.nextTriggerAt, now.add(const Duration(hours: 2, minutes: 30)));
    });
  });

  group('Elites', () {
    test('an Elite is the enemy scaled up', () {
      final elite = _rat.asElite();
      expect(elite.id, 'rat');
      expect(elite.role, EnemyRole.elite);
      expect(elite.health, 25);
      expect(elite.attacks.single.damage, 6);
      expect(elite.attacks.single.cooldown, 5);
      expect(elite.experience, 20);
      expect([elite.minGold, elite.maxGold], [3, 8]);
      // Drop chances double, capped at certain.
      expect(elite.drops.map((d) => d.dropChance), [0.2, 1.0]);
    });

    test('a fight rolls each enemy at 5%, at most one Elite', () async {
      // Plain fight, 3 enemies, then pick + elite roll per enemy: the first
      // is elite (0.01), and nothing more is rolled once one is.
      final encounter = await _service([0.5, 0.99, 0.0, 0.01, 0.0, 0.0, 0.0])
          .generateEncounter(_quest(), _zone);
      expect(encounter.enemies.map((e) => e.isElite), [true, false, false]);
      expect(encounter.enemies.map((e) => e.currentHealth), [25, 10, 10]);
      // 0.05 is not under the chance.
      final none = await _service([0.5, 0.0, 0.0, 0.05])
          .generateEncounter(_quest(), _zone);
      expect(none.enemies.single.isElite, isFalse);
    });

    test('a boss room never rolls an Elite', () async {
      final withBoss = _zone.copyWith(enemies: [
        _rat,
        const EnemyData(
            id: 'boar',
            name: 'Boar',
            rarity: Rarity.rare,
            enemyType: EnemyType.beast,
            experience: 1,
            health: 100,
            minGold: 0,
            maxGold: 0,
            spawnRate: 0,
            role: EnemyRole.boss,
            attacks: [],
            drops: []),
      ]);
      final boss = await _service([0.0])
          .generateEncounter(_quest(curEncounterNum: 5), withBoss);
      expect(boss.encounterType, EncounterType.finalBoss);
      expect(boss.enemies.single.isElite, isFalse);
    });

    test('QuestZone.dataFor scales an Elite and leaves others alone', () {
      const enemy = Enemy(
          id: 'e',
          enemyDataId: 'rat',
          encounterId: 'x',
          currentHealth: 10,
          position: 0);
      expect(_zone.dataFor(enemy)!.health, 10);
      expect(_zone.dataFor(enemy.copyWith(isElite: true))!.health, 25);
      expect(_zone.dataFor(enemy.copyWith(enemyDataId: 'gone')), isNull);
    });
  });

  group('v35 migration', () {
    setUpAll(sqfliteFfiInit);

    test('adds Enemies.isElite, can run twice, and round-trips', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      // The v34 table, without the column.
      await db.execute('CREATE TABLE ${Enemy.enemyTableName} ('
          'id VARCHAR PRIMARY KEY, enemyDataId VARCHAR NOT NULL, '
          'encounterId VARCHAR NOT NULL, currentHealth INTEGER NOT NULL, '
          'position INTEGER NOT NULL)');
      await db.insert(Enemy.enemyTableName, {
        'id': 'old',
        'enemyDataId': 'rat',
        'encounterId': 'x',
        'currentHealth': 7,
        'position': 0,
      });
      await QuestvaleDB.migrateEliteEnemies(db);
      await QuestvaleDB.migrateEliteEnemies(db);
      // Later migrations, so the repository's rows fit.
      await QuestvaleDB.migrateSummonedEnemies(db);
      await QuestvaleDB.migrateEnemyReturnCount(db);
      final repository = EnemyRepository(db: db);
      await repository.insertEnemy(const Enemy(
          id: 'new',
          enemyDataId: 'rat',
          encounterId: 'x',
          currentHealth: 25,
          position: 1,
          isElite: true));
      final enemies = await repository.getEnemiesByEncounterId('x');
      expect({for (final e in enemies) e.id: e.isElite},
          {'old': false, 'new': true});
      await db.close();
    });
  });

  test('only ambush rooms get a banner', () {
    expect(ambushBanner(EncounterType.playerAmbush)!.first, 'Ambush!');
    expect(ambushBanner(EncounterType.enemyAmbush)!.first, 'Ambushed!');
    for (final type in EncounterType.values) {
      if (type == EncounterType.playerAmbush ||
          type == EncounterType.enemyAmbush) {
        continue;
      }
      expect(ambushBanner(type), isNull, reason: '$type');
    }
  });
}
