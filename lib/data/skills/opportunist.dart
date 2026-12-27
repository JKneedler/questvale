import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 passive (vault: Rogue skill tree): +10% → 25% damage against
// enemies carrying any of the Rogue's effects (Poison, Poison Weakness,
// Exposed, a trick, a Dormant Toxin). RogueCombatHooks.castHitLines adds
// it to each cast hit's pool.
class Opportunist extends BasePassiveSkill {
  static const skillId = 'rogue-2-opportunist';

  Opportunist({super.id = skillId, required super.data, required super.level});
}
