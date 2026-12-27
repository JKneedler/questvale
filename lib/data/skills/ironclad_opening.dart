import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive (vault: Warrior skill tree): an enemy whose attack is
// Blocked or fully absorbed by a Shield is left Open twice
// (ironcladOpening; WarriorCombatHooks.onPlayerHit).
class IroncladOpening extends BasePassiveSkill {
  static const skillId = 'warrior-4-ironclad_opening';

  IroncladOpening(
      {super.id = skillId, required super.data, required super.level});
}
