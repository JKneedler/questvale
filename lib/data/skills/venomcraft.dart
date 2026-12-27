import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 passive (vault: Rogue skill tree): the Rogue's Poison lasts +2h
// → +4h, and each stack weakens enemy attacks by 1% more (folded into
// PlayerCombatStats.venomPotency).
class Venomcraft extends BasePassiveSkill {
  static const skillId = 'rogue-2-venomcraft';

  Venomcraft({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description.replaceAll('x hours',
      '${data.statModifierEffects.first.valueAtLevel(level).round()} hours');
}
