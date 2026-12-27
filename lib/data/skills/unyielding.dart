import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 passive (vault: Warrior skill tree): once per quest, a hit (or
// DoT tick) that would kill the Warrior leaves them at 1 HP and heals 5% →
// 20% of max HP (unyieldingHeal; WarriorCombatHooks.saveFromDeath).
class Unyielding extends BasePassiveSkill {
  static const skillId = 'warrior-2-unyielding';

  Unyielding({super.id = skillId, required super.data, required super.level});
}
