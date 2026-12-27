import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 passive (vault: Warrior skill tree): every 10 Rage gained past the
// cap becomes a Frenzy stack, +3% → +5% damage each, max 5, one shared 6h
// timer (frenzyPerStack; WarriorCombatHooks.gainRage).
class Frenzy extends BasePassiveSkill {
  static const skillId = 'warrior-4-frenzy';

  Frenzy({super.id = skillId, required super.data, required super.level});
}
