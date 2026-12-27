import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

class EmberBurst extends BaseActiveSkill {
  EmberBurst({
    super.id = 'mage-1-ember_burst',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  // The template reads "per mote consumed", so the real per-mote amount
  // is the right substitution.
  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  // Fire's mote payoff — CombatService.castSkill already resolved the
  // consume-all call into context.moteResult before this runs, so
  // motesConsumed is however many Fire motes were actually banked (at
  // least 1: CombatService.castSkill refuses the cast on an empty bank).
  // Damage scales linearly with that count; no
  // separate resource-spend mechanic — this still just costs the skill's
  // own AP/cooldown.
  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final multiplier = (data.damageEffect?.valueAtLevel(level) ?? 0) *
        context.moteResult.motesConsumed;
    await basicEnemyDamage(combatService, playerCombatStats, targettedEnemies,
        damageMultiplierOverride: multiplier);
  }
}
