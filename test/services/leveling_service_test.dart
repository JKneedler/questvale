import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/services/leveling_service.dart';

void main() {
  group('LevelingService.expForLevel', () {
    test('matches the vault\'s anchor values', () {
      const anchors = {
        1: 100,
        2: 200,
        3: 300,
        4: 520,
        9: 670,
        10: 860,
        20: 1500,
        40: 3600,
        60: 7420,
        80: 14180,
        100: 25820,
        119: 36920,
      };
      anchors.forEach((level, exp) {
        expect(LevelingService.expForLevel(level), exp, reason: 'level $level');
      });
    });

    test('is always a positive multiple of 10 and never falls', () {
      var previous = 0;
      for (var level = 1; level < LevelingService.maxLevel; level++) {
        final exp = LevelingService.expForLevel(level);
        expect(exp % 10, 0);
        expect(exp, greaterThanOrEqualTo(previous));
        previous = exp;
      }
    });

    test('zone for a level is floor(L / 10) + 1, capped at 12', () {
      expect(LevelingService.zoneForLevel(1), 1);
      expect(LevelingService.zoneForLevel(9), 1);
      expect(LevelingService.zoneForLevel(10), 2);
      expect(LevelingService.zoneForLevel(119), 12);
      expect(LevelingService.zoneForLevel(120), 12);
    });
  });

  group('LevelingService.applyExp', () {
    test('a gain under the threshold just accumulates, no level-up', () {
      final result = LevelingService.applyExp(
        level: 5,
        currentExp: 200,
        expGained: 50,
      );
      expect(result.level, 5);
      expect(result.currentExp, 250);
      expect(result.skillPointsGained, 0);
      expect(result.leveledUp, isFalse);
    });

    test('a gain landing exactly on the threshold levels up with 0 leftover',
        () {
      final result = LevelingService.applyExp(
        level: 5,
        currentExp: 450,
        expGained: 100,
      );
      expect(result.level, 6);
      expect(result.currentExp, 0);
      expect(result.skillPointsGained, 1);
    });

    test('a gain crossing the threshold levels up and carries the remainder',
        () {
      final result = LevelingService.applyExp(
        level: 5,
        currentExp: 530,
        expGained: 50,
      );
      // 530 + 50 = 580, threshold for level 5 is 550 -> level 6 with 30 left
      expect(result.level, 6);
      expect(result.currentExp, 30);
      expect(result.skillPointsGained, 1);
    });

    test('a large gain can cross multiple level thresholds in one call', () {
      final result = LevelingService.applyExp(
        level: 1,
        currentExp: 0,
        expGained: 350,
      );
      // Lv1->2 costs 100 (250 left), Lv2->3 costs 200 (50 left), Lv3->4 costs
      // 300 (not enough) -> lands at level 3 with 50 exp and 2 points.
      expect(result.level, 3);
      expect(result.currentExp, 50);
      expect(result.skillPointsGained, 2);
    });

    test('zero exp gained changes nothing', () {
      final result = LevelingService.applyExp(
        level: 7,
        currentExp: 300,
        expGained: 0,
      );
      expect(result.level, 7);
      expect(result.currentExp, 300);
      expect(result.skillPointsGained, 0);
    });

    test('grants exactly 1 skill point per level gained', () {
      final result = LevelingService.applyExp(
        level: 1,
        currentExp: 0,
        expGained: 100,
      );
      expect(result.skillPointsGained, 1);
    });

    test('stops at the level cap and clamps exp there', () {
      final result = LevelingService.applyExp(
        level: 119,
        currentExp: 0,
        expGained: 1000000,
      );
      expect(result.level, LevelingService.maxLevel);
      expect(result.skillPointsGained, 1);
      expect(result.currentExp,
          LevelingService.expForLevel(LevelingService.maxLevel));
    });

    test('gains at the cap add no levels', () {
      final result = LevelingService.applyExp(
        level: LevelingService.maxLevel,
        currentExp: 0,
        expGained: 1000000,
      );
      expect(result.level, LevelingService.maxLevel);
      expect(result.skillPointsGained, 0);
    });
  });
}
