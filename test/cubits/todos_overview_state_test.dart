import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_state.dart';
import 'package:questvale/data/models/todo.dart';

Todo _task(
  String id, {
  DateTime? dueDate,
  bool isCompleted = false,
  DateTime? completedAt,
}) =>
    Todo(
      id: id,
      characterId: 'c',
      name: id,
      description: '',
      isCompleted: isCompleted,
      difficulty: DifficultyLevel.easy,
      priority: PriorityLevel.noPriority,
      dueDate: dueDate,
      hasTime: false,
      tags: const [],
      reminders: const [],
      completedAt: completedAt,
    );

List<String> _visible(List<Todo> todos, DateTime now,
        {TodoFilter filter = TodoFilter.today}) =>
    TodosOverviewState(todos: todos, filter: filter)
        .visibleTodosAt(now)
        .map((t) => t.id)
        .toList();

void main() {
  // 3pm on a Wednesday; the habit day started at 2am.
  final now = DateTime(2026, 12, 23, 15);

  test('the list opens on Today', () {
    expect(const TodosOverviewState().filter, TodoFilter.today);
  });

  group('Today', () {
    test('keeps a Task ticked today, dimmed, until the rollover', () {
      final todos = [
        _task('ticked-today',
            isCompleted: true, completedAt: DateTime(2026, 12, 23, 9)),
        _task('ticked-before-2am',
            isCompleted: true, completedAt: DateTime(2026, 12, 23, 1)),
        _task('ticked-yesterday',
            isCompleted: true, completedAt: DateTime(2026, 12, 22, 20)),
        // Finished before completion dates were stored.
        _task('no-date', isCompleted: true),
      ];
      expect(_visible(todos, now), ['ticked-today']);
    });

    test('a Task ticked before 2am still shows until 2am', () {
      final ticked = _task('late-night',
          isCompleted: true, completedAt: DateTime(2026, 12, 23, 0, 30));
      expect(_visible([ticked], DateTime(2026, 12, 23, 1, 30)), ['late-night']);
      expect(_visible([ticked], DateTime(2026, 12, 23, 2, 30)), isEmpty);
    });

    test('shows open overdue, due-today and undated Tasks, not later ones', () {
      final todos = [
        _task('overdue', dueDate: DateTime(2026, 12, 20)),
        _task('today', dueDate: DateTime(2026, 12, 23, 18)),
        _task('undated'),
        _task('tomorrow', dueDate: DateTime(2026, 12, 24, 9)),
      ];
      expect(_visible(todos, now), ['overdue', 'today', 'undated']);
    });

    test('an overdue Task ticked today stays until the rollover', () {
      final todo = _task('overdue-done',
          dueDate: DateTime(2026, 12, 20),
          isCompleted: true,
          completedAt: DateTime(2026, 12, 23, 10));
      expect(_visible([todo], now), ['overdue-done']);
    });
  });

  test('To Do still hides every finished Task', () {
    final todos = [
      _task('open'),
      _task('ticked-today',
          isCompleted: true, completedAt: DateTime(2026, 12, 23, 9)),
    ];
    expect(_visible(todos, now, filter: TodoFilter.none), ['open']);
  });
}
