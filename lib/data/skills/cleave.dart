import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 2 (vault: Warrior skill tree): 30 Rage. 120% → 200% Physical to
// every enemy, spending every Opening it hits (one per target, through
// the counter bonus). Mastery, Sweeping Punish: every Open target it hits
// is Staggered too, 2h → 4h (once per attack).
class Cleave extends BaseActiveSkill {
  static const skillId = 'warrior-2-cleave';

  Cleave({super.id = skillId, required super.data, required super.level});

  // Sweeping Punish's push-back (token steps).
  Duration get sweepingStagger =>
      Duration(minutes: (mastery.tokenStep(2, 4) * 60).round());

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
    final statuses = combatService.statusEffectService;
    final open = <String>{
      for (final enemy in targettedEnemies)
        if (await statuses.hasMarker(enemy.id, CombatMarkerType.open)) enemy.id,
    };
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies);
    if (!isMastered) return;
    final engine = EnemyAttackSchedulingService(db: combatService.db);
    for (var i = 0; i < targettedEnemies.length; i++) {
      final enemy = targettedEnemies[i];
      if (open.contains(enemy.id) && !results[i].didKill) {
        await engine.pushBack(enemy.id, sweepingStagger);
      }
    }
  }
}
