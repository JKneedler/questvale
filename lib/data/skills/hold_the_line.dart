import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 3 (vault: Warrior skill tree): 30 Rage. Every enemy's next attack is
// pushed back 3h (once per attack — a Staggered enemy isn't moved).
// Mastery, Deadline: the pushed attacks are lined up to land at the latest
// of them, never earlier than any; their hits give +25% → +50% Rage (the
// Deadline marker).
class HoldTheLine extends BaseActiveSkill {
  static const skillId = 'warrior-3-hold_the_line';
  static const push = Duration(hours: 3);

  HoldTheLine({super.id = skillId, required super.data, required super.level});

  int get deadlinePercent => mastery.tokenStep(25, 50).round();

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final engine = EnemyAttackSchedulingService(db: combatService.db);
    final pushed = <ScheduledTimer>[];
    for (final enemy in targettedEnemies) {
      if (!await engine.pushBack(enemy.id, push)) continue;
      final timer = await engine.scheduledTimerRepository
          .getTimerForOwner(enemy.id, ScheduledTimerKind.enemyMove);
      if (timer != null && timer.currentRate > 0) pushed.add(timer);
    }
    if (!isMastered || pushed.isEmpty) return;
    final latest = pushed
        .map((t) => t.nextTriggerAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final now = Clock.now();
    for (final timer in pushed) {
      final gap = latest.difference(timer.nextTriggerAt);
      if (gap > Duration.zero) {
        // Work at the timer's rate, so a Slowed attack lands on time too.
        final work = Duration(
            milliseconds: (gap.inMilliseconds * timer.currentRate).round());
        await engine.scheduledTimerRepository.updateTimer(
            EnemyAttackSchedulingService.pushedBack(timer, now, work));
      }
      await combatService.statusEffectService.setMarker(
          timer.ownerId, CombatMarkerType.deadline,
          stacks: deadlinePercent);
    }
  }
}
