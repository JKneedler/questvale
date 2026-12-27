import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/frostfire_spark.dart';
import 'package:questvale/data/skills/ice_spike.dart';
import 'package:questvale/data/skills/kindle.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/mote_service.dart';
import 'package:questvale/services/skill_progression_service.dart';
import 'package:questvale/services/skill_service.dart';

Character _mage(int level, List<String> skillIds) => Character(
      id: 'c',
      name: 'Test',
      characterClass: CharacterClass.mage,
      level: level,
      gold: 0,
      currentExp: 0,
      currentHealth: 10,
      actionPoints: 0,
      skills: [
        for (final id in skillIds)
          CharacterSkill(id: id, characterId: 'c', skillId: id, level: 5),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GameData gameData;
  late SkillService skillService;
  SkillData data(String id) => gameData.getSkillDataById(id);

  setUpAll(() async {
    gameData = await GameData.load();
    skillService = SkillService(gameData: gameData);
  });

  group('Tier 2 data (vault: Mage skill tree)', () {
    test('every Tier 2 skill opens at level 20', () {
      final tier2 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.mage && s.tier == 2)
          .toList();
      expect(tier2.map((s) => s.id).toSet(), {
        'mage-2-frostfire_spark',
        'mage-2-flame_surge',
        'mage-2-kindle',
        'mage-2-ice_spike',
        'mage-2-chilling_wave',
        'mage-2-thermal_shock',
        'mage-2-blazing_spirit',
        'mage-2-crystal_skin',
      });
      expect(SkillProgressionService.requiredLevelForTier(2), 20);
    });

    test('Frostfire Spark needs 1 + 1, spends one of each, generates none', () {
      final spark = data('mage-2-frostfire_spark');
      expect(spark.isHybrid, isTrue);
      expect(spark.moteRequirement.fire, 1);
      expect(spark.moteRequirement.ice, 1);
      expect(
          MoteService.meetsMoteRequirement(
              spark, const MageMotes(characterId: 'c', fireMotes: 2)),
          isFalse);
      final result = MoteService.applyInteraction(
          const MageMotes(characterId: 'c', fireMotes: 2, iceMotes: 1), spark,
          cap: 4);
      expect(result.fireConsumed, 1);
      expect(result.iceConsumed, 1);
      expect(result.moteGenerated, isFalse);
    });

    test('the area skills hit every enemy and generate 1 mote', () {
      for (final id in ['mage-2-flame_surge', 'mage-2-chilling_wave']) {
        final skill = data(id);
        expect(skill.targetingType, SkillTargetingType.allEnemies, reason: id);
        expect(skill.moteInteraction, MoteInteractionType.generate, reason: id);
      }
      expect(data('mage-2-flame_surge').moteElement, MoteElement.fire);
      expect(data('mage-2-chilling_wave').moteElement, MoteElement.ice);
    });

    test('AP and cooldowns follow the role guideline', () {
      // Spender/setup 2–3 AP, 3–6h; area 3–4 AP, 6–12h.
      for (final id in [
        'mage-2-frostfire_spark',
        'mage-2-kindle',
        'mage-2-ice_spike'
      ]) {
        expect(data(id).apCost, inInclusiveRange(2, 3), reason: id);
        expect(data(id).cooldown, inInclusiveRange(3, 6), reason: id);
      }
      for (final id in ['mage-2-flame_surge', 'mage-2-chilling_wave']) {
        expect(data(id).apCost, inInclusiveRange(3, 4), reason: id);
        expect(data(id).cooldown, inInclusiveRange(6, 12), reason: id);
      }
    });
  });

  group('Kindle', () {
    test('2 Burn stacks per Fire mote spent', () {
      expect(Kindle.stacksFor(1), 2);
      expect(Kindle.stacksFor(3), 6);
      expect(Kindle.stacksFor(0), 0);
    });

    test('each stack burns for 5% → 10% of attack power', () {
      final lv1 = skillService.getSkillById('mage-2-kindle') as Kindle;
      final lv5 =
          skillService.getSkillById('mage-2-kindle', level: 5) as Kindle;
      expect(lv1.percentPerStack, closeTo(0.05, 1e-9));
      expect(lv5.percentPerStack, closeTo(0.10, 1e-9));
      expect(lv1.description, contains('5% of attack power'));
    });
  });

  group('Ice Spike', () {
    test('Freezes for 3h at Lv1 and 5h at Lv5', () {
      final lv1 = skillService.getSkillById('mage-2-ice_spike') as IceSpike;
      final lv5 =
          skillService.getSkillById('mage-2-ice_spike', level: 5) as IceSpike;
      expect(lv1.freezeDuration, const Duration(hours: 3));
      expect(lv5.freezeDuration, const Duration(hours: 5));
      expect(lv1.description, contains('Frozen for 3h'));
      expect(lv1.description, isNot(contains('Nh')));
    });
  });

  group('Frostfire Spark', () {
    test('hits as a Fire part and an Ice part of equal size', () {
      final spark =
          skillService.getSkillById('mage-2-frostfire_spark') as FrostfireSpark;
      final parts = spark.hybridParts();
      expect(parts.map((p) => p.damageType),
          [SkillDamageType.fire, SkillDamageType.ice]);
      expect(parts[0].damageMultiplier, parts[1].damageMultiplier);
    });
  });

  group('Blazing Spirit and Crystal Skin', () {
    PlayerCombatStats statsFor(Character mage) => PlayerCombatStats(
          playerLevel: mage.level,
          characterClass: CharacterClass.mage,
          equipments: const [],
          passiveModifiers: skillService.passiveModifiersFor(mage),
        );

    test('passive values reach the stat sheet (Lv5)', () {
      final stats =
          statsFor(_mage(20, ['mage-2-blazing_spirit', 'mage-2-crystal_skin']));
      expect(
          stats.statModifierStats.burningEnemyFireDamage, closeTo(0.08, 1e-9));
      expect(stats.statModifierStats.controlledDamageReduction,
          closeTo(0.20, 1e-9));
    });

    test('Blazing Spirit counts Burning enemies up to 3', () {
      expect(CombatService.blazingSpiritBonus(0.08, 0), 0);
      expect(CombatService.blazingSpiritBonus(0.08, 2), closeTo(0.16, 1e-9));
      expect(CombatService.blazingSpiritBonus(0.08, 5), closeTo(0.24, 1e-9));
    });

    test('Crystal Skin pools with other reduction under the 75% cap', () {
      expect(
          DamageFormula.pooledDamageReduction([0.2, 0.1]), closeTo(0.3, 1e-9));
    });

    test('the passive-only lines never roll on gear', () {
      for (final slot in EquipmentSlot.values) {
        for (final cls in CharacterClass.values) {
          final pool = StatModifierType.availableStatModifierTypes(slot, cls);
          expect(
              pool, isNot(contains(StatModifierType.burningEnemyFireDamage)));
          expect(pool,
              isNot(contains(StatModifierType.controlledDamageReduction)));
        }
      }
    });
  });
}
