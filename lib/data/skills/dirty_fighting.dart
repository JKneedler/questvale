import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 passive (vault: Rogue skill tree): Poison the Rogue applies to an
// Exposed or Rigged enemy gains +1 → 2 stacks (BaseActiveSkill.poisonOn).
class DirtyFighting extends BasePassiveSkill {
  static const skillId = 'rogue-3-dirty_fighting';

  DirtyFighting(
      {super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description.replaceAll(
      'x ', '${data.statModifierEffects.first.valueAtLevel(level).round()} ');
}
