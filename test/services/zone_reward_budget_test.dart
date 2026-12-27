import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/services/zone_reward_budget.dart';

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

    test('every zone\'s completion bonus scales with its budget', () {
      // Each zone's completion bonus is Fieldlands' scaled by the zone
      // step, keeping the same share of the run's budget; enemy rewards
      // make up the rest (C8).
      final zones = jsonDecode(File('data/quest_zones.json').readAsStringSync())
          as List<dynamic>;
      expect(zones.length, 12);
      final base = zones.first as Map<String, dynamic>;
      for (var i = 0; i < zones.length; i++) {
        final zone = zones[i] as Map<String, dynamic>;
        final m = ZoneRewardBudget.zoneMultiplier(i + 1);
        for (final key in [
          'completionExp',
          'completionMinGold',
          'completionMaxGold'
        ]) {
          expect(zone[key], closeTo((base[key] as int) * m, 1),
              reason: '${zone['id']} $key');
        }
        // The completion bonus never exceeds the run's whole budget.
        expect(
            zone['completionExp'], lessThan(ZoneRewardBudget.expPerRun(i + 1)));
        expect(zone['completionMaxGold'],
            lessThan(ZoneRewardBudget.goldPerRun(i + 1)));
      }
    });
  });
}
