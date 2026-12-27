import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/frost_shard.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3, the Duelist's double setup (vault: Mage skill tree). Light Fire
// and Ice damage (a hybrid: one crit roll, no mote), and its parts react
// with existing charged statuses first; then it applies a fresh, charged
// Burn and Slow.
//
// Twin Brand (Mastery): the branded Burn and Slow hold two reaction
// charges; tokens grow their duration ×1 → ×1.5.
class FrostfireBrand extends BaseActiveSkill {
  FrostfireBrand({
    super.id = 'mage-3-frostfire_brand',
    required super.data,
    required super.level,
  });

  int get charges => isMastered ? 2 : 1;

  double get durationScale => isMastered ? mastery.tokenStep(1.0, 1.5) : 1;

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
    final results =
        await hybridEnemyDamage(combatService, playerCombatStats, target);
    if (results.any((r) => r.didKill)) return;
    final statuses = combatService.statusEffectService;
    await statuses.applyBurn(
      targetId: target.id,
      encounterId: context.encounterId,
      tickDamage: BaseActiveSkill.burnTickDamage(
          combatService, playerCombatStats, target),
      applicationDuration: BaseActiveSkill.burnDuration,
      stackCap: playerCombatStats.burnStackCap,
      durationMultiplier:
          playerCombatStats.statusDurationMultiplier * durationScale,
      charges: charges,
    );
    await statuses.applySlow(
      targetId: target.id,
      encounterId: context.encounterId,
      affectedTimerKind: ScheduledTimerKind.enemyMove,
      duration: FrostShard.slowDuration,
      durationMultiplier:
          playerCombatStats.statusDurationMultiplier * durationScale,
      charges: charges,
    );
  }
}
