import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 passive (vault: Rogue skill tree): any ambush hit that leaves an
// enemy below 10% → 15% health kills it (CombatService._execute).
class Executioner extends BasePassiveSkill {
  static const skillId = 'rogue-5-executioner';

  Executioner({super.id = skillId, required super.data, required super.level});
}
