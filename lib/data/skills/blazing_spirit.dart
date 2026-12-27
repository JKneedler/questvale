import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 2 Mage passive (vault: Mage skill tree): +x% Fire damage on cast
// hits for each enemy you have Burning, up to [maxEnemies]. Its value
// feeds StatModifierType.burningEnemyFireDamage; CombatService.applyDamage
// counts the Burning enemies when a Fire hit lands.
class BlazingSpirit extends BasePassiveSkill {
  static const maxEnemies = 3;

  BlazingSpirit({
    super.id = 'mage-2-blazing_spirit',
    required super.data,
    required super.level,
  });
}
