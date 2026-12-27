import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 Mage passive (vault: Mage skill tree): your Ice hits ignore
// Freeze's damage reduction, so "keep it locked and chip it" is a real
// path beside Shatter. No stat; owning it is the switch
// (CombatService.deepColdSkillId).
class DeepCold extends BasePassiveSkill {
  DeepCold({
    super.id = 'mage-3-deep_cold',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description;
}
