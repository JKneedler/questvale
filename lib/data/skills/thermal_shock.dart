import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 Mage passive (vault: Mage skill tree): turns on element reactions.
// It has no stat; owning it is the switch (ReactionRules.enabledFor), so
// BasePassiveSkill's defaults contribute nothing.
class ThermalShock extends BasePassiveSkill {
  ThermalShock({
    super.id = 'mage-2-thermal_shock',
    required super.data,
    required super.level,
  });

  // No x% to fill in.
  @override
  String get description => data.description;
}
