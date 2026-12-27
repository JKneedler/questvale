import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive (vault: Warrior skill tree): the counter bonus is +1%
// higher per 2 Rage held, up to +30% → +50% at a full bar (coldFury;
// WarriorCombatHooks.castHitMultiplier).
class ColdFury extends BasePassiveSkill {
  static const skillId = 'warrior-4-cold_fury';

  ColdFury({super.id = skillId, required super.data, required super.level});
}
