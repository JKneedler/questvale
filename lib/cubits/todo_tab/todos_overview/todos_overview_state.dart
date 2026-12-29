import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/tag.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/services/habit_service.dart';
import 'package:questvale/helpers/clock.dart';

enum TodoFilter {
  none,
  today,
  thisWeek,
  all,
  completed,
  byTag,
  byPriority;

  String get name {
    switch (this) {
      case TodoFilter.none:
        return 'None';
      case TodoFilter.today:
        return 'Today';
      case TodoFilter.thisWeek:
        return 'This Week';
      case TodoFilter.all:
        return 'All';
      case TodoFilter.completed:
        return 'Completed';
      case TodoFilter.byTag:
        return 'By Tag';
      case TodoFilter.byPriority:
        return 'By Priority';
    }
  }
}

enum TodoSort {
  dueDate,
  priority,
  difficulty,
  alphabetical;

  String get name {
    switch (this) {
      case TodoSort.dueDate:
        return 'Due Date';
      case TodoSort.priority:
        return 'Priority';
      case TodoSort.difficulty:
        return 'Difficulty';
      case TodoSort.alphabetical:
        return 'Alphabetical';
    }
  }
}

enum TodosViewMode { list, calendar }

class TodosOverviewState extends Equatable {
  final Character? character;
  final CharacterStats? characterStats;
  // Null for non-Mage characters — see PlayerState.mageMotes for why this
  // isn't a generic class-resource field.
  final MageMotes? mageMotes;
  // Null for non-Warrior characters.
  final WarriorRage? warriorRage;
  // Null for non-Rogue characters.
  final RogueShadow? rogueShadow;
  final List<Todo> todos;
  final List<Tag> availableTags;
  final TodoFilter filter;
  final Tag? filterTag;
  final PriorityLevel? filterPriority;
  final TodoSort sort;
  final TodosViewMode viewMode;

  // Null when the character has no in-progress quest/encounter — reflects
  // the real quest/encounter repositories, not a placeholder.
  final Encounter? activeEncounter;
  final QuestZone? activeQuestZone;

  // Real, live enemy-attack timers for the current encounter, keyed by
  // Enemy.id — reconciled on every load in TodosOverviewCubit.loadCharacter.
  // Empty (not just absent) when not in combat.
  final Map<String, ScheduledTimer> enemyAttackTimers;

  // Real skill-cooldown timers for the current encounter, keyed by skill id
  // (BaseActiveSkill.id / SkillData.id) — loaded alongside enemyAttackTimers
  // in TodosOverviewCubit.loadCharacter. Empty when not in combat — see
  // CombatService.buildCooldownTimer's doc comment: a cooldown timer is
  // scoped to the encounter it was armed in, so it's cleared along with
  // that encounter's other timers once the encounter ends.
  final Map<String, ScheduledTimer> skillCooldowns;

  // Total HP just lost to enemy attacks resolved by the most recent
  // loadCharacter() call — null when that call resolved no attacks. A
  // BlocListener uses this to fire a one-shot damage-taken toast; it's not
  // "current damage state" so much as an event riding along on this emit.
  final int? lastEnemyDamageTaken;

  // The player's Shield right now (0: none), drawn on the health bars.
  final int playerShield;

  const TodosOverviewState({
    this.character,
    this.characterStats,
    this.mageMotes,
    this.warriorRage,
    this.rogueShadow,
    this.todos = const [],
    this.availableTags = const [],
    this.filter = TodoFilter.today,
    this.filterTag,
    this.filterPriority,
    this.sort = TodoSort.dueDate,
    this.viewMode = TodosViewMode.list,
    this.activeEncounter,
    this.activeQuestZone,
    this.enemyAttackTimers = const {},
    this.skillCooldowns = const {},
    this.lastEnemyDamageTaken,
    this.playerShield = 0,
  });

  TodosOverviewState copyWith({
    Character? character,
    CharacterStats? characterStats,
    MageMotes? mageMotes,
    WarriorRage? warriorRage,
    RogueShadow? rogueShadow,
    List<Todo>? todos,
    List<Tag>? availableTags,
    TodoSort? sort,
    TodosViewMode? viewMode,
  }) {
    return TodosOverviewState(
      character: character ?? this.character,
      characterStats: characterStats ?? this.characterStats,
      mageMotes: mageMotes ?? this.mageMotes,
      warriorRage: warriorRage ?? this.warriorRage,
      rogueShadow: rogueShadow ?? this.rogueShadow,
      todos: todos ?? this.todos,
      availableTags: availableTags ?? this.availableTags,
      filter: filter,
      filterTag: filterTag,
      filterPriority: filterPriority,
      sort: sort ?? this.sort,
      viewMode: viewMode ?? this.viewMode,
      activeEncounter: activeEncounter,
      activeQuestZone: activeQuestZone,
      enemyAttackTimers: enemyAttackTimers,
      skillCooldowns: skillCooldowns,
      lastEnemyDamageTaken: lastEnemyDamageTaken,
      playerShield: playerShield,
    );
  }

  // Real check: mirrors the encounter-in-progress logic quest_encounter_cubit
  // already uses (combat-type encounter that hasn't been completed yet).
  bool get isInActiveCombat =>
      activeEncounter != null &&
      activeEncounter!.completedAt == null &&
      activeEncounter!.encounterType.isCombatEncounter();

  EnemyData? enemyDataFor(Enemy enemy) => activeQuestZone?.dataFor(enemy);

  ScheduledTimer? attackTimerFor(Enemy enemy) => enemyAttackTimers[enemy.id];

  ScheduledTimer? skillCooldownFor(String skillId) => skillCooldowns[skillId];

  // "Today" (the default) and "This Week" are scoped by due date, and
  // completing an item only dims it in place (vault: Tasks & Habits, Main
  // List View). A finished Task stays until the next habit-day rollover
  // (2am) after it was ticked, then drops off. Habits and undated items are
  // always current, and an open Task that's overdue stays in view until
  // it's done.
  List<Todo> get visibleTodos => visibleTodosAt(Clock.now());

  List<Todo> visibleTodosAt(DateTime now) {
    final startOfToday = DateTime(now.year, now.month, now.day);
    final endOfToday = startOfToday.add(const Duration(days: 1));
    final endOfWeek = startOfToday.add(const Duration(days: 7));
    final startOfHabitDay = HabitService.startOfPeriodContaining(now);

    // A finished Task only lingers through the habit day it was ticked in.
    bool finishedBeforeToday(Todo todo) =>
        !todo.isHabit &&
        todo.isCompleted &&
        (todo.completedAt == null ||
            todo.completedAt!.isBefore(startOfHabitDay));

    bool isDueWithin(Todo todo, DateTime start, DateTime end) {
      if (todo.isHabit) {
        // A weekly habit with specific weekdays selected only shows on
        // its actual occurrence days — but only under a single-day
        // window ("Today"). currentPeriodStart is the CURRENT (possibly
        // already-past-but-not-yet-elapsed) occurrence, so comparing it
        // against a week-long window here would incorrectly hide the
        // habit for the rest of the week the moment its day passes;
        // "This Week" instead keeps today's original always-visible
        // behavior for every habit configuration.
        final isSingleDayWindow = end.difference(start).inDays <= 1;
        if (isSingleDayWindow &&
            todo.timeframe == HabitTimeframe.weekly &&
            todo.repeatWeekdays.isNotEmpty) {
          final periodStart = todo.currentPeriodStart;
          if (periodStart == null) return true;
          return !periodStart.isBefore(start) && periodStart.isBefore(end);
        }
        return true;
      }
      if (finishedBeforeToday(todo)) return false;
      if (todo.dueDate == null) return true;
      // Anything due before the window's end counts, overdue included:
      // an open overdue Task stays until it's done, and one ticked today
      // stays (dimmed) until the rollover like any other.
      return todo.dueDate!.isBefore(end);
    }

    Iterable<Todo> filtered;
    switch (filter) {
      case TodoFilter.none:
        filtered = todos.where((t) => !t.isCompleted);
        break;
      case TodoFilter.today:
        filtered = todos.where((t) => isDueWithin(t, startOfToday, endOfToday));
        break;
      case TodoFilter.thisWeek:
        filtered = todos.where((t) => isDueWithin(t, startOfToday, endOfWeek));
        break;
      case TodoFilter.all:
        filtered = todos;
        break;
      case TodoFilter.completed:
        filtered = todos.where((t) => t.isCompleted);
        break;
      case TodoFilter.byTag:
        filtered = filterTag == null
            ? todos
            : todos.where((t) => t.tags
                .any((tag) => tag.characterTagId == filterTag!.characterTagId));
        break;
      case TodoFilter.byPriority:
        filtered = filterPriority == null
            ? todos
            : todos.where((t) => t.priority == filterPriority);
        break;
    }

    final result = filtered.toList();
    switch (sort) {
      case TodoSort.dueDate:
        result.sort((a, b) {
          if (a.dueDate == null && b.dueDate == null) return 0;
          if (a.dueDate == null) return 1;
          if (b.dueDate == null) return -1;
          return a.dueDate!.compareTo(b.dueDate!);
        });
        break;
      case TodoSort.priority:
        result.sort((a, b) => b.priority.index.compareTo(a.priority.index));
        break;
      case TodoSort.difficulty:
        result.sort((a, b) => b.difficulty.index.compareTo(a.difficulty.index));
        break;
      case TodoSort.alphabetical:
        result.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
    }
    return result;
  }

  @override
  List<Object?> get props => [
        todos,
        availableTags,
        character ?? '',
        characterStats,
        mageMotes,
        warriorRage,
        rogueShadow,
        filter,
        filterTag,
        filterPriority,
        sort,
        viewMode,
        activeEncounter,
        activeQuestZone,
        enemyAttackTimers,
        skillCooldowns,
        lastEnemyDamageTaken,
        playerShield,
      ];
}
