import 'package:collection/collection.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 2 (vault: Warrior skill tree): every enemy's next attack is pulled
// 3h sooner (never inside the pull floor), so they still land at different
// times. Mastery, Challenger's Mark: the enemy with the biggest pulled
// attack is Marked; when its hit lands the Warrior gains a 12h +10% → 20%
// damage buff (WarriorCombatHooks).
class Challenge extends BaseActiveSkill {
  static const skillId = 'warrior-2-challenge';
  static const pull = Duration(hours: 3);
  static const markDuration = Duration(hours: 12);

  Challenge({super.id = skillId, required super.data, required super.level});

  // Challenger's Mark's buff, as a percent (token steps).
  int get markPercent => mastery.tokenStep(10, 20).round();

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final engine = EnemyAttackSchedulingService(db: combatService.db);
    Enemy? biggest;
    var biggestDamage = -1;
    for (final enemy in targettedEnemies) {
      final pulled = await engine.pullBy(enemy.id, pull);
      if (!pulled || !isMastered) continue;
      final timer = await engine.scheduledTimerRepository
          .getTimerForOwner(enemy.id, ScheduledTimerKind.enemyMove);
      final attack = combatService
          .enemyDataFor(enemy)
          ?.attacks
          .firstWhereOrNull((a) => a.name == timer?.payload);
      final damage = attack?.damage ?? 0;
      if (damage > biggestDamage) {
        biggest = enemy;
        biggestDamage = damage;
      }
    }
    if (biggest != null) {
      await combatService.statusEffectService.setMarker(
          biggest.id, CombatMarkerType.challengerMark,
          stacks: markPercent);
    }
  }
}
