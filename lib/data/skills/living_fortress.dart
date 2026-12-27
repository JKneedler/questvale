import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 passive (vault: Warrior skill tree): the Shield cap rises from
// 100% to 150% of max HP (shieldCapBonus; PlayerCombatStats.shieldCap).
class LivingFortress extends BasePassiveSkill {
  static const skillId = 'warrior-5-living_fortress';

  LivingFortress(
      {super.id = skillId, required super.data, required super.level});
}
