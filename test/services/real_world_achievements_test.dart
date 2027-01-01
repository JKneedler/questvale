import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/habit_service.dart';
import 'package:questvale/services/real_world_achievements.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/sync_fixtures.dart';
import 'achievement_fixtures.dart';

Todo todo(
        {bool isHabit = false,
        HabitTimeframe? timeframe,
        DifficultyLevel difficulty = DifficultyLevel.easy,
        int streak = 0,
        int interval = 1,
        Set<int> weekdays = const {},
        DateTime? periodStart,
        int completions = 0}) =>
    Todo(
      id: 't',
      characterId: 'a',
      name: 'T',
      description: '',
      isCompleted: false,
      difficulty: difficulty,
      priority: PriorityLevel.low,
      dueDate: null,
      hasTime: false,
      tags: const [],
      reminders: const [],
      isHabit: isHabit,
      timeframe: timeframe,
      currentStreak: streak,
      repeatInterval: interval,
      repeatWeekdays: weekdays,
      currentPeriodStart: periodStart,
      completionsInCurrentPeriod: completions,
    );

void main() {
  sqfliteFfiInit();

  group('pure helpers', () {
    test('days roll over at 2am and weeks start Monday 2am', () {
      // 2027-01-04 is a Monday.
      final mon = DateTime(2027, 1, 4, 2);
      expect(RealWorldAchievements.dayNumber(mon),
          RealWorldAchievements.dayNumber(DateTime(2027, 1, 4, 23)));
      expect(RealWorldAchievements.dayNumber(DateTime(2027, 1, 4, 1)),
          RealWorldAchievements.dayNumber(mon) - 1);
      final week = RealWorldAchievements.weekStart(mon);
      expect(week, RealWorldAchievements.dayNumber(mon));
      expect(
          RealWorldAchievements.weekStart(DateTime(2027, 1, 11, 1, 59)), week);
      expect(
          RealWorldAchievements.weekStart(DateTime(2027, 1, 11, 2)), week + 7);
    });

    test('a streak counts the days it covers', () {
      int days(Todo t) => RealWorldAchievements.streakDays(t);
      expect(
          days(todo(isHabit: true, timeframe: HabitTimeframe.daily, streak: 9)),
          9);
      expect(
          days(todo(
              isHabit: true,
              timeframe: HabitTimeframe.daily,
              streak: 5,
              interval: 2)),
          10);
      expect(
          days(
              todo(isHabit: true, timeframe: HabitTimeframe.weekly, streak: 5)),
          35);
      expect(
          days(todo(
              isHabit: true,
              timeframe: HabitTimeframe.weekly,
              streak: 6,
              weekdays: {1, 3, 5})),
          14);
      expect(days(todo(streak: 50)), 0);
    });

    test('HabitService reports each period that ends', () {
      final start = DateTime(2027, 1, 4, 2);
      final ended = <List<Object>>[];
      HabitService().advancePeriodsIfNeeded(
          todo(
              isHabit: true,
              timeframe: HabitTimeframe.daily,
              periodStart: start,
              completions: 1),
          now: DateTime(2027, 1, 7, 9),
          onPeriodEnded: (s, e, done) => ended.add([s.day, e.day, done]));
      expect(ended, [
        [4, 5, true],
        [5, 6, false],
        [6, 7, false],
      ]);
    });
  });

  group('hooks', () {
    late Database db;
    late RealWorldAchievements hooks;

    setUp(() async {
      db = await freshDb();
      hooks = RealWorldAchievements(AchievementService(
          repository: AchievementRepository(db: db),
          catalogue: catalogue,
          zones: zones,
          skills: skills));
      await addCharacter(db, 'a');
    });
    tearDown(() => db.close());

    Future<int> counter(String key) =>
        AchievementRepository(db: db).getCounter('a', key);

    test('an active day counts once per habit day', () async {
      final t = todo();
      await hooks.onCompletion('a', t, DateTime(2027, 1, 4, 10));
      await hooks.onCompletion('a', t, DateTime(2027, 1, 5, 1));
      expect(await counter(AchievementMetrics.activeDays), 1);
      await hooks.onCompletion('a', t, DateTime(2027, 1, 5, 3));
      expect(await counter(AchievementMetrics.activeDays), 2);
    });

    test('Back on track after 7+ days away', () async {
      final t = todo();
      await hooks.onCompletion('a', t, DateTime(2027, 1, 4, 10));
      // Six days away (5th–10th): not yet.
      expect(
          await hooks.onCompletion('a', t, DateTime(2027, 1, 11, 10)), isEmpty);
      final earns = await hooks.onCompletion('a', t, DateTime(2027, 1, 19, 10));
      expect(ids(earns), contains('back_on_track 1'));
    });

    test('Early riser counts days with a completion from 2am to 8am', () async {
      final t = todo();
      await hooks.onCompletion('a', t, DateTime(2027, 1, 4, 1, 30));
      expect(await counter(AchievementMetrics.earlyRiserDays), 0);
      await hooks.onCompletion('a', t, DateTime(2027, 1, 4, 7, 59));
      await hooks.onCompletion('a', t, DateTime(2027, 1, 4, 7, 59));
      expect(await counter(AchievementMetrics.earlyRiserDays), 1);
      await hooks.onCompletion('a', t, DateTime(2027, 1, 5, 8));
      expect(await counter(AchievementMetrics.earlyRiserDays), 1);
    });

    test('Hard tasks count hard tasks only', () async {
      await hooks.onCompletion('a', todo(difficulty: DifficultyLevel.hard),
          DateTime(2027, 1, 4, 10));
      await hooks.onCompletion(
          'a',
          todo(
              isHabit: true,
              timeframe: HabitTimeframe.daily,
              difficulty: DifficultyLevel.hard),
          DateTime(2027, 1, 4, 11));
      expect(await counter(AchievementMetrics.hardTasks), 1);
    });

    test('Habit streak and Steady hands read streaks in days', () async {
      Todo weekly(int streak) =>
          todo(isHabit: true, timeframe: HabitTimeframe.weekly, streak: streak);
      final now = DateTime(2027, 1, 6, 12);
      var earns = await hooks.onHabitsLoaded(
          'a', [weekly(5), weekly(5), todo(streak: 99)], const [], now);
      expect(ids(earns), ['habit_streak 1', 'habit_streak 2']);
      earns = await hooks.onHabitsLoaded(
          'a', [weekly(5), weekly(5), weekly(5)], const [], now);
      expect(ids(earns), ['steady_hands 1']);
    });

    group('perfect weeks', () {
      // Weeks start Monday 2am: 2027-01-04, 01-11, 01-18…
      DateTime mon(int week) => DateTime(2027, 1, 4 + 7 * week, 2);
      List<EndedPeriod> dailyWeek(int week, {int missed = -1}) => [
            for (var d = 0; d < 7; d++)
              EndedPeriod(
                  HabitTimeframe.daily,
                  mon(week).add(Duration(days: d)),
                  mon(week).add(Duration(days: d + 1)),
                  d != missed),
          ];

      test('the week under way when tracking starts is skipped', () async {
        await hooks.onHabitsLoaded('a', const [], const [], mon(0));
        await hooks.onHabitsLoaded('a', const [], dailyWeek(0), mon(1));
        expect(await counter(AchievementMetrics.perfectWeeks), 0);
      });

      test('a finished week with every period done counts once', () async {
        await hooks.onHabitsLoaded('a', const [], const [], mon(0));
        // Days roll as the week goes, then the last one after it ends.
        final week = dailyWeek(1);
        await hooks.onHabitsLoaded('a', const [], week.take(4).toList(),
            mon(1).add(const Duration(days: 4)));
        expect(await counter(AchievementMetrics.perfectWeeks), 0);
        await hooks.onHabitsLoaded(
            'a',
            const [],
            [
              ...week.skip(4),
              EndedPeriod(
                  HabitTimeframe.weekly,
                  mon(0).add(const Duration(days: 2)),
                  mon(1).add(const Duration(days: 2)),
                  true),
              // Monthly habits are ignored, even missed.
              EndedPeriod(HabitTimeframe.monthly, mon(0),
                  mon(1).add(const Duration(days: 3)), false),
            ],
            mon(2).add(const Duration(hours: 5)));
        expect(await counter(AchievementMetrics.perfectWeeks), 1);
        await hooks.onHabitsLoaded(
            'a', const [], const [], mon(2).add(const Duration(days: 1)));
        expect(await counter(AchievementMetrics.perfectWeeks), 1);
      });

      test('one missed day, or nothing due, is not perfect', () async {
        await hooks.onHabitsLoaded('a', const [], const [], mon(0));
        await hooks.onHabitsLoaded(
            'a', const [], dailyWeek(1, missed: 3), mon(2));
        await hooks.onHabitsLoaded('a', const [], const [], mon(3));
        expect(await counter(AchievementMetrics.perfectWeeks), 0);
        await hooks.onHabitsLoaded('a', const [], dailyWeek(3), mon(4));
        expect(await counter(AchievementMetrics.perfectWeeks), 1);
      });

      test('weeks missed while away are caught up', () async {
        await hooks.onHabitsLoaded('a', const [], const [], mon(0));
        await hooks.onHabitsLoaded(
            'a',
            const [],
            [...dailyWeek(1), ...dailyWeek(2), ...dailyWeek(3, missed: 0)],
            mon(4));
        expect(await counter(AchievementMetrics.perfectWeeks), 2);
      });
    });
  });
}
