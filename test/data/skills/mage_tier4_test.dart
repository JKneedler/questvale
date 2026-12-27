import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/blizzard.dart';
import 'package:questvale/data/skills/convergence.dart';
import 'package:questvale/data/skills/inferno.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/mage_combat_hooks.dart';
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

  group('Tier 4 data', () {
    test('3 actives and 3 passives open at level 60, cap 6', () {
      final tier4 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.mage && s.tier == 4)
          .toList();
      expect(tier4.where((s) => s.type == SkillType.active), hasLength(3));
      expect(tier4.where((s) => s.type == SkillType.passive), hasLength(3));
      expect(SkillProgressionService.requiredLevelForTier(4), 60);
      expect(MageMotes.capForLevel(60), 6);
    });

    test('Convergence needs 2 + 2 and spends every mote', () {
      final convergence = data('mage-4-convergence');
      expect(convergence.isHybrid, isTrue);
      expect(convergence.moteRequirement.fire, 2);
      expect(convergence.moteRequirement.ice, 2);
      final result = MoteService.applyInteraction(
          const MageMotes(characterId: 'c', fireMotes: 3, iceMotes: 3),
          convergence,
          cap: 6);
      expect(result.motesConsumed, 6);
      expect(result.moteGenerated, isFalse);
      expect(
          MoteService.meetsMoteRequirement(convergence,
              const MageMotes(characterId: 'c', fireMotes: 4, iceMotes: 1)),
          isFalse);
    });

    test('Inferno and Blizzard are area skills on the guideline', () {
      for (final id in ['mage-4-inferno', 'mage-4-blizzard']) {
        expect(data(id).targetingType, SkillTargetingType.allEnemies);
        expect(data(id).apCost, inInclusiveRange(3, 4));
        expect(data(id).cooldown, inInclusiveRange(6, 12));
      }
    });
  });

  group('banked-mote passives', () {
    test('Hearthfire: +8% Burn per held Fire mote at Lv5', () {
      expect(MageCombatHooks.hearthfireBonus(6, 0.08), closeTo(0.48, 1e-9));
      expect(MageCombatHooks.hearthfireBonus(0, 0.08), 0);
    });

    test("Winter's Heart: 5% per held Ice mote, inside the 75% cap", () {
      final reduction = MageCombatHooks.wintersHeartReduction(6, 0.05);
      expect(reduction, closeTo(0.30, 1e-9));
      expect(DamageFormula.pooledDamageReduction([reduction, 0.6]), 0.75);
    });

    test('their values reach the stat sheet', () {
      final mage = Character(
        id: 'c',
        name: 'Test',
        characterClass: CharacterClass.mage,
        level: 60,
        gold: 0,
        currentExp: 0,
        currentHealth: 10,
        actionPoints: 0,
        skills: [
          for (final id in [
            'mage-4-hearthfire',
            'mage-4-winters_heart',
            'mage-4-thermal_overload'
          ])
            CharacterSkill(id: id, characterId: 'c', skillId: id, level: 5),
        ],
      );
      final stats = PlayerCombatStats(
        playerLevel: 60,
        characterClass: CharacterClass.mage,
        equipments: const [],
        passiveModifiers: skillService.passiveModifiersFor(mage),
      );
      expect(stats.statModifierStats.hearthfirePerMote, closeTo(0.08, 1e-9));
      expect(stats.statModifierStats.wintersHeartPerMote, closeTo(0.05, 1e-9));
      expect(stats.statModifierStats.reactionDamage, closeTo(0.4, 1e-9));
    });
  });

  group('Masteries', () {
    test('Conflagration adds stacks per Burning enemy, capped 3 → 5', () {
      expect(Inferno.conflagrationStacks(2, 3), 2);
      expect(Inferno.conflagrationStacks(6, 3), 3);
      expect(skill<Inferno>('mage-4-inferno', _mastered).bonusStackCap, 3);
      expect(skill<Inferno>('mage-4-inferno', _maxTokens).bonusStackCap, 5);
    });

    test('Whiteout hits 4 → 6 times, every 3h, never gear-scaled', () {
      expect(skill<Blizzard>('mage-4-blizzard', _mastered).whiteoutHits, 4);
      expect(skill<Blizzard>('mage-4-blizzard', _maxTokens).whiteoutHits, 6);
      expect(StatusEffectService.tickIntervalFor(StatusEffectType.whiteout),
          const Duration(hours: 3));
      expect(StatusEffectType.whiteout.ticks, isTrue);
      expect(StatusEffectType.whiteout.isField, isTrue);
      expect(StatusEffectType.whiteout.durationGearApplies, isFalse);
      expect(StatusEffectType.whiteout.index, 11);
    });

    test('Blizzard: +100% against Slowed or Frozen at Lv5', () {
      expect(skill<Blizzard>('mage-4-blizzard').controlledBonus,
          closeTo(1.0, 1e-9));
    });

    test('Collapse splashes 30% → 60%', () {
      expect(skill<Convergence>('mage-4-convergence', _mastered).splashShare,
          closeTo(0.3, 1e-9));
      expect(skill<Convergence>('mage-4-convergence', _maxTokens).splashShare,
          closeTo(0.6, 1e-9));
    });
  });
}
