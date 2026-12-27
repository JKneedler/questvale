import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 passive (vault: Warrior skill tree): +10% → 25% Armor
// (fortressArmor); while holding a Shield, retaliation deals +20% → 40%
// (fortressRetaliation; WarriorCombatHooks.strikeBack).
class Fortress extends BasePassiveSkill {
  static const skillId = 'warrior-3-fortress';

  Fortress({super.id = skillId, required super.data, required super.level});

  @override
  String get description {
    final effects = data.statModifierEffects;
    return data.description
        .replaceAll('x%', percentText(effects.first.valueAtLevel(level)))
        .replaceAll('y%', percentText(effects.last.valueAtLevel(level)));
  }
}
