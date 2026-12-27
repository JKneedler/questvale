import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 passive, the Distracted bridge (vault: Rogue skill tree): hits on
// an enemy whose trick sprang in the last 2h don't pause the Shadow refill
// (RogueCombatHooks.castRestartsLurk).
class Unseen extends BasePassiveSkill {
  static const skillId = 'rogue-3-unseen';

  Unseen({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description;
}
