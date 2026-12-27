import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive (vault: Warrior skill tree): retaliation deals +1% per 2
// Rage held, up to +30% → +50% at a full bar (smolderingWrath;
// WarriorCombatHooks.strikeBack).
class SmolderingWrath extends BasePassiveSkill {
  static const skillId = 'warrior-4-smoldering_wrath';

  SmolderingWrath(
      {super.id = skillId, required super.data, required super.level});
}
