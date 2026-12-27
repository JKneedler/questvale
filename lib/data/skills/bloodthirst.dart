import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 passive (vault: Warrior skill tree): while below 50% HP, lifesteal
// +5% → 15% (bloodthirstLifesteal; CombatService.lifeStealFor).
class Bloodthirst extends BasePassiveSkill {
  static const skillId = 'warrior-3-bloodthirst';

  Bloodthirst({super.id = skillId, required super.data, required super.level});
}
