import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 Mage passive (vault: Mage skill tree): take x% less damage while
// any enemy is Slowed or Frozen. Its value feeds
// StatModifierType.controlledDamageReduction, which joins the player's
// damage-reduction pool (step 0) when an enemy attacks.
class CrystalSkin extends BasePassiveSkill {
  CrystalSkin({
    super.id = 'mage-2-crystal_skin',
    required super.data,
    required super.level,
  });
}
