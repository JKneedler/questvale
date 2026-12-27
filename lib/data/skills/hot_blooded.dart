import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 1 passive (vault: Warrior skill tree): hits on you give +10% → 30%
// Rage (rageGain, read by WarriorCombatHooks; DoT ticks too).
class HotBlooded extends BasePassiveSkill {
  static const skillId = 'warrior-1-hot_blooded';

  HotBlooded({super.id = skillId, required super.data, required super.level});
}
