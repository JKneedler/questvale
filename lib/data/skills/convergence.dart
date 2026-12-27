import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 4, the Duelist's big spender — Spark grown up (vault: Mage skill
// tree). Requires ≥2 Fire and ≥2 Ice and spends every mote; deals Fire and
// Ice damage to one enemy, each part x% per mote spent. A hybrid: one crit
// roll, each part can react, no mote generated.
//
// Collapse (Mastery): the damage splashes to every other Burning or Slowed
// enemy at 30% → 60% (token steps). Splash hits are cast hits, so they can
// react and refill the bank.
class Convergence extends BaseActiveSkill {
  Convergence({
    super.id = 'mage-4-convergence',
    required super.data,
    required super.level,
  });

  double get splashShare => mastery.tokenStep(0.3, 0.6);

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final motes = context.moteResult.motesConsumed.toDouble();
    await hybridEnemyDamage(combatService, playerCombatStats, target,
        scale: motes);
    if (!isMastered) return;

    final statuses = combatService.statusEffectService;
    final living = await combatService.livingEnemies(context.encounterId);
    final ids = living.where((e) => e.id != target.id).map((e) => e.id);
    final burning = await statuses.idsWith(ids, StatusEffectType.burn);
    final slowed = await statuses.idsWith(ids, StatusEffectType.slow);
    for (final id in {...burning, ...slowed}) {
      await combatService.applyHybridDamage(
          hybridParts(scale: motes * splashShare), playerCombatStats, id);
    }
  }
}
