import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive, the Stalker's held Shadow (vault: Rogue skill tree):
// while the Rogue is lurking, every Poisoned enemy gains a stack every
// 4h → 3h, up to its cap (RogueCombatHooks.catchUp).
class CreepingVenom extends BasePassiveSkill {
  static const skillId = 'rogue-4-creeping_venom';

  CreepingVenom(
      {super.id = skillId, required super.data, required super.level});

  @override
  String get description {
    final hours = data.statModifierEffects.first.valueAtLevel(level);
    final text = hours == hours.roundToDouble()
        ? hours.round().toString()
        : hours.toStringAsFixed(1);
    return data.description.replaceAll('x hours', '$text hours');
  }
}
