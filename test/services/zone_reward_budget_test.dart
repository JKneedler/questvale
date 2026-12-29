import 'package:collection/collection.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/run_shape.dart';
import 'package:questvale/services/zone_reward_budget.dart';

List<QuestZone> _shippedZones() => GameData.fromJson(
      materialsJson: jsonDecode(File('data/materials.json').readAsStringSync())
          as List<dynamic>,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync())
              as List<dynamic>,
    ).questZones;

void main() {
  group('ZoneRewardBudget', () {
    test('exp per AP matches the vault table for zones 1–12', () {
      const expected = [
        16, 19.6, 24, 29.4, 36, 44.1, 54, 66.1, 81, 99.2, 121.5, 148.8 //
      ];
      for (var zone = 1; zone <= 12; zone++) {
        expect(
            ZoneRewardBudget.expPerAp(zone), closeTo(expected[zone - 1], 0.051),
            reason: 'zone $zone');
      }
    });

    test('gold per AP matches the vault table for zones 1–12', () {
      const expected = [
        6, 7.3, 9, 11, 13.5, 16.5, 20.2, 24.8, 30.4, 37.2, 45.6, 55.8 //
      ];
      for (var zone = 1; zone <= 12; zone++) {
        expect(ZoneRewardBudget.goldPerAp(zone),
            closeTo(expected[zone - 1], 0.051),
            reason: 'zone $zone');
      }
    });

    test('every zone\'s completion bonus is the same share of its run budget',
        () {
      // Runs grow with the zone (vault: Combat Formulas, AP per Run), so
      // each bonus is its run's budget × Fieldlands' share, keeping exp and
      // gold per AP on budget. Enemy rewards make up the rest (C8).
      final zones = _shippedZones();
      expect(zones.length, 12);
      for (var i = 0; i < zones.length; i++) {
        final zone = zones[i];
        final ap = ZoneRewardBudget.expectedApPerRun(zone);
        final exp = ZoneRewardBudget.expPerRun(i + 1, ap) *
            ZoneRewardBudget.completionExpShare;
        final gold = ZoneRewardBudget.goldPerRun(i + 1, ap) *
            ZoneRewardBudget.completionGoldShare;
        expect(zone.completionExp, closeTo(exp, 1), reason: zone.id);
        // 40–60 in Fieldlands: the range is ±20% around the average.
        expect(zone.completionMinGold, closeTo(gold * 0.8, 1), reason: zone.id);
        expect(zone.completionMaxGold, closeTo(gold * 1.2, 1), reason: zone.id);
      }
    });

    test('a run\'s AP weighs its rooms by kind', () {
      // Fieldlands: 6 rooms on one floor. The first is a fight, the last
      // the boss (4 rooms' worth), and the 4 between are a chest, Shrine,
      // Campfire or Stranded Merchant 27% of the time:
      // (1 + 4 × 0.73 + 4) × 2.5 = 19.8 AP.
      final fieldlands = _shippedZones().first;
      expect(
          ZoneRewardBudget.expectedApPerRun(fieldlands), closeTo(19.8, 1e-9));
      expect(fieldlands.completionExp, 158);
      expect(fieldlands.completionMinGold, 53);
      expect(fieldlands.completionMaxGold, 79);
      // Two floors add a mini-boss room (2 rooms' worth) at the first
      // floor's end.
      final twoFloors = fieldlands.copyWith(minFloors: 2, maxFloors: 2);
      expect(ZoneRewardBudget.expectedApPerRun(twoFloors),
          closeTo((1 + 9 * 0.73 + 2 + 4) * 2.5, 1e-9));
    });

    test('boss rooms weigh more each tier (B11)', () {
      const mini = [2, 2.5, 3, 3.5, 4, 4.5];
      for (var tier = 1; tier <= 6; tier++) {
        expect(ZoneRewardBudget.miniBossRoomWeight(tier), mini[tier - 1]);
        expect(ZoneRewardBudget.bossRoomWeight(tier), 2 * mini[tier - 1]);
      }
      // Heart of the Abyss: about 150 AP a run in rooms, 163.5 with its
      // summons (QUES-40).
      final heart = _shippedZones().last;
      expect(ZoneRewardBudget.expectedApPerRun(heart), closeTo(163.5, 0.1));
      // Verdant Hollow: about 28 AP.
      expect(ZoneRewardBudget.expectedApPerRun(_shippedZones()[1]),
          closeTo(28.2, 0.1));
    });

    group('summons cost AP and pay nothing (QUES-40)', () {
      QuestZone zone(String id) =>
          _shippedZones().firstWhere((z) => z.id == id);

      test('a zone without summoners costs only its rooms', () {
        for (final id in [
          'fieldlands',
          'cragspire-foothills',
          'ember-caverns'
        ]) {
          expect(ZoneRewardBudget.expectedSummonHealthPerRun(zone(id)), 0,
              reason: id);
        }
      });

      test('a summon adds its health at the zone\'s rate, to AP only', () {
        final heart = zone('heart-of-the-abyss');
        final shape = RunShape.expected(heart, assumeBosses: true);
        final summons = ZoneRewardBudget.expectedSummonHealthPerRun(heart);
        expect(summons, greaterThan(0));
        expect(
            ZoneRewardBudget.expectedApPerRun(heart),
            closeTo(
                (shape.fights +
                        shape.miniBossRooms *
                            ZoneRewardBudget.miniBossRoomWeight(6) +
                        ZoneRewardBudget.bossRoomWeight(6) +
                        summons / ZoneRewardBudget.averageFightHealth(heart)) *
                    ZoneRewardBudget.apPerRoom,
                1e-9));
        // The paid health leaves them out.
        expect(
            ZoneRewardBudget.expectedEnemyHealthPerRun(heart),
            closeTo(
                shape.fights * ZoneRewardBudget.paidFightHealth(heart) +
                    (shape.miniBossRooms *
                                ZoneRewardBudget.miniBossRoomWeight(6) +
                            ZoneRewardBudget.bossRoomWeight(6)) *
                        ZoneRewardBudget.averageFightHealth(heart),
                1e-9));
      });

      test('each summoning move counts once a fight, within its limit', () {
        // The Bog Hag's Leech Swarm: one 12-HP leech in her one room.
        expect(
            ZoneRewardBudget.expectedSummonHealthPerRun(zone('ashfen-marsh')),
            closeTo(12, 1e-9));
        // Greymane's Howl calls one kin (70 HP) a use, at most 2 a fight.
        final steppe = zone('howling-steppe');
        expect(ZoneRewardBudget.movesSummonHealth(steppe, steppe.boss!.attacks),
            closeTo(70, 1e-9));
      });

      test('the Heart\'s Systole and the Kraken\'s Deep Rises count', () {
        final heart = zone('heart-of-the-abyss');
        // Systole: 2 Void Spawn (73 HP each).
        expect(ZoneRewardBudget.breaksSummonHealth(heart, heart.boss!),
            closeTo(146, 1e-9));
        // Deep Rises regrows both 70-HP arms; regrowth after attacks
        // (tide-dependent) is left out.
        final coast = zone('shattered-coast');
        expect(ZoneRewardBudget.breaksSummonHealth(coast, coast.boss!),
            closeTo(140, 1e-9));
        expect(ZoneRewardBudget.expectedSummonHealthPerRun(coast),
            closeTo(140, 1e-9));
      });

      test('a normal summoner counts once a fight it\'s in', () {
        // The Abyss Caller (spawn 0.15 of the Heart's normal pool) calls
        // one 73-HP Void Spawn: × its chance to be in a fight of 1–3.
        final heart = zone('heart-of-the-abyss');
        final normal = heart.normalEnemies;
        final total = normal.fold<double>(0, (a, e) => a + e.spawnRate);
        final p =
            heart.enemies.firstWhere((e) => e.id == 'abyss-caller').spawnRate /
                total;
        final present = (25 * p +
                50 * (1 - (1 - p) * (1 - p)) +
                25 * (1 - (1 - p) * (1 - p) * (1 - p))) /
            100;
        expect(ZoneRewardBudget.normalFightSummonHealth(heart),
            closeTo(present * 73, 1e-9));
      });
    });

    group('rewards follow health', () {
      EnemyData enemy(String id, int health, double spawn,
              {Rarity rarity = Rarity.common,
              EnemyRole role = EnemyRole.normal}) =>
          EnemyData(
              id: id,
              name: id,
              rarity: rarity,
              enemyType: EnemyType.beast,
              experience: 0,
              health: health,
              minGold: 0,
              maxGold: 0,
              spawnRate: spawn,
              role: role,
              attacks: const [],
              drops: const []);
      final fieldlands = _shippedZones().first.copyWith(enemies: [
        enemy('a', 10, 1),
        enemy('b', 20, 1),
        enemy('boss', 80, 0, role: EnemyRole.boss),
      ]);

      test('a fight is the spawn-weighted enemy × 2 enemies', () {
        expect(ZoneRewardBudget.enemiesPerFight, 2);
        expect(ZoneRewardBudget.averageFightHealth(fieldlands), 30);
      });

      test('every point of health pays the same, the boss on its weight', () {
        // 7.92 fights' worth of rooms (3.92 fights + a boss weighing 4)
        // × 30.
        expect(ZoneRewardBudget.expectedEnemyHealthPerRun(fieldlands),
            closeTo(237.6, 1e-9));
        // 158.4 enemy exp (half of 19.8 AP × 16) over 237.6 health.
        expect(ZoneRewardBudget.expPerHealth(1, fieldlands),
            closeTo(158.4 / 237.6, 1e-9));
        // Enemy gold less the chests' (0.6 chests × 9.15).
        expect(ZoneRewardBudget.goldPerHealth(1, fieldlands),
            closeTo((6 * 19.8 * (1 - 50 / 90) - 0.6 * 9.15) / 237.6, 1e-9));
        final boss = fieldlands.boss!;
        expect(ZoneRewardBudget.paidHealth(fieldlands, boss), 120);
        expect(ZoneRewardBudget.expFor(1, fieldlands, boss), closeTo(80, 1e-9));
      });

      test('gear chance is 1% per Fieldlands health, ×1.25 Uncommon', () {
        expect(ZoneRewardBudget.gearChanceFor(1, enemy('x', 13, 1)),
            closeTo(0.13, 1e-9));
        expect(
            ZoneRewardBudget.gearChanceFor(
                1, enemy('x', 10, 1, rarity: Rarity.uncommon)),
            closeTo(0.125, 1e-9));
        // Zone 3's step is 1.5: 15 health is 10 in Fieldlands terms.
        expect(ZoneRewardBudget.gearChanceFor(3, enemy('x', 15, 1)),
            closeTo(0.10, 1e-9));
      });
    });

    test('the budget plans for bosses a zone hasn\'t got yet', () {
      // A zone with no enemies yet still counts its mini-boss and boss, so
      // writing them won't move its budget.
      final empty = _shippedZones().firstWhereOrNull((z) => z.enemies.isEmpty);
      if (empty != null) {
        expect(empty.boss, isNull);
        final shape = RunShape.expected(empty, assumeBosses: true);
        expect(shape.bossRooms, 1);
        expect(shape.miniBossRooms, greaterThan(0));
        expect(RunShape.expected(empty).bossRooms, 0);
      }
      // Verdant Hollow, now built, runs the shape it was budgeted for.
      final hollow = _shippedZones()[1];
      expect(hollow.boss, isNotNull);
      final planned = RunShape.expected(hollow, assumeBosses: true);
      final built = RunShape.expected(hollow);
      expect(built.bossRooms, planned.bossRooms);
      expect(built.miniBossRooms, planned.miniBossRooms);
      expect(planned.miniBossRooms, 0.5);
    });

    test('enemies pay the run budget the completion bonus leaves', () {
      // Fieldlands' 15-AP run: 240 exp and 90 gold, half-ish on clear.
      expect(ZoneRewardBudget.enemyExpPerRun(1, 15), closeTo(120, 0.01));
      expect(ZoneRewardBudget.enemyGoldPerRun(1, 15), closeTo(40, 0.01));
      // Heart of the Abyss' ~125-AP run.
      expect(ZoneRewardBudget.enemyExpPerRun(12, 125), closeTo(9300, 1));
    });
  });
}
