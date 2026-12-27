import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:sqflite/sqflite.dart';

// Developer time skip (vault: Account Page, "Time skip"): moves a test
// character's clock forward. Open pages hear Clock.skips and reconcile, the
// same as after real time away. Skips only go forward.
class TimeSkipService {
  static const presets = [
    Duration(minutes: 10),
    Duration(hours: 1),
    Duration(hours: 3),
    Duration(hours: 12),
    Duration(days: 1),
  ];

  // Lands a moment past the deadline, so the event is due, not about to be.
  static const _pastDeadline = Duration(seconds: 1);

  final Database db;
  final DevRepository devRepository;

  TimeSkipService({required this.db}) : devRepository = DevRepository(db: db);

  // How far ahead the soonest timer is: an enemy attack, a tick, an expiry
  // or a running cooldown. Paused timers (cooldowns between fights, a
  // Frozen enemy's attack) don't count; the Freeze's own expiry does. Null
  // if nothing is scheduled. Pure.
  static Duration? untilNextEvent(
      Iterable<ScheduledTimer> timers, DateTime now) {
    DateTime? soonest;
    for (final timer in timers) {
      if (timer.isPaused) continue;
      if (soonest == null || timer.nextTriggerAt.isBefore(soonest)) {
        soonest = timer.nextTriggerAt;
      }
    }
    if (soonest == null) return null;
    final gap = soonest.difference(now);
    return (gap.isNegative ? Duration.zero : gap) + _pastDeadline;
  }

  // The skip "Next event" would make for [characterId], or null.
  Future<Duration?> nextEventFor(String characterId) async {
    final timers = ScheduledTimerRepository(db: db);
    final quest = await QuestRepository(db: db).getQuest(characterId);
    final encounter = quest == null || quest.completedAt != null
        ? null
        : await EncounterRepository(db: db).getEncounterByQuestId(quest.id);
    return untilNextEvent([
      if (encounter != null && encounter.completedAt == null)
        ...await timers.getTimersByEncounterId(encounter.id),
      ...(await timers.getSkillCooldownsForCharacter(characterId)).values,
    ], Clock.now());
  }

  // Skips [characterId]'s clock forward by [by]. Returns the new offset, or
  // null if it isn't a test character (a real one never skips).
  Future<Duration?> skip(String characterId, Duration by) async {
    if (by <= Duration.zero) return null;
    final flags = await devRepository.getFlags(characterId);
    if (!flags.isTest) return null;
    final offset = flags.clockOffset + by;
    await devRepository.setClockOffset(characterId, offset);
    Clock.skipTo(offset);
    return offset;
  }
}
