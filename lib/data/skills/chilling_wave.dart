import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/frost_armor.dart';
import 'package:questvale/data/skills/frost_shard.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2 Cryomancer setup (vault: Mage skill tree): light Ice damage to
// every enemy and a reliable Slow on each one it didn't kill (Frost
// Shard's 8h). Generates 1 Ice mote per cast, however many it hits.
class ChillingWave extends BaseActiveSkill {
  ChillingWave({
    super.id = 'mage-2-chilling_wave',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies);
    // Glacial Bulwark (Mastery): a Shield for each enemy hit, 6% → 10% of
    // max HP each (token steps), under the normal Shield rules.
    if (isMastered && results.isNotEmpty) {
      await combatService.statusEffectService.applyShield(
        targetId: context.caster.id,
        encounterId: context.encounterId,
        magnitude: BaseActiveSkill.shieldAmount(
            bulwarkPerEnemy * results.length, playerCombatStats),
        duration: FrostArmor.shieldDuration,
        maxMagnitude: playerCombatStats.maxHealth,
      );
    }
    for (var i = 0; i < results.length; i++) {
      if (results[i].didKill) continue;
      await combatService.statusEffectService.applySlow(
        targetId: targettedEnemies[i].id,
        encounterId: context.encounterId,
        affectedTimerKind: ScheduledTimerKind.enemyMove,
        duration: FrostShard.slowDuration,
        durationMultiplier: playerCombatStats.statusDurationMultiplier,
      );
    }
  }

  double get bulwarkPerEnemy => mastery.tokenStep(0.06, 0.10);
}
