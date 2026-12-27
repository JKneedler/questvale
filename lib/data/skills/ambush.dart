import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 1, the class signature (vault: Rogue skill tree): needs at least 40
// Shadow and spends the whole bar. 100% Physical plus up to 200% → 400%
// more, scaled to the Shadow spent (the damage component is the bonus at
// a full bar). An ambush: always crits an Exposed target, and Ambush
// Damage % joins its pool (CombatService).
class Ambush extends BaseActiveSkill {
  static const skillId = 'rogue-1-ambush';
  static const baseMultiplier = 1.0;

  Ambush({super.id = skillId, required super.data, required super.level});

  double get bonusAtFull => data.damageEffect?.valueAtLevel(level) ?? 2.0;

  // The hit's multiplier for [spent] Shadow. Pure.
  double multiplierFor(int spent) => ShadowService.ambushMultiplier(
      base: baseMultiplier, bonusAtFull: bonusAtFull, spent: spent);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(bonusAtFull));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) {
    final full = (multiplierFor(100) *
            playerCombatStats.attackPowerFor(SkillDamageType.physical))
        .round();
    return '$description At full Shadow: $full damage.';
  }

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    await basicEnemyDamage(combatService, playerCombatStats, targettedEnemies,
        damageMultiplierOverride: multiplierFor(context.shadowSpent.spent));
  }
}
