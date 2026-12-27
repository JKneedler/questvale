import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 Mage passive (vault: Mage skill tree). Each Fire mote you hold makes your Burns tick x% harder. Read at tick time, so holding versus spending matters.
class Hearthfire extends BasePassiveSkill {
  Hearthfire({
    super.id = 'mage-4-hearthfire',
    required super.data,
    required super.level,
  });
}
