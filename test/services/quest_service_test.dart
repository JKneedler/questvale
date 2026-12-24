import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:sqflite/sqflite.dart';

// Never touched by the methods under test; only needed to build the service.
class _UnusedDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('database not expected in these tests');
}

// Hands out a fixed sequence of nextDouble values (repeating the last), so
// each roll can be steered.
class _ScriptedRandom implements Random {
  final List<double> doubles;
  final int fixedInt;
  int _i = 0;
  _ScriptedRandom(this.doubles, {this.fixedInt = 0});

  @override
  double nextDouble() {
    final v = doubles[min(_i, doubles.length - 1)];
    _i++;
    return v;
  }

  @override
  int nextInt(int max) => min(fixedInt, max - 1);

  @override
  bool nextBool() => false;
}

QuestService _service(Random random) =>
    QuestService(db: _UnusedDatabase(), random: random);

EnemyData _enemyData(String id, double spawnRate) => EnemyData(
      id: id,
      name: id,
      rarity: Rarity.common,
      enemyType: EnemyType.beast,
      experience: 1,
      health: 10,
      minGold: 0,
      maxGold: 0,
      spawnRate: spawnRate,
      immunities: const [],
      resistances: const [],
      weaknesses: const [],
      attacks: const [],
      drops: const [],
    );

QuestZone _zone({
  int requiredLevel = 1,
  int minFloors = 1,
  int maxFloors = 1,
  int minEncounters = 5,
  int maxEncounters = 7,
  List<EnemyData>? enemies,
}) =>
    QuestZone(
      id: 'zone',
      name: 'Zone',
      requiredLevel: requiredLevel,
      maxLevel: 10,
      minFloors: minFloors,
      maxFloors: maxFloors,
      minEncountersPerFloor: minEncounters,
      maxEncountersPerFloor: maxEncounters,
      completionMinGold: 0,
      completionMaxGold: 0,
      completionExp: 0,
      enemies: enemies ?? [_enemyData('rat', 1)],
    );

Quest _quest({
  int numFloors = 1,
  int curFloor = 1,
  int curEncounterNum = 1,
  int numEncountersCurFloor = 5,
}) =>
    Quest(
      id: 'quest',
      zoneId: 'zone',
      characterId: 'character',
      numFloors: numFloors,
      numEncountersCurFloor: numEncountersCurFloor,
      curFloor: curFloor,
      curEncounterNum: curEncounterNum,
      createdAt: DateTime(2026),
    );

Character _character({int level = 1}) => Character(
      id: 'character',
      name: 'Test',
      characterClass: CharacterClass.mage,
      level: level,
      gold: 0,
      currentExp: 0,
      currentHealth: 10,
      actionPoints: 0,
    );

void main() {
  group('rollEncounterType', () {
    test('the first room of a quest is always a fight', () {
      final service = _service(_ScriptedRandom([0.0]));
      expect(service.rollEncounterType(_quest()), EncounterType.genericCombat);
    });

    test('later rooms are a chest under the chest chance', () {
      final quest = _quest(curEncounterNum: 2);
      expect(_service(_ScriptedRandom([0.14])).rollEncounterType(quest),
          EncounterType.chest);
      expect(_service(_ScriptedRandom([0.15])).rollEncounterType(quest),
          EncounterType.genericCombat);
    });

    test('the first room of a later floor can be a chest', () {
      final quest = _quest(numFloors: 2, curFloor: 2, curEncounterNum: 1);
      expect(_service(_ScriptedRandom([0.0])).rollEncounterType(quest),
          EncounterType.chest);
    });
  });

  group('rollEnemyCount', () {
    test('1 / 2 / 3 at 25 / 50 / 25', () {
      expect(_service(_ScriptedRandom([0.0])).rollEnemyCount(), 1);
      expect(_service(_ScriptedRandom([0.24])).rollEnemyCount(), 1);
      expect(_service(_ScriptedRandom([0.25])).rollEnemyCount(), 2);
      expect(_service(_ScriptedRandom([0.74])).rollEnemyCount(), 2);
      expect(_service(_ScriptedRandom([0.75])).rollEnemyCount(), 3);
      expect(_service(_ScriptedRandom([0.999])).rollEnemyCount(), 3);
    });
  });

  group('rollChestRarity', () {
    test('50 / 30 / 15 / 4 / 1', () {
      Rarity roll(double d) => _service(_ScriptedRandom([d])).rollChestRarity();
      expect(roll(0.49), Rarity.common);
      expect(roll(0.50), Rarity.uncommon);
      expect(roll(0.79), Rarity.uncommon);
      expect(roll(0.80), Rarity.rare);
      expect(roll(0.94), Rarity.rare);
      expect(roll(0.95), Rarity.epic);
      expect(roll(0.98), Rarity.epic);
      expect(roll(0.99), Rarity.legendary);
    });
  });

  group('pickEnemy', () {
    final enemies = [_enemyData('a', 0.3), _enemyData('b', 0.7)];

    test('follows spawn rates', () {
      expect(_service(_ScriptedRandom([0.29])).pickEnemy(enemies).id, 'a');
      expect(_service(_ScriptedRandom([0.31])).pickEnemy(enemies).id, 'b');
    });

    test('rates are relative, not required to sum to 1', () {
      final scaled = [_enemyData('a', 3), _enemyData('b', 7)];
      expect(_service(_ScriptedRandom([0.29])).pickEnemy(scaled).id, 'a');
      expect(_service(_ScriptedRandom([0.31])).pickEnemy(scaled).id, 'b');
    });

    test('all-zero rates fall back to equal odds', () {
      final zero = [_enemyData('a', 0), _enemyData('b', 0)];
      expect(
          _service(_ScriptedRandom([0], fixedInt: 1)).pickEnemy(zero).id, 'b');
    });
  });

  group('generateEncounter', () {
    test('a fight has the rolled number of enemies, in positions', () async {
      // 0.5 → 2 enemies; then one pick per enemy.
      final service = _service(_ScriptedRandom([0.5, 0.0, 0.9]));
      final zone = _zone(enemies: [_enemyData('a', 1), _enemyData('b', 1)]);
      final encounter = await service.generateEncounter(_quest(), zone);
      expect(encounter.encounterType, EncounterType.genericCombat);
      expect(encounter.chestRarity, isNull);
      expect(encounter.enemies.map((e) => e.enemyDataId), ['a', 'b']);
      expect(encounter.enemies.map((e) => e.position), [0, 1]);
      expect(encounter.enemies.every((e) => e.encounterId == encounter.id),
          isTrue);
    });

    test('a chest has a rolled rarity and no enemies', () async {
      // 0.0 → chest; 0.85 → Rare.
      final service = _service(_ScriptedRandom([0.0, 0.85]));
      final encounter =
          await service.generateEncounter(_quest(curEncounterNum: 3), _zone());
      expect(encounter.encounterType, EncounterType.chest);
      expect(encounter.chestRarity, Rarity.rare);
      expect(encounter.enemies, isEmpty);
    });
  });

  group('advance', () {
    test('moves to the next room on the same floor', () {
      final next = _service(_ScriptedRandom([0]))
          .advance(_quest(curEncounterNum: 2), _zone());
      expect(next.curFloor, 1);
      expect(next.curEncounterNum, 3);
    });

    test('a new floor starts at room 1 with its own room count', () {
      final zone = _zone(minEncounters: 6, maxEncounters: 9);
      final quest =
          _quest(numFloors: 2, curEncounterNum: 5, numEncountersCurFloor: 5);
      final next =
          _service(_ScriptedRandom([0], fixedInt: 2)).advance(quest, zone);
      expect(next.curFloor, 2);
      expect(next.curEncounterNum, 1);
      expect(next.numEncountersCurFloor, 8);
    });

    test('isOnLastEncounter only on the last room of the last floor', () {
      expect(
          QuestService.isOnLastEncounter(
              _quest(numFloors: 2, curEncounterNum: 5)),
          isFalse);
      expect(
          QuestService.isOnLastEncounter(
              _quest(numFloors: 2, curFloor: 2, curEncounterNum: 5)),
          isTrue);
    });
  });

  group('level requirement', () {
    test('a zone above the player level cannot be started', () async {
      final service = _service(_ScriptedRandom([0]));
      final zone = _zone(requiredLevel: 5);
      expect(QuestService.meetsLevelRequirement(_character(level: 4), zone),
          isFalse);
      expect(QuestService.meetsLevelRequirement(_character(level: 5), zone),
          isTrue);
      // Refused before the database is touched.
      expect(await service.beginQuestGeneration(_character(level: 4), zone),
          isFalse);
    });
  });
}
