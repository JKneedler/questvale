import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 4 Mage passive (vault: Mage skill tree). Each Ice mote you hold cuts damage you take by x%, joining the damage-reduction pool (75% cap).
class WintersHeart extends BasePassiveSkill {
  WintersHeart({
    super.id = 'mage-4-winters_heart',
    required super.data,
    required super.level,
  });
}
