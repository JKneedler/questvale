import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 Mage passive (vault: Mage skill tree). Reactions also deal x% of attack power in the hit's element, as self-firing damage.
class ThermalOverload extends BasePassiveSkill {
  ThermalOverload({
    super.id = 'mage-4-thermal_overload',
    required super.data,
    required super.level,
  });
}
