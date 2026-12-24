import 'package:questvale/data/skills/base_passive_skill.dart';

// "Increase effect from consumed motes" (vault: Mage skill tree). Its
// skills.json effect component carries statModifierType motePotency, so
// BasePassiveSkill.statModifiers feeds it into the same
// additionalMotePotencyPercentage that gear's Mote Potency modifier sums
// into, and Ember Burst / Hoarfrost Burst scale their payoff by it
// (BaseActiveSkill.motePotencyMultiplier).
class MotePotency extends BasePassiveSkill {
  MotePotency({
    super.id = 'mage-1-mote_potency',
    required super.data,
    required super.level,
  });
}
