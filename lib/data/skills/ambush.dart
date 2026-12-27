import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 1, the class signature (vault: Rogue skill tree): needs at least 40
// Shadow and spends the whole bar. 100% Physical plus up to 200% → 400%
// more, scaled to the Shadow spent (the damage component is the bonus at
// a full bar). An ambush: always crits an Exposed target, and Ambush
// Damage % joins its pool (CombatService).
// Mastery, Vanishing Strike: a kill refunds 30% → 60% of the Shadow spent.
class Ambush extends BaseActiveSkill {
  static const skillId = 'rogue-1-ambush';
  static const baseMultiplier = 1.0;

  Ambush({super.id = skillId, required super.data, required super.level});

  double get bonusAtFull => data.damageEffect?.valueAtLevel(level) ?? 2.0;

  double get vanishingShare => mastery.tokenStep(0.3, 0.6);

  // The hit's multiplier for [spent] Shadow. Pure.
  double multiplierFor(int spent, {double depth = 0}) =>
      ShadowService.ambushMultiplier(
          base: baseMultiplier,
          bonusAtFull: bonusAtFull,
          spent: spent,
          depth: depth);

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
    if (targettedEnemies.isEmpty) return;
    final spent = context.shadowSpent.spent;
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies,
        damageMultiplierOverride:
            multiplierFor(spent, depth: context.shadowSpent.depth));
    await deadfall(combatService, context, targettedEnemies.first);
    if (isMastered && results.isNotEmpty && results.first.didKill) {
      await refund(combatService, context, (spent * vanishingShare).round());
    }
  }

  // Gives [amount] Shadow back to the caster.
  static Future<void> refund(
      CombatService combatService, SkillCastContext context, int amount) async {
    if (amount <= 0) return;
    await ShadowService(characterRepository: combatService.characterRepository)
        .gain(context.caster.id, amount);
  }

  // Deadfall (Snare's Mastery): the target was Snared low, so this ambush
  // costs only its minimum. The hit still scales to the whole bar; what's
  // past the minimum comes back, and the mark is spent.
  static Future<void> deadfall(CombatService combatService,
      SkillCastContext context, Enemy target) async {
    final statuses = combatService.statusEffectService;
    if (!await statuses.hasMarker(target.id, CombatMarkerType.deadfall)) {
      return;
    }
    await statuses.clearMarker(target.id, CombatMarkerType.deadfall);
    await refund(combatService, context,
        context.shadowSpent.spent - context.skillData.shadowCost.minimum);
  }
}
