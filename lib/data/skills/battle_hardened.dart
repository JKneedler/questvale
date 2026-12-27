import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 1 passive (vault: Warrior skill tree): Shield strength +x% and
// lifesteal +y% — a taste of the Juggernaut and the Berserker, like the
// Mage's Kindling Spirit.
class BattleHardened extends BasePassiveSkill {
  static const skillId = 'warrior-1-battle_hardened';

  BattleHardened(
      {super.id = skillId, required super.data, required super.level});

  @override
  String get description {
    final effects = data.statModifierEffects;
    return data.description
        .replaceAll('x%', percentText(effects.first.valueAtLevel(level)))
        .replaceAll('y%', percentText(effects.last.valueAtLevel(level)));
  }
}
