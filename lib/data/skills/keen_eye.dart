import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 1 passive (vault: Rogue skill tree): crit chance +3% → 10%, and
// sprung tricks refill +5 → 15 extra Shadow (the Assassin uses tricks as
// setup to get back to an ambush).
class KeenEye extends BasePassiveSkill {
  static const skillId = 'rogue-1-keen_eye';

  KeenEye({super.id = skillId, required super.data, required super.level});

  @override
  String get description {
    final effects = data.statModifierEffects;
    return data.description
        .replaceAll('x%', percentText(effects.first.valueAtLevel(level)))
        .replaceAll('y ', '${effects.last.valueAtLevel(level).round()} ');
  }
}
