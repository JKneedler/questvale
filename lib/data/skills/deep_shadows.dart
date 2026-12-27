import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive, the Assassin's held Shadow (vault: Rogue skill tree):
// each whole hour the bar sits full adds +10% to the next ambush's Shadow
// bonus, up to +30% → 50% (ShadowService.deepShadows).
class DeepShadows extends BasePassiveSkill {
  static const skillId = 'rogue-4-deep_shadows';

  DeepShadows({super.id = skillId, required super.data, required super.level});
}
