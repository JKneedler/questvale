import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/skill_progression_service.dart';

CharacterSkill _skill({int level = 1, int ap = 0, int tokens = 0}) =>
    CharacterSkill(
      id: 'cs',
      characterId: 'c',
      skillId: 'mage-1-firebolt',
      level: level,
      masteryAp: ap,
      masteryTokens: tokens,
    );

void main() {
  group('SkillMastery (vault: Skills Overview → Mastery)', () {
    test('needs Lv5 and 150 AP spent casting it', () {
      expect(SkillMastery.of(_skill(level: 5, ap: 149)).isMastered, isFalse);
      expect(SkillMastery.of(_skill(level: 4, ap: 500)).isMastered, isFalse);
      expect(SkillMastery.of(_skill(level: 5, ap: 150)).isMastered, isTrue);
      // A skill left above Lv5 from before the cap still counts.
      expect(SkillMastery.of(_skill(level: 6, ap: 150)).isMastered, isTrue);
    });

    test('progress and AP to go', () {
      final m = SkillMastery.of(_skill(ap: 60));
      expect(m.progress, closeTo(0.4, 1e-9));
      expect(m.apToGo, 90);
      expect(SkillMastery.of(_skill(ap: 400)).progress, 1.0);
      expect(SkillMastery.of(_skill(ap: 400)).apToGo, 0);
    });

    test('token hook: up to 3, only on a Mastered skill', () {
      expect(
          SkillMastery.of(_skill(level: 5, ap: 10, tokens: 2)).activeTokens, 0);
      final mastered = SkillMastery.of(_skill(level: 5, ap: 150, tokens: 5));
      expect(mastered.activeTokens, 3);
      expect(mastered.canTakeToken, isFalse);
      expect(SkillMastery.of(_skill(level: 5, ap: 150, tokens: 2)).canTakeToken,
          isTrue);
    });

    test('token steps run evenly from base to max', () {
      double step(int tokens) =>
          SkillMastery.of(_skill(level: 5, ap: 150, tokens: tokens))
              .tokenStep(0.5, 1.0);
      expect(step(0), closeTo(0.5, 1e-9));
      expect(step(1), closeTo(0.5 + 0.5 / 3, 1e-9));
      expect(step(3), closeTo(1.0, 1e-9));
    });

    test('becameMastered only on the crossing cast', () {
      expect(
          MasteryService.becameMastered(level: 5, apBefore: 148, apAfter: 150),
          isTrue);
      expect(
          MasteryService.becameMastered(level: 5, apBefore: 150, apAfter: 152),
          isFalse);
      expect(
          MasteryService.becameMastered(level: 4, apBefore: 148, apAfter: 150),
          isFalse);
    });
  });

  group('skill level cap', () {
    test('upgrades stop at Lv5', () {
      expect(
          SkillProgressionService.checkUpgrade(
              owned: true, skillPoints: 3, currentLevel: 4),
          isNull);
      expect(
          SkillProgressionService.checkUpgrade(
              owned: true, skillPoints: 3, currentLevel: 5),
          SkillUpgradeBlockReason.maxLevel);
    });
  });
}
