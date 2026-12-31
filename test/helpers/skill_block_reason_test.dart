import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/helpers/skill_block_reason.dart';

SkillData _skill({
  MoteRequirement requires = MoteRequirement.none,
  RageCost rage = RageCost.none,
  ShadowCost shadow = ShadowCost.none,
  SkillGate gate = SkillGate.none,
}) =>
    SkillData(
      id: 'test-skill',
      characterClass: CharacterClass.mage,
      tier: 1,
      name: 'Test Skill',
      description: '',
      iconPath: '',
      type: SkillType.active,
      buttonColor: SkillButtonColor.pyromancer,
      declaredMoteRequirement: requires,
      rageCost: rage,
      shadowCost: shadow,
      gate: gate,
    );

void main() {
  test('nothing in the way: null', () {
    expect(
        skillBlockReason(skill: _skill(), apCost: 2, actionPoints: 5), isNull);
  });

  test('AP, then cooldown first of all', () {
    expect(skillBlockReason(skill: _skill(), apCost: 3, actionPoints: 1),
        'Needs 3 AP · you have 1');
    expect(
        skillBlockReason(
            skill: _skill(),
            apCost: 3,
            actionPoints: 1,
            cooldownLeft: const Duration(hours: 2, minutes: 14)),
        startsWith('Ready in'));
  });

  test('motes name the element and the count', () {
    expect(
        skillBlockReason(
            skill: _skill(requires: const MoteRequirement(fire: 2)),
            apCost: 0,
            actionPoints: 0,
            motes: const MageMotes(characterId: 'c', fireMotes: 1)),
        'Needs 2 Fire motes · you have 1');
    expect(
        skillBlockReason(
            skill: _skill(requires: const MoteRequirement(ice: 1)),
            apCost: 0,
            actionPoints: 0,
            motes: const MageMotes(characterId: 'c')),
        'Needs 1 Ice mote · you have 0');
  });

  test('Rage and Shadow', () {
    expect(
        skillBlockReason(
            skill: _skill(rage: const RageCost(amount: 30)),
            apCost: 0,
            actionPoints: 0,
            rage: 12),
        'Needs 30 Rage · you have 12');
    expect(
        skillBlockReason(
            skill: _skill(shadow: const ShadowCost(minimum: 40)),
            apCost: 0,
            actionPoints: 0,
            shadow: 22),
        'Needs 40 Shadow · you have 22');
    expect(
        skillBlockReason(
            skill: _skill(shadow: const ShadowCost(minimum: 100)),
            apCost: 0,
            actionPoints: 0,
            shadow: 99),
        'Needs a full Shadow bar');
  });

  test('a gate says what it needs', () {
    expect(
        skillBlockReason(
            skill: _skill(gate: SkillGate.openTarget),
            apCost: 0,
            actionPoints: 0,
            gateMet: false),
        'Needs an Open target');
  });
}
