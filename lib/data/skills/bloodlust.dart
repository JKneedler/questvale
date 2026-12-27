import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 passive (vault: Warrior skill tree): +1% damage per 2% of HP
// missing, up to +30% → +50% (bloodlustCap; CombatService.bloodlustLine).
class Bloodlust extends BasePassiveSkill {
  static const skillId = 'warrior-2-bloodlust';

  Bloodlust({super.id = skillId, required super.data, required super.level});
}
