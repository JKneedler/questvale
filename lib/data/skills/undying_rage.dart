import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 passive (vault: Warrior skill tree): Unyielding works once per
// fight instead of once per quest (undyingRage; the undyingSpent marker).
class UndyingRage extends BasePassiveSkill {
  static const skillId = 'warrior-5-undying_rage';

  UndyingRage({super.id = skillId, required super.data, required super.level});
}
