import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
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
      // the boss (4 rooms' worth), and the 4 between are a chest, Shrine or
      // Campfire 25% of the time: (1 + 4 × 0.75 + 4) × 2.5 = 20 AP.
      final fieldlands = _shippedZones().first;
      expect(ZoneRewardBudget.expectedApPerRun(fieldlands), closeTo(20, 1e-9));
      expect(fieldlands.completionExp, 160);
      expect(fieldlands.completionMinGold, 53);
      expect(fieldlands.completionMaxGold, 80);
      // Two floors add a mini-boss room (2 rooms' worth) at the first
      // floor's end.
      final twoFloors = fieldlands.copyWith(minFloors: 2, maxFloors: 2);
      expect(ZoneRewardBudget.expectedApPerRun(twoFloors),
          closeTo((1 + 9 * 0.75 + 2 + 4) * 2.5, 1e-9));
    });

    test('the budget plans for bosses a zone hasn\'t got yet', () {
      // Verdant Hollow has no enemies yet; its budget still counts its
      // mini-boss and boss, so writing them won't move it.
      final hollow = _shippedZones()[1];
      expect(hollow.boss, isNull);
      final shape = RunShape.expected(hollow, assumeBosses: true);
      expect(shape.bossRooms, 1);
      expect(shape.miniBossRooms, 0.5);
      expect(RunShape.expected(hollow).bossRooms, 0);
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
