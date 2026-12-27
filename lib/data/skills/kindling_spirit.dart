import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 1 Mage passive (vault: Mage skill tree): +Burn damage and +Shield
// strength, 10% → 25%. Replaced Mote Potency (2026-12-26). Its two
// skills.json components feed the same Burn Damage % and Shield Strength %
// totals as the gear lines, so BasePassiveSkill's defaults cover it.
class KindlingSpirit extends BasePassiveSkill {
  KindlingSpirit({
    super.id = 'mage-1-kindling_spirit',
    required super.data,
    required super.level,
  });
}
