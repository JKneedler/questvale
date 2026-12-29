import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

List<dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as List<dynamic>;

void main() {
  sqfliteFfiInit();
  final gameData = GameData.fromJson(
    materialsJson: _json('data/materials.json'),
    questZonesJson: _json('data/quest_zones.json'),
  );
  final devZones = gameData.withBorrowedEnemies([
    for (final json in _json('data/dev_zones.json'))
      gameData.questZoneFromJson(json as Map<String, dynamic>),
  ]);
  final grounds = devZones.firstWhere((z) => z.id == 'training-grounds');
  final tour = devZones.firstWhere((z) => z.id == 'room-tour');

  group('Training Grounds data', () {
    test('is a dev zone, kept apart from the real zones', () {
      expect(grounds.isDev, isTrue);
      expect(gameData.questZones.any((z) => z.isDev), isFalse);
      expect(gameData.questZones.any((z) => z.id == grounds.id), isFalse);
    });

    test('is one fight that pays nothing on clear', () {
      expect(grounds.minFloors, 1);
      expect(grounds.maxFloors, 1);
      expect(grounds.maxEncountersPerFloor, 1);
      expect(grounds.completionExp, 0);
      expect(grounds.completionMaxGold, 0);
      expect(grounds.completionMaterialId, isNull);
    });

    test('every dummy has huge health, pays nothing and has art', () {
      expect(grounds.enemies.map((e) => e.id).toSet().length,
          grounds.enemies.length);
      for (final dummy in grounds.enemies) {
        expect(dummy.health, 1000000, reason: dummy.id);
        expect(dummy.experience, 0, reason: dummy.id);
        expect(dummy.maxGold, 0, reason: dummy.id);
        expect(dummy.drops, isEmpty, reason: dummy.id);
        expect(File('images/enemies/${dummy.id}.png').existsSync(), isTrue,
            reason: dummy.id);
      }
    });

    test('covers the variants the design names', () {
      EnemyData byId(String id) =>
          grounds.enemies.firstWhere((e) => e.id == id);
      expect(byId('armored-dummy').armor, greaterThan(0));
      for (final type in [DamageType.fire, DamageType.ice, DamageType.poison]) {
        expect(byId('${type.name}-immune-dummy').resists[type], 1.0);
        expect(byId('${type.name}-weak-dummy').resists[type], lessThan(0));
      }
      expect(byId('elite-dummy').role, EnemyRole.elite);
      expect(byId('boss-dummy').role, EnemyRole.boss);
      final attackers = grounds.enemies.where((e) => e.attacks.isNotEmpty);
      expect(attackers.map((e) => e.id), ['sparring-dummy']);
      expect(attackers.single.attacks.single.cooldown * 60, closeTo(10, 0.1));
    });
  });

  test('a fixed setup makes exactly those dummies, in order, as a fight',
      () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    final service = QuestService(db: db);
    final quest = Quest(
      id: 'q',
      zoneId: grounds.id,
      characterId: 'c',
      numFloors: 1,
      numEncountersCurFloor: 1,
      curFloor: 1,
      curEncounterNum: 1,
      createdAt: DateTime(2026, 12, 27),
    );
    final setup = ['boss-dummy', 'dummy', 'not-a-dummy', 'fire-immune-dummy'];
    for (var i = 0; i < 20; i++) {
      final encounter =
          await service.generateEncounter(quest, grounds, fixedEnemyIds: setup);
      expect(encounter.encounterType, EncounterType.genericCombat);
      expect(encounter.enemies.map((e) => e.enemyDataId),
          ['boss-dummy', 'dummy', 'fire-immune-dummy']);
      expect(encounter.enemies.map((e) => e.position), [0, 1, 2]);
      expect(
          encounter.enemies.every((e) => e.currentHealth == 1000000), isTrue);
    }
  });

  test('zoneById finds real and dev zones', () {
    final data = GameData.fromJson(
      materialsJson: _json('data/materials.json'),
      questZonesJson: _json('data/quest_zones.json'),
    )..devZones = devZones;
    expect(data.zoneById('training-grounds'), isA<QuestZone>());
    expect(data.zoneById(data.questZones.first.id), data.questZones.first);
    expect(data.zoneById('nowhere'), isNull);
  });

  group('Room Tour', () {
    Quest atRoom(int n) => Quest(
          id: 'q',
          zoneId: tour.id,
          characterId: 'c',
          numFloors: 1,
          numEncountersCurFloor: tour.scriptedRooms.length,
          curFloor: 1,
          curEncounterNum: n,
          createdAt: DateTime(2026, 12, 28),
        );

    test('is a dev zone of one floor, a room per scripted room', () {
      expect(tour.isDev, isTrue);
      expect(tour.minFloors, 1);
      expect(tour.maxFloors, 1);
      expect(tour.minEncountersPerFloor, tour.scriptedRooms.length);
      expect(tour.maxEncountersPerFloor, tour.scriptedRooms.length);
    });

    test('fights Fieldlands\' roster, with its own mini-boss', () {
      final fieldlands = gameData.questZones.first;
      for (final enemy in fieldlands.enemies) {
        expect(tour.enemies.map((e) => e.id), contains(enemy.id));
      }
      expect(tour.miniBoss!.id, 'rat-king');
      expect(tour.boss!.id, fieldlands.boss!.id);
    });

    test('every room type comes up once, in order', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      final service = QuestService(db: db);
      final types = <EncounterType>[];
      for (var n = 1; n <= tour.scriptedRooms.length; n++) {
        final encounter = await service.generateEncounter(atRoom(n), tour);
        types.add(encounter.encounterType);
        if (tour.scriptedRooms[n - 1] == QuestService.eliteRoom) {
          expect(encounter.enemies.first.isElite, isTrue);
        }
        if (encounter.encounterType == EncounterType.miniBoss) {
          expect(encounter.enemies.single.enemyDataId, 'rat-king');
        }
        if (encounter.encounterType == EncounterType.finalBoss) {
          expect(encounter.enemies.single.enemyDataId, tour.boss!.id);
        }
      }
      expect(types, [
        EncounterType.genericCombat,
        EncounterType.playerAmbush,
        EncounterType.enemyAmbush,
        EncounterType.genericCombat,
        EncounterType.chest,
        EncounterType.shrine,
        EncounterType.campfire,
        EncounterType.strandedMerchant,
        EncounterType.miniBoss,
        EncounterType.finalBoss,
      ]);
      // Every EncounterType a quest can roll is in the tour.
      expect(types.toSet(), EncounterType.values.toSet());
      await db.close();
    });
  });
}
