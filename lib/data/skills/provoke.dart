import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 1 (vault: Warrior skill tree): the target's next attack is pulled
// to land at the pull floor (~5 minutes from now); no effect if it's
// already sooner. No damage — Rage on the player's own schedule.
class Provoke extends BaseActiveSkill {
  static const skillId = 'warrior-1-provoke';

  Provoke({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    await EnemyAttackSchedulingService(db: combatService.db)
        .pullForward(targettedEnemies.first.id);
  }
}
