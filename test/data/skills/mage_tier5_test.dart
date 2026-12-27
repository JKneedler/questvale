import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/absolute_zero.dart';
import 'package:questvale/data/skills/eternal_flame.dart';
import 'package:questvale/data/skills/frostfire_ascendance.dart';
import 'package:questvale/data/skills/pyroclasm.dart';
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

  Character mage(List<CharacterSkill> skills) => Character(
        id: 'c',
        name: 'Test',
        characterClass: CharacterClass.mage,
        level: 80,
        gold: 0,
        currentExp: 0,
        currentHealth: 10,
        actionPoints: 0,
        skills: skills,
      );

  CharacterSkill owned(String id,
          {int level = 5, int ap = 0, int tokens = 0}) =>
      CharacterSkill(
          id: id,
          characterId: 'c',
          skillId: id,
          level: level,
          masteryAp: ap,
          masteryTokens: tokens);

  group('Tier 5 data', () {
    test('3 actives and 3 passives open at level 80, cap 7', () {
      final tier5 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.mage && s.tier == 5)
          .toList();
      expect(tier5.where((s) => s.type == SkillType.active), hasLength(3));
      expect(tier5.where((s) => s.type == SkillType.passive), hasLength(3));
      expect(SkillProgressionService.requiredLevelForTier(5), 80);
      expect(MageMotes.capForLevel(80), 7);
    });

    test('capstones are on the guideline: 4–5 AP, 24h cooldown', () {
      for (final id in [
        'mage-5-pyroclasm',
        'mage-5-absolute_zero',
        'mage-5-frostfire_ascendance'
      ]) {
        expect(data(id).apCost, inInclusiveRange(4, 5));
        expect(data(id).cooldown, 24);
        expect(data(id).masteryName, isNotNull);
      }
      expect(data('mage-5-pyroclasm').targetingType,
          SkillTargetingType.allEnemies);
      expect(data('mage-5-absolute_zero').targetingType,
          SkillTargetingType.allEnemies);
      expect(data('mage-5-frostfire_ascendance').targetingType,
          SkillTargetingType.self);
    });

    test('Pyroclasm and Absolute Zero hard-gate on 3 of their element', () {
      const two = MageMotes(characterId: 'c', fireMotes: 2, iceMotes: 2);
      const three = MageMotes(characterId: 'c', fireMotes: 3, iceMotes: 3);
      for (final id in ['mage-5-pyroclasm', 'mage-5-absolute_zero']) {
        expect(MoteService.meetsMoteRequirement(data(id), two), isFalse);
        expect(MoteService.meetsMoteRequirement(data(id), three), isTrue);
      }
      final pyro = MoteService.applyInteraction(
          const MageMotes(characterId: 'c', fireMotes: 4, iceMotes: 2),
          data('mage-5-pyroclasm'),
          cap: 7);
      expect(pyro.motesConsumed, 4);
      expect(pyro.motes!.iceMotes, 2);
    });

    test('Ascendance spends one of each and generates nothing', () {
      final result = MoteService.applyInteraction(
          const MageMotes(characterId: 'c', fireMotes: 2, iceMotes: 3),
          data('mage-5-frostfire_ascendance'),
          cap: 7);
      expect(result.motes!.fireMotes, 1);
      expect(result.motes!.iceMotes, 2);
      expect(result.moteGenerated, isFalse);
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.ascendance.index, 12);
      expect(StatusEffectType.ascendance.isSelfBuff, isTrue);
      expect(CombatMarkerType.absoluteZero.index, 6);
      expect(CombatMarkerType.rimeEternal.index, 7);
    });
  });

  group('Pyroclasm', () {
    test('detonation: +x% per mote, Hearthfire adds per mote spent', () {
      expect(Pyroclasm.detonation(100, 4, 0.5), closeTo(300, 1e-9));
      expect(Pyroclasm.detonation(100, 4, 0.5, hearthfirePerMote: 0.08),
          closeTo(332, 1e-9));
      expect(skill<Pyroclasm>('mage-5-pyroclasm').bonusPerMote,
          closeTo(0.5, 1e-9));
    });

    test('Cataclysm passes on 25% → 50%', () {
      expect(
          skill<Pyroclasm>('mage-5-pyroclasm', _mastered).cataclysmShare, 0.25);
      expect(
          skill<Pyroclasm>('mage-5-pyroclasm', _maxTokens).cataclysmShare, 0.5);
    });
  });

  group('Absolute Zero', () {
    test('Freeze hours per mote spent: 2h each at Lv5', () {
      final az = skill<AbsoluteZero>('mage-5-absolute_zero');
      expect(az.hoursPerMote, closeTo(2.0, 1e-9));
      expect(
          AbsoluteZero.freezeFor(3, az.hoursPerMote), const Duration(hours: 6));
      // The shared 12h total cap still trims it.
      expect(
          StatusEffectService.freezeRemainingMs(
              firstAppliedAt: DateTime(2026),
              now: DateTime(2026),
              currentRemainingMs: 0,
              addMs: AbsoluteZero.freezeFor(7, az.hoursPerMote).inMilliseconds),
          const Duration(hours: 12).inMilliseconds);
    });

    test('the thaw shatter scales with hours Frozen', () {
      expect(
          StatusEffectService.absoluteZeroShatter(
              40, const Duration(hours: 6, minutes: 30)),
          closeTo(260, 1e-9));
      expect(StatusEffectService.absoluteZeroShatter(40, Duration.zero), 0);
      expect(
          StatusEffectService.absoluteZeroShatter(0, const Duration(hours: 3)),
          0);
    });

    test('Sundering Cold tokens raise the shatter ×1 → ×1.5', () {
      expect(skill<AbsoluteZero>('mage-5-absolute_zero').sunderingScale, 1);
      expect(
          skill<AbsoluteZero>('mage-5-absolute_zero', _maxTokens)
              .sunderingScale,
          1.5);
    });

    test('Rime Eternal leaves an 8h Slow', () {
      expect(StatusEffectService.rimeSlowDuration, const Duration(hours: 8));
    });
  });

  group('Frostfire Ascendance', () {
    test('Fire hits gain Ice and Ice hits gain Fire; nothing else does', () {
      expect(CombatService.ascendedType(SkillDamageType.fire),
          SkillDamageType.ice);
      expect(CombatService.ascendedType(SkillDamageType.ice),
          SkillDamageType.fire);
      expect(CombatService.ascendedType(SkillDamageType.physical), isNull);
    });

    test('lasts 12h; the added part is 75% at Lv5', () {
      expect(FrostfireAscendance.duration, const Duration(hours: 12));
      expect(
          skill<FrostfireAscendance>('mage-5-frostfire_ascendance').partShare,
          closeTo(0.75, 1e-9));
    });

    test('Undying Ascendance: 30 min a reaction, capped 6h → 9h', () {
      expect(CombatService.undyingCapFor(mage([])), Duration.zero);
      expect(
          CombatService.undyingCapFor(
              mage([owned(CombatService.ascendanceSkillId, ap: 100)])),
          Duration.zero);
      expect(
          CombatService.undyingCapFor(
              mage([owned(CombatService.ascendanceSkillId, ap: 150)])),
          const Duration(hours: 6));
      expect(
          CombatService.undyingCapFor(mage(
              [owned(CombatService.ascendanceSkillId, ap: 150, tokens: 3)])),
          const Duration(hours: 9));

      const cap = Duration(hours: 6);
      expect(
          CombatService.undyingExtension(0, cap), const Duration(minutes: 30));
      expect(
          CombatService.undyingExtension(
              const Duration(hours: 5, minutes: 50).inMilliseconds, cap),
          const Duration(minutes: 10));
      expect(CombatService.undyingExtension(cap.inMilliseconds, cap),
          Duration.zero);
    });
  });

  group('Tier 5 passives', () {
    test('Eternal Flame raises the Burn cap to 15', () {
      final stats = PlayerCombatStats(
        playerLevel: 80,
        characterClass: CharacterClass.mage,
        equipments: const [],
        passiveModifiers: skillService
            .passiveModifiersFor(mage([owned('mage-5-eternal_flame')])),
      );
      expect(stats.burnStackCap, 15);
      final none = PlayerCombatStats(
        playerLevel: 80,
        characterClass: CharacterClass.mage,
        equipments: const [],
      );
      expect(none.burnStackCap, 10);
      expect(
          skillService
              .getPassiveSkillById('mage-5-eternal_flame', level: 1)
              .description,
          contains('15'));
      expect(
          EternalFlame(data: data('mage-5-eternal_flame'), level: 1)
              .bonusStacks,
          5);
    });

    test('Perfect Balance: only with equal Fire and Ice, at least 1 each', () {
      expect(CombatService.perfectBalanceBonus(2, 2, 0.2), 0.2);
      expect(CombatService.perfectBalanceBonus(0, 0, 0.2), 0);
      expect(CombatService.perfectBalanceBonus(3, 2, 0.2), 0);
      final stats = PlayerCombatStats(
        playerLevel: 80,
        characterClass: CharacterClass.mage,
        equipments: const [],
        passiveModifiers: skillService
            .passiveModifiersFor(mage([owned('mage-5-perfect_balance')])),
      );
      expect(stats.statModifierStats.perfectBalanceDamage, closeTo(0.2, 1e-9));
    });

    test('Rime Eternal has no stat line', () {
      expect(
          skillService
              .passiveModifiersFor(mage([owned('mage-5-rime_eternal')])),
          isEmpty);
      expect(AbsoluteZero.rimeEternalSkillId, 'mage-5-rime_eternal');
    });
  });
}
