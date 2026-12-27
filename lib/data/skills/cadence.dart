import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 Mage passive (vault: Mage skill tree): each cast of the other
// element from your last gives +x% damage, stacking to 3; repeating an
// element resets it. Its value feeds StatModifierType.cadenceDamagePerStack;
// CombatService.castSkill keeps the streak as the Cadence self-buff.
class Cadence extends BasePassiveSkill {
  Cadence({
    super.id = 'mage-3-cadence',
    required super.data,
    required super.level,
  });
}
