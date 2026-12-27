import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 passive (vault: Warrior skill tree): each Opening spent gives
// +4% → +8% damage for 12h, stacking to 5; a new stack refreshes the timer
// (momentumPerStack; WarriorCombatHooks).
class Momentum extends BasePassiveSkill {
  static const skillId = 'warrior-3-momentum';

  Momentum({super.id = skillId, required super.data, required super.level});
}
