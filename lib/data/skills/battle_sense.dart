import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 passive (vault: Warrior skill tree, Openings): turns Openings on.
// An enemy whose attack hits the Warrior is left Open until its next
// attack; the Warrior's next cast hit on it (not Slash) spends the Opening
// for the counter bonus, +30% → +50% (counterDamage, which gear's Counter
// Damage % adds to). Read by WarriorCombatHooks.
class BattleSense extends BasePassiveSkill {
  static const skillId = 'warrior-2-battle_sense';

  BattleSense({super.id = skillId, required super.data, required super.level});
}
