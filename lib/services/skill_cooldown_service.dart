import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/helpers/clock.dart';

// Owns the lifetime of skillCooldown ScheduledTimers (vault:
// Quests/Action Points.md). Cooldowns carry over from fight to fight within
// a quest; they only count down during a fight and are paused everywhere
// else (rewards, chests, between floors); they are all cleared when the
// quest ends, however it ends.
//
// A running cooldown needs no reconciling after time away: its deadline is
// absolute, so it has simply counted down with the fight. A paused one has
// no deadline, so time away costs or gains nothing.
class SkillCooldownService {
  final ScheduledTimerRepository scheduledTimerRepository;

  SkillCooldownService({required Database db})
      : scheduledTimerRepository = ScheduledTimerRepository(db: db);

  SkillCooldownService.withRepository(this.scheduledTimerRepository);

  // A fight has ended (or isn't happening): freeze every running cooldown
  // with the time it has left. Finished ones are dropped.
  Future<void> pauseAll(String characterId, {DateTime? now}) =>
      _updateAll(characterId, now ?? Clock.now(), pause: true);

  // A fight is under way: let every paused cooldown count down again from
  // where it stopped. Idempotent, so it's safe on every combat reload.
  // [rate] is how fast they run: 1, or StatusEffectService.cooldownRate
  // while the player is Slowed.
  Future<void> resumeAll(String characterId,
          {DateTime? now, double rate = 1.0}) =>
      _updateAll(characterId, now ?? Clock.now(), pause: false, rate: rate);

  // The quest has ended: every skill is ready for the next one.
  Future<void> clearAll(String characterId) =>
      scheduledTimerRepository.deleteSkillCooldownsForCharacter(characterId);

  Future<void> _updateAll(String characterId, DateTime now,
      {required bool pause, double rate = 1.0}) async {
    final cooldowns = await scheduledTimerRepository
        .getSkillCooldownsForCharacter(characterId);
    for (final timer in cooldowns.values) {
      if (timer.isDueAt(now)) {
        await scheduledTimerRepository.deleteTimersByOwnerId(timer.ownerId);
        continue;
      }
      final updated =
          pause ? timer.pausedAt(now) : timer.resumedAt(now, rate: rate);
      if (!identical(updated, timer)) {
        await scheduledTimerRepository.updateTimer(updated);
      }
    }
  }
}
