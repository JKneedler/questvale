import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/combust.dart';
import 'package:questvale/data/skills/frostfire_brand.dart';
import 'package:questvale/data/skills/permafrost.dart';
import 'package:questvale/data/skills/scorch.dart';
import 'package:questvale/data/skills/shatter.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/mote_service.dart';
import 'package:questvale/services/skill_progression_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/status_effect_service.dart';

const _mastered = SkillMastery(level: 5, apSpent: 150);
const _maxTokens = SkillMastery(level: 5, apSpent: 150, tokens: 3);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GameData gameData;
  late SkillService skillService;
  setUpAll(() async {
    gameData = await GameData.load();
    skillService = SkillService(gameData: gameData);
  });

  SkillData data(String id) => gameData.getSkillDataById(id);
  T skill<T>(String id, [SkillMastery mastery = SkillMastery.none]) =>
      skillService.getSkillById(id, level: 5, mastery: mastery) as T;

  group('Tier 3 data', () {
    test('eight skills open at level 40, actives with Masteries', () {
      final tier3 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.mage && s.tier == 3)
          .toList();
      expect(tier3, hasLength(8));
      expect(SkillProgressionService.requiredLevelForTier(3), 40);
      for (final s in tier3.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
      }
    });

    test('hard gates: Combust needs 2 Fire, Permafrost needs 2 Ice', () {
      expect(data('mage-3-combust').moteRequirement.fire, 2);
      expect(data('mage-3-permafrost').moteRequirement.ice, 2);
      expect(
          MoteService.meetsMoteRequirement(data('mage-3-combust'),
              const MageMotes(characterId: 'c', fireMotes: 1)),
          isFalse);
      expect(
          MoteService.meetsMoteRequirement(data('mage-3-combust'),
              const MageMotes(characterId: 'c', fireMotes: 2)),
          isTrue);
    });

    test('Frostfire Brand is a hybrid that touches no motes', () {
      final brand = data('mage-3-frostfire_brand');
      expect(brand.isHybrid, isTrue);
      expect(brand.moteInteraction, MoteInteractionType.none);
      expect(brand.moteRequirement.isNone, isTrue);
    });
  });

  group('Scorch', () {
    test('Fire Weakness 40 points at Lv5; Scorching Ray grows it ×1.5', () {
      expect(skill<Scorch>('mage-3-scorch').weaknessAmount, closeTo(0.4, 1e-9));
      expect(skill<Scorch>('mage-3-scorch', _mastered).weaknessAmount,
          closeTo(0.4, 1e-9));
      expect(skill<Scorch>('mage-3-scorch', _maxTokens).weaknessAmount,
          closeTo(0.6, 1e-9));
    });

    test('Weakness lets Burn through Fire immunity', () {
      final resist =
          StatusEffectService.effectiveResist(1.0, 0.4, isPlayer: false);
      expect(StatusEffectService.blocksDot(1.0), isTrue);
      expect(StatusEffectService.blocksDot(resist), isFalse);
    });
  });

  group('Combust', () {
    test('a Burn left to run: ticks left rounded up × stacks × tick', () {
      const tick = Duration(minutes: 30);
      expect(
          StatusEffectService.burnRemainingDamage(
              4, 3, (tick * 4).inMilliseconds),
          48);
      expect(
          StatusEffectService.burnRemainingDamage(
              4, 3, (tick * 3).inMilliseconds + 1),
          48);
      expect(StatusEffectService.burnRemainingDamage(4, 3, 0), 0);
    });

    test('+40% per mote at Lv5', () {
      final combust = skill<Combust>('mage-3-combust');
      expect(combust.bonusPerMote, closeTo(0.4, 1e-9));
      expect(Combust.detonation(100, 3, 0.4), closeTo(220, 1e-9));
    });

    test('Afterburn keeps a quarter of the stacks, at least 1', () {
      expect(StatusEffectService.keptStacks(10, 0), 0);
      expect(StatusEffectService.keptStacks(10, 0.25), 3);
      expect(StatusEffectService.keptStacks(2, 0.25), 1);
      expect(StatusEffectService.keptStacks(10, 0.5), 5);
    });
  });

  group('Shatter', () {
    test('+300% on a Frozen target at Lv5', () {
      expect(skill<Shatter>('mage-3-shatter').shatterBonus, closeTo(3.0, 1e-9));
    });

    test('Glacial Patience: +10% per hour, capped 8h → 12h', () {
      expect(Shatter.patienceBonus(const Duration(hours: 5), 8),
          closeTo(0.5, 1e-9));
      expect(Shatter.patienceBonus(const Duration(hours: 11), 8),
          closeTo(0.8, 1e-9));
      expect(skill<Shatter>('mage-3-shatter', _maxTokens).patienceHourCap, 12);
    });
  });

  group('Permafrost', () {
    test('2.5h per mote at Lv5; Endless Winter tokens ×1.5', () {
      expect(skill<Permafrost>('mage-3-permafrost').hoursPerMote,
          closeTo(2.5, 1e-9));
      expect(Permafrost.extension(3, 2.5), const Duration(minutes: 450));
      expect(skill<Permafrost>('mage-3-permafrost', _maxTokens).hoursPerMote,
          closeTo(3.75, 1e-9));
    });

    test('an extended Freeze still stops at 12h in total', () {
      final first = DateTime(2026, 12, 27, 0);
      final now = first.add(const Duration(hours: 10));
      expect(
          StatusEffectService.freezeRemainingMs(
              firstAppliedAt: first,
              now: now,
              currentRemainingMs: const Duration(hours: 1).inMilliseconds,
              addMs: const Duration(hours: 5).inMilliseconds),
          const Duration(hours: 2).inMilliseconds);
    });
  });

  group('Frostfire Brand', () {
    test('one charge each; Twin Brand gives two', () {
      expect(skill<FrostfireBrand>('mage-3-frostfire_brand').charges, 1);
      expect(skill<FrostfireBrand>('mage-3-frostfire_brand', _mastered).charges,
          2);
      expect(
          StatusEffectService.rechargedCharges(StatusEffectType.burn,
              existing: 0, applied: 2),
          2);
    });
  });

  group('Cadence', () {
    int next(MoteElement? last, int stacks, MoteElement cast) =>
        CombatService.nextCadenceStacks(
            lastElement: last, stacks: stacks, cast: cast);

    test('alternating stacks to 3; repeating resets', () {
      expect(next(null, 0, MoteElement.fire), 0);
      expect(next(MoteElement.fire, 0, MoteElement.ice), 1);
      expect(next(MoteElement.ice, 1, MoteElement.fire), 2);
      expect(next(MoteElement.fire, 2, MoteElement.ice), 3);
      expect(next(MoteElement.ice, 3, MoteElement.fire), 3);
      expect(next(MoteElement.fire, 3, MoteElement.fire), 0);
    });

    test('hybrids and element-less casts leave it alone', () {
      expect(data('mage-2-frostfire_spark').castElement, isNull);
      expect(data('mage-1-arcane_bolt').castElement, isNull);
      expect(data('mage-1-frost_armor').castElement, isNull);
      expect(data('mage-3-combust').castElement, MoteElement.fire);
      expect(data('mage-1-frost_shard').castElement, MoteElement.ice);
    });

    test('Cadence is a self-buff that duration gear skips', () {
      expect(StatusEffectType.cadence.isSelfBuff, isTrue);
      expect(StatusEffectType.cadence.index, 10);
    });
  });
}
