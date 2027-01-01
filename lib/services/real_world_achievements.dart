import 'package:questvale/data/models/todo.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/habit_service.dart';

// A habit period that ended, and whether it had a completion
// (HabitService.advancePeriodsIfNeeded's onPeriodEnded).
class EndedPeriod {
  final HabitTimeframe timeframe;
  final DateTime start;
  final DateTime end;
  final bool done;

  const EndedPeriod(this.timeframe, this.start, this.end, this.done);
}

// The real-world ladders (C13; vault: Achievements/Overview, "Real-world
// token achievements"), fed from the to-do tab. Everything is counted in
// habit days, which roll over at HabitService.rolloverHour.
//
// - Active days, Early riser and Back on track: on each counted completion.
// - Habit streak and Steady hands: from the habits' streaks, in days
//   covered, whenever they're loaded.
// - Perfect weeks: each habit period that ends marks its week (Monday 2am
//   to Monday 2am) as having something due, and as failed if it was
//   missed. Once a week is over it counts as perfect if something was due
//   and nothing failed. Monthly habits are ignored. There's no completion
//   history, so this needs no more than the periods the app rolls anyway.
class RealWorldAchievements {
  final AchievementService service;

  RealWorldAchievements(this.service);

  static const lastActiveDayKey = 'meta:lastActiveDay';
  static const lastEarlyDayKey = 'meta:lastEarlyDay';
  // The first week perfect weeks may count (set the first time weeks are
  // seen, so a week already under way when achievements shipped is
  // skipped), and the last week already counted.
  static const weeksFromKey = 'meta:weeksFrom';
  static const weeksThroughKey = 'meta:weeksThrough';
  static const weekPrefix = 'week:';
  static const _due = 1, _failed = 2;

  static const earlyRiserHour = 8;
  static const backOnTrackGap = 7;
  static const steadyHandsDays = 30;

  // ---- Pure helpers ----

  // A habit day as a number (days since 1970), after the 2am rollover.
  static int dayNumber(DateTime t) {
    final d = HabitService.startOfPeriodContaining(t);
    return DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
  }

  // The day number of the Monday that starts [t]'s week.
  static int weekStart(DateTime t) {
    final d = HabitService.startOfPeriodContaining(t);
    return dayNumber(t) - (d.weekday - DateTime.monday);
  }

  // The days a habit's current streak covers: each period counts its
  // length, so a weekly streak counts 7 days a week. A weekly habit on set
  // weekdays splits the week between them.
  static int streakDays(Todo todo) {
    if (!todo.isHabit || todo.timeframe == null) return 0;
    final interval = todo.repeatInterval < 1 ? 1 : todo.repeatInterval;
    switch (todo.timeframe!) {
      case HabitTimeframe.daily:
        return todo.currentStreak * interval;
      case HabitTimeframe.weekly:
        final perWeek =
            todo.repeatWeekdays.isEmpty ? 1 : todo.repeatWeekdays.length;
        return (todo.currentStreak * 7 * interval / perWeek).floor();
      case HabitTimeframe.monthly:
        return todo.currentStreak * 30 * interval;
    }
  }

  // ---- Hooks ----

  // A completion that counted toward CharacterStats.totalCompleted.
  Future<List<AchievementEarn>> onCompletion(
      String characterId, Todo todo, DateTime at) async {
    final repo = service.repository;
    final earns = <AchievementEarn>[];
    await service.ensureBackfilled(characterId);
    final today = dayNumber(at);

    final lastActive = await repo.getCounter(characterId, lastActiveDayKey);
    if (lastActive != today) {
      await repo.setCounter(characterId, lastActiveDayKey, today);
      earns.addAll(
          await service.increment(characterId, AchievementMetrics.activeDays));
      if (lastActive > 0 && today - lastActive - 1 >= backOnTrackGap) {
        earns.addAll(await service.recordFlag(
            characterId, AchievementMetrics.backOnTrack));
      }
    }

    if (at.hour >= HabitService.rolloverHour && at.hour < earlyRiserHour) {
      final lastEarly = await repo.getCounter(characterId, lastEarlyDayKey);
      if (lastEarly != today) {
        await repo.setCounter(characterId, lastEarlyDayKey, today);
        earns.addAll(await service.increment(
            characterId, AchievementMetrics.earlyRiserDays));
      }
    }

    if (!todo.isHabit && todo.difficulty == DifficultyLevel.hard) {
      earns.addAll(
          await service.increment(characterId, AchievementMetrics.hardTasks));
    }

    earns.addAll(await service.checkState(characterId));
    return earns;
  }

  // After the to-do tab rolls its habits forward: streaks, then any
  // finished week.
  Future<List<AchievementEarn>> onHabitsLoaded(String characterId,
      List<Todo> todos, List<EndedPeriod> ended, DateTime now) async {
    final repo = service.repository;
    final earns = <AchievementEarn>[];
    await service.ensureBackfilled(characterId);

    final habits = todos.where((t) => t.isHabit).toList();
    final days = [for (final h in habits) streakDays(h)];
    final best = days.fold(0, (a, b) => b > a ? b : a);
    if (best > 0) {
      earns.addAll(await service.recordBest(
          characterId, AchievementMetrics.habitStreakDays, best));
    }
    final steady = days.where((d) => d >= steadyHandsDays).length;
    if (steady > 0) {
      earns.addAll(await service.recordBest(
          characterId, AchievementMetrics.steadyHands, steady));
    }

    final thisWeek = weekStart(now);
    var from = await repo.getCounter(characterId, weeksFromKey);
    if (from == 0) {
      from = thisWeek + 7;
      await repo.setCounter(characterId, weeksFromKey, from);
    }
    for (final p in ended) {
      if (p.timeframe == HabitTimeframe.monthly) continue;
      // A period ending at Monday 2am belongs to the week before.
      final week = weekStart(p.end.subtract(const Duration(milliseconds: 1)));
      if (week < from) continue;
      final key = '$weekPrefix$week';
      final flags = await repo.getCounter(characterId, key);
      await repo.setCounter(
          characterId, key, flags | _due | (p.done ? 0 : _failed));
    }

    // Count every week that's over. Each load rolls every period that has
    // ended, so a finished week's flags are complete.
    final through = await repo.getCounter(characterId, weeksThroughKey);
    var perfect = 0;
    final counters = await repo.getCounters(characterId);
    for (final entry in counters.entries) {
      if (!entry.key.startsWith(weekPrefix)) continue;
      final week = int.parse(entry.key.substring(weekPrefix.length));
      if (week >= thisWeek) continue;
      if (week > through && entry.value == _due) perfect++;
      await repo.deleteCounter(characterId, entry.key);
    }
    if (thisWeek - 7 > through) {
      await repo.setCounter(characterId, weeksThroughKey, thisWeek - 7);
    }
    if (perfect > 0) {
      earns.addAll(await service.increment(
          characterId, AchievementMetrics.perfectWeeks,
          by: perfect));
    }
    return earns;
  }
}
