import 'package:questvale/data/skills/base_passive_skill.dart';

// +Fire and Ice damage, 5% → 20% (vault: Mage skill tree). Its two
// skills.json components (fireDamage, iceDamage) feed the stat totals
// through BasePassiveSkill's defaults.
class ElementalAffinity extends BasePassiveSkill {
  ElementalAffinity({
    super.id = 'mage-1-elemental_affinity',
    required super.data,
    required super.level,
  });
}
