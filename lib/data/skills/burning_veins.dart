import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 Mage passive (vault: Mage skill tree): Burn deals +x% damage. It
// adds to Burn Damage % (the gear line), so it reaches every Burn source
// and Combust's detonation.
class BurningVeins extends BasePassiveSkill {
  BurningVeins({
    super.id = 'mage-3-burning_veins',
    required super.data,
    required super.level,
  });
}
