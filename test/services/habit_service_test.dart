import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/todo_reminder.dart';
import 'package:questvale/services/habit_service.dart';

Todo _habit({
  required DateTime currentPeriodStart,
  HabitTimeframe timeframe = HabitTimeframe.daily,
  bool isHabit = true,
}) {
  return Todo(
    id: 'todo-1',
    characterId: 'character-1',
    name: 'Stretch',
    description: '',
    isCompleted: false,
    difficulty: DifficultyLevel.easy,
    priority: PriorityLevel.noPriority,
    dueDate: null,
    hasTime: true,
    tags: const [],
    reminders: const [],
    isHabit: isHabit,
    timeframe: isHabit ? timeframe : null,
    currentPeriodStart: isHabit ? currentPeriodStart : null,
  );
}

TodoReminder _reminder(DateTime dateTime, ReminderType type) => TodoReminder(
    id: 'r-1', todoId: 'todo-1', dateTime: dateTime, reminderType: type);

void main() {
  final service = HabitService();

  group('nextReminderTime', () {
    test('a daily reminder that already fired today moves to tomorrow', () {
      final todo = _habit(currentPeriodStart: DateTime(2026, 3, 10, 2));
      final reminder =
          _reminder(DateTime(2026, 3, 10, 9), ReminderType.atTimeWithTime);
      final next = service.nextReminderTime(todo, reminder,
          now: DateTime(2026, 3, 10, 12));
      expect(next, DateTime(2026, 3, 11, 9));
    });

    test('a reminder still ahead today stays today', () {
      final todo = _habit(currentPeriodStart: DateTime(2026, 3, 10, 2));
      // Set days ago, at 18:00; the habit's period has since advanced.
      final reminder =
          _reminder(DateTime(2026, 3, 7, 18), ReminderType.atTimeWithTime);
      final next = service.nextReminderTime(todo, reminder,
          now: DateTime(2026, 3, 10, 12));
      expect(next, DateTime(2026, 3, 10, 18));
    });

    test('keeps its offset before the due time', () {
      final todo = _habit(currentPeriodStart: DateTime(2026, 3, 10, 2));
      // Due at 09:00, reminds an hour before.
      final reminder = _reminder(
          DateTime(2026, 3, 10, 8), ReminderType.oneHourBeforeWithTime);
      final next = service.nextReminderTime(todo, reminder,
          now: DateTime(2026, 3, 10, 12));
      expect(next, DateTime(2026, 3, 11, 8));
    });

    test('a weekly habit moves a week ahead', () {
      final todo = _habit(
          currentPeriodStart: DateTime(2026, 3, 10, 2),
          timeframe: HabitTimeframe.weekly);
      final reminder =
          _reminder(DateTime(2026, 3, 10, 9), ReminderType.atTimeWithTime);
      final next = service.nextReminderTime(todo, reminder,
          now: DateTime(2026, 3, 10, 12));
      expect(next, DateTime(2026, 3, 17, 9));
    });

    test('nothing for a one-time task', () {
      final todo =
          _habit(currentPeriodStart: DateTime(2026, 3, 10, 2), isHabit: false);
      final reminder =
          _reminder(DateTime(2026, 3, 10, 9), ReminderType.atTimeWithTime);
      expect(
          service.nextReminderTime(todo, reminder,
              now: DateTime(2026, 3, 10, 12)),
          isNull);
    });
  });
}
