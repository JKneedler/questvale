import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 1 passive (vault: Rogue skill tree): Poison damage and trick damage
// +10% → 25%, for the Stalker and the Trickster.
class Cunning extends BasePassiveSkill {
  static const skillId = 'rogue-1-cunning';

  Cunning({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description.replaceAll(
      'x%', percentText(data.statModifierEffects.first.valueAtLevel(level)));
}
