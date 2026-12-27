import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 Duelist passive (vault: Mage skill tree): while your bank holds
// equal Fire and Ice motes (at least 1 each), your hits deal +x%. Read
// once per cast, after the cast's own mote spending
// (CombatService._perfectBalanceLine).
class PerfectBalance extends BasePassiveSkill {
  PerfectBalance({
    super.id = 'mage-5-perfect_balance',
    required super.data,
    required super.level,
  });
}
