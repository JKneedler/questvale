import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive, the Trickster's held Shadow (vault: Rogue skill tree): a
// trick that springs while the bar is full re-arms once on that enemy
// instead of wasting its refill (RogueCombatHooks._rearm).
class Overflow extends BasePassiveSkill {
  static const skillId = 'rogue-4-overflow';

  Overflow({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description;
}
