import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 1 (vault: Warrior skill tree): the target's next attack is pulled
// to land at the pull floor (~5 minutes from now); no effect if it's
// already sooner. No damage — Rage on the player's own schedule.
// Mastery, Goad: the pulled attack deals 25% → 50% less (a damage-reduction
// source on the enemy until it attacks); Rage still counts its full size.
class Provoke extends BaseActiveSkill {
  static const skillId = 'warrior-1-provoke';

  Provoke({super.id = skillId, required super.data, required super.level});

  // Goad's weakening, as a percent (token steps).
  int get goadPercent => mastery.tokenStep(25, 50).round();

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    await EnemyAttackSchedulingService(db: combatService.db)
        .pullForward(target.id);
    if (isMastered) {
      await combatService.statusEffectService
          .setMarker(target.id, CombatMarkerType.goaded, stacks: goadPercent);
    }
  }
}
