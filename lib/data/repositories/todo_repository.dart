import 'package:questvale/data/models/character_tag.dart';
import 'package:questvale/data/models/tag.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/todo_reminder.dart';
import 'package:questvale/data/models/todo_tag.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class TodoRepository {
  final Database db;

  TodoRepository({required this.db});

  // GET all todos
  Future<List<Todo>> getTodosByCharacterId(String characterId) async {
    final List<Map<String, dynamic>> maps = await db.query(Todo.todoTableName,
        where: '${Todo.characterIdColumnName} = ?', whereArgs: [characterId]);
    final todos = await Future.wait(
      maps.map((map) => _getTodoFromMap(map)),
    );
    return todos;
  }

  // GET todo by id
  Future<Todo> getTodoById(String id) async {
    final todos = await db.query(Todo.todoTableName,
        where: '${Todo.idColumnName} = ?', whereArgs: [id], limit: 1);
    final todo = await _getTodoFromMap(todos[0]);
    return todo;
  }

  // UPDATE todo
  // Also reconciles reminders and tags (replace-all) — the edit flow always
  // rebuilds its full reminders/tags lists from scratch, so this was
  // previously a silent no-op for reminder/tag changes made via editing.
  Future<void> updateTodo(Todo updateTodo) async {
    await db.update(Todo.todoTableName, updateTodo.toMap(),
        where: '${Todo.idColumnName} = ?', whereArgs: [updateTodo.id]);

    await db.delete(TodoReminder.todoReminderTableName,
        where: '${TodoReminder.todoIdColumnName} = ?',
        whereArgs: [updateTodo.id]);
    for (final reminder in updateTodo.reminders) {
      await db.insert(TodoReminder.todoReminderTableName, reminder.toMap());
    }

    await db.delete(TodoTag.todoTagTableName,
        where: '${TodoTag.todoIdColumnName} = ?', whereArgs: [updateTodo.id]);
    for (final tag in updateTodo.tags) {
      await db.insert(
        TodoTag.todoTagTableName,
        {
          TodoTag.idColumnName: const Uuid().v4(),
          TodoTag.todoIdColumnName: updateTodo.id,
          TodoTag.characterTagIdColumnName: tag.characterTagId,
        },
      );
    }
  }

  // DELETE todo
  Future<void> deleteTodo(Todo todoToDelete) async {
    await db.delete(
      Todo.todoTableName,
      where: '${Todo.idColumnName} = ?',
      whereArgs: [todoToDelete.id],
    );
  }

  // DELETE ALL TODOS FOR CHARACTER
  // Also cleans up TodoTags/TodoReminders for those todos — deleteTodo
  // above only removes the Todos row itself, which would otherwise leave
  // orphaned join/reminder rows behind for every deleted todo.
  Future<void> deleteAllTodosForCharacter(String characterId) async {
    final todoMaps = await db.query(Todo.todoTableName,
        where: '${Todo.characterIdColumnName} = ?', whereArgs: [characterId]);
    final todoIds =
        todoMaps.map((map) => map[Todo.idColumnName] as String).toList();
    if (todoIds.isEmpty) return;
    final placeholders = List.filled(todoIds.length, '?').join(',');
    await db.delete(TodoReminder.todoReminderTableName,
        where: '${TodoReminder.todoIdColumnName} IN ($placeholders)',
        whereArgs: todoIds);
    await db.delete(TodoTag.todoTagTableName,
        where: '${TodoTag.todoIdColumnName} IN ($placeholders)',
        whereArgs: todoIds);
    await db.delete(Todo.todoTableName,
        where: '${Todo.characterIdColumnName} = ?', whereArgs: [characterId]);
  }

  // INSERT todo
  Future<void> createTodo(Todo todo) async {
    await db.insert(
      Todo.todoTableName,
      todo.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    for (final tag in todo.tags) {
      await db.insert(
        TodoTag.todoTagTableName,
        {
          TodoTag.idColumnName: const Uuid().v4(),
          TodoTag.todoIdColumnName: todo.id,
          TodoTag.characterTagIdColumnName: tag.characterTagId,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final reminder in todo.reminders) {
      await db.insert(
        TodoReminder.todoReminderTableName,
        reminder.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  // GET todo from map
  Future<Todo> _getTodoFromMap(Map<String, dynamic> map) async {
    final tags = await _getTagsForTodo(map[Todo.idColumnName] as String);
    final reminders =
        await _getRemindersForTodo(map[Todo.idColumnName] as String);
    return Todo(
      id: map[Todo.idColumnName] as String,
      characterId: map[Todo.characterIdColumnName] as String,
      name: map[Todo.nameColumnName] as String,
      description: map[Todo.descriptionColumnName] as String,
      difficulty: DifficultyLevel.values[map[Todo.difficultyColumnName] as int],
      priority: PriorityLevel.values[map[Todo.priorityColumnName] as int],
      dueDate: map[Todo.dueDateColumnName] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              map[Todo.dueDateColumnName] as int)
          : null,
      hasTime: map[Todo.hasTimeColumnName] == 1,
      isCompleted: map[Todo.isCompletedColumnName] == 1,
      tags: tags,
      reminders: reminders,
      isHabit: map[Todo.isHabitColumnName] == 1,
      timeframe: map[Todo.timeframeColumnName] != null
          ? HabitTimeframe.values[map[Todo.timeframeColumnName] as int]
          : null,
      allowsMultipleCompletions:
          map[Todo.allowsMultipleCompletionsColumnName] == 1,
      completionsInCurrentPeriod:
          map[Todo.completionsInCurrentPeriodColumnName] as int? ?? 0,
      currentStreak: map[Todo.currentStreakColumnName] as int? ?? 0,
      currentPeriodStart: map[Todo.currentPeriodStartColumnName] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              map[Todo.currentPeriodStartColumnName] as int)
          : null,
      completionAwarded: map[Todo.completionAwardedColumnName] == 1,
      completionCounted: map[Todo.completionCountedColumnName] == 1,
      repeatInterval: map[Todo.repeatIntervalColumnName] as int? ?? 1,
      repeatWeekdays: Todo.bitmaskToWeekdays(
          map[Todo.repeatWeekdaysColumnName] as int? ?? 0),
      monthlyRepeatMode: map[Todo.monthlyRepeatModeColumnName] != null
          ? MonthlyRepeatMode
              .values[map[Todo.monthlyRepeatModeColumnName] as int]
          : MonthlyRepeatMode.dayOfMonth,
      completedAt: map[Todo.completedAtColumnName] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              map[Todo.completedAtColumnName] as int)
          : null,
    );
  }

  // GET tags for todo
  Future<List<Tag>> _getTagsForTodo(String id) async {
    // Get TodoTags
    final todoTagsMaps = await db.query(TodoTag.todoTagTableName,
        where: '${TodoTag.todoIdColumnName} = ?', whereArgs: [id]);
    final todoTags = todoTagsMaps.map(
      (map) => TodoTag(
        id: map[TodoTag.idColumnName] as String,
        todoId: map[TodoTag.todoIdColumnName] as String,
        characterTagId: map[TodoTag.characterTagIdColumnName] as String,
      ),
    );

    // Get Tags from CharacterTags
    final characterTagsMaps = await db.query(CharacterTag.characterTagTableName,
        where:
            '${CharacterTag.idColumnName} IN (${List.filled(todoTags.length, '?').join(',')})',
        whereArgs: todoTags.map((tag) => tag.characterTagId).toList());
    final tags = characterTagsMaps.map(
      (map) => Tag(
        characterTagId: map[CharacterTag.idColumnName] as String,
        name: map[CharacterTag.nameColumnName] as String,
      ),
    );
    return tags.toList();
  }

  // UPDATE reminder
  Future<void> updateReminder(TodoReminder reminder) async {
    await db.update(TodoReminder.todoReminderTableName, reminder.toMap(),
        where: '${TodoReminder.idColumnName} = ?', whereArgs: [reminder.id]);
  }

  // DELETE reminder
  Future<void> deleteReminder(TodoReminder reminder) async {
    await db.delete(TodoReminder.todoReminderTableName,
        where: '${TodoReminder.idColumnName} = ?', whereArgs: [reminder.id]);
  }

  // INSERT reminder
  Future<void> createReminder(TodoReminder reminder) async {
    await db.insert(TodoReminder.todoReminderTableName, reminder.toMap());
  }

  // GET reminder from map
  TodoReminder _getReminderFromMap(Map<String, dynamic> map) {
    return TodoReminder(
      id: map[TodoReminder.idColumnName] as String,
      todoId: map[TodoReminder.todoIdColumnName] as String,
      dateTime: DateTime.fromMillisecondsSinceEpoch(
          map[TodoReminder.dateTimeColumnName] as int),
      reminderType: map[TodoReminder.reminderTypeColumnName] != null
          ? ReminderType.values[map[TodoReminder.reminderTypeColumnName] as int]
          : null,
    );
  }

  // GET reminders for todo
  Future<List<TodoReminder>> _getRemindersForTodo(String todoId) async {
    final reminders = await db.query(TodoReminder.todoReminderTableName,
        where: '${TodoReminder.todoIdColumnName} = ?', whereArgs: [todoId]);
    return reminders.map((map) => _getReminderFromMap(map)).toList();
  }
}
