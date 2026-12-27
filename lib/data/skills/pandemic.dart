import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 passive (vault: Rogue skill tree): the Rogue's Poison stacks up
// to 13 → 15 instead of 10 (PlayerCombatStats.poisonStackCap).
class Pandemic extends BasePassiveSkill {
  static const skillId = 'rogue-5-pandemic';

  Pandemic({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description.replaceAll('x ',
      '${10 + data.statModifierEffects.first.valueAtLevel(level).round()} ');
}
