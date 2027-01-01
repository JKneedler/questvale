import 'package:questvale/combat_events/combat_events.dart';
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_state.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/todo_reminder.dart';
import 'package:questvale/data/models/tag.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/status_effect_repository.dart';
import 'package:questvale/data/repositories/todo_repository.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_shield_bar.dart';
import 'package:questvale/services/potion_service.dart';
import 'package:questvale/services/ap_reward_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/habit_service.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/real_world_achievements.dart';
import 'package:questvale/services/notification_service.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/reconcile_queue.dart';

class TodosOverviewCubit extends Cubit<TodosOverviewState> {
  final TodoRepository todoRepository;
  final CharacterRepository characterRepository;
  final QuestRepository questRepository;
  final EncounterRepository encounterRepository;
  final GameData gameData;
  final PlayerCubit playerCubit;
  final EnemyAttackSchedulingService enemyAttackSchedulingService;
  late final HabitService habitService;
  late final ApRewardService apRewardService;
  late final RealWorldAchievements achievements;

  TodosOverviewCubit(
      this.todoRepository,
      this.characterRepository,
      this.questRepository,
      this.encounterRepository,
      this.gameData,
      this.playerCubit,
      this.enemyAttackSchedulingService)
      : super(const TodosOverviewState()) {
    habitService = HabitService();
    apRewardService = ApRewardService(gameData: gameData);
    achievements = RealWorldAchievements(
        AchievementService.forGame(characterRepository.db, gameData));
    _skipSubscription = Clock.skips.listen((_) => loadCharacter());
    loadCharacter();
  }

  StreamSubscription<Duration>? _skipSubscription;

  @override
  Future<void> close() {
    _skipSubscription?.cancel();
    return super.close();
  }

  // Reconciles the quest's enemies, so it queues behind any other pass.
  Future<void> loadCharacter() => ReconcileQueue.run(_loadCharacter);

  Future<void> _loadCharacter() async {
    if (isClosed) return;
    final character = (await characterRepository.getActiveCharacter())!;
    var stats = await characterRepository.getCharacterStats(character.id);
    final mageMotes = character.characterClass == CharacterClass.mage
        ? await characterRepository.getMageMotes(character.id)
        : null;
    var todos = await todoRepository.getTodosByCharacterId(character.id);
    final ended = <EndedPeriod>[];
    todos = await Future.wait(
        todos.map((todo) => _advanceHabitPeriodIfNeeded(todo, ended)));
    todos = await Future.wait(todos.map(_rescheduleHabitReminders));

    // Stats tracking: longest streak ever achieved across all habits, kept
    // in sync whenever a period rollover changes a streak.
    final bestStreak = todos.fold<int>(0,
        (best, todo) => todo.currentStreak > best ? todo.currentStreak : best);
    if (bestStreak > stats.longestStreakAchieved) {
      stats = stats.copyWith(longestStreakAchieved: bestStreak);
      await characterRepository.updateCharacterStats(stats);
    }

    // Achievements: streaks in days, and any week that's now over.
    await achievements.onHabitsLoaded(character.id, todos, ended, Clock.now());

    final availableTags =
        await characterRepository.getCharacterTags(character.id);

    final quest = await questRepository.getQuest(character.id);
    final encounter = quest != null && quest.completedAt == null
        ? await encounterRepository.getEncounterByQuestId(quest.id)
        : null;
    final questZone = quest != null ? gameData.zoneById(quest.zoneId) : null;

    // Reconcile any enemy attacks that came due while the app wasn't open —
    // same "checked on every load" idiom as _advanceHabitPeriodIfNeeded
    // above, rather than a dedicated app-lifecycle/background-timer hook.
    var reconciledCharacter = character;
    Map<String, ScheduledTimer> attackTimers = const {};
    Map<String, ScheduledTimer> skillCooldowns = const {};
    int? damageTaken;
    if (encounter != null &&
        encounter.completedAt == null &&
        encounter.encounterType.isCombatEncounter()) {
      // Built locally from `character` (just fetched above) rather than
      // read off playerCubit.state — that state may not have finished its
      // own first async load yet, and this avoids the race entirely.
      final playerCombatStats = PlayerCombatStats(
        playerLevel: character.level,
        characterClass: character.characterClass,
        equipments: character.equippedEquipmentList,
        passiveModifiers:
            playerCubit.skillService.passiveModifiersFor(character),
        potionBonuses: await PotionService(db: characterRepository.db)
            .bonusesFor(character.id),
      );
      final reconciliation = await enemyAttackSchedulingService.reconcile(
        encounter: encounter,
        character: reconciledCharacter,
        playerCombatStats: playerCombatStats,
        enemyDataFor: (enemy) => questZone?.dataFor(enemy),
        zoneTier: questZone?.tier ?? 1,
        zoneModifierId: questZone?.modifier?.id,
        hooks: playerCubit.skillService
            .combatHooksFor(reconciledCharacter, playerCombatStats),
      );
      reconciledCharacter = reconciliation.character;
      attackTimers = reconciliation.attackTimersByEnemyId;
      // What resolved while away is kept for the fight's recap.
      await CombatEvents.flush(enemyAttackSchedulingService.db);
      damageTaken = reconciliation.totalDamageDealt > 0
          ? reconciliation.totalDamageDealt
          : null;

      // The character's skill cooldowns, keyed by skill id — read the same
      // way CombatService.castSkill checks them (per character, from any
      // encounter), so what's shown matches what's enforced.
      skillCooldowns = await enemyAttackSchedulingService
          .scheduledTimerRepository
          .getSkillCooldownsForCharacter(character.id);
    }

    // Read after the reconcile: hits taken while away fill the Rage bar.
    final warriorRage = character.characterClass == CharacterClass.warrior
        ? await characterRepository.getWarriorRage(character.id)
        : null;
    final rogueShadow = character.characterClass == CharacterClass.rogue
        ? await characterRepository.getRogueShadow(character.id)
        : null;

    // The Shield after the reconcile (hits while away may have eaten it).
    final playerShield = shieldIn(
        await StatusEffectRepository(db: characterRepository.db)
            .getInstancesForOwner(character.id));

    if (!isClosed) {
      emit(
        TodosOverviewState(
          character: reconciledCharacter,
          characterStats: stats,
          mageMotes: mageMotes,
          warriorRage: warriorRage,
          rogueShadow: rogueShadow,
          todos: todos,
          availableTags: availableTags
              .map((tag) => Tag(
                    characterTagId: tag.id,
                    name: tag.name,
                  ))
              .toList(),
          filter: state.filter,
          filterTag: state.filterTag,
          filterPriority: state.filterPriority,
          sort: state.sort,
          viewMode: state.viewMode,
          activeEncounter: encounter,
          activeQuestZone: questZone,
          enemyAttackTimers: attackTimers,
          skillCooldowns: skillCooldowns,
          lastEnemyDamageTaken: damageTaken,
          playerShield: playerShield,
        ),
      );
    }
  }

  // Checked on every load rather than on a timer/background job — cheap,
  // idempotent (no-ops if no period has elapsed), and keeps streaks correct
  // even if the app wasn't opened during the period boundary.
  Future<Todo> _advanceHabitPeriodIfNeeded(
      Todo todo, List<EndedPeriod> ended) async {
    final updated = habitService.advancePeriodsIfNeeded(todo,
        onPeriodEnded: (start, end, done) =>
            ended.add(EndedPeriod(todo.timeframe!, start, end, done)));
    if (identical(updated, todo)) return todo;
    await todoRepository.updateTodo(updated);
    return updated;
  }

  // A notification is scheduled once per reminder, so a habit reminder
  // that has already fired (or was set for a time already past) is moved
  // to its next period here and scheduled again. Same checked-on-every-
  // load idiom as _advanceHabitPeriodIfNeeded. Rescheduling under the same
  // reminder id replaces any notification still pending for it.
  Future<Todo> _rescheduleHabitReminders(Todo todo) async {
    if (!todo.isHabit || todo.reminders.isEmpty) return todo;
    final now = Clock.now();
    var changed = false;
    final reminders = <TodoReminder>[];
    for (final reminder in todo.reminders) {
      if (reminder.dateTime.isAfter(now)) {
        reminders.add(reminder);
        continue;
      }
      final next = habitService.nextReminderTime(todo, reminder, now: now);
      if (next == null) {
        reminders.add(reminder);
        continue;
      }
      final moved = TodoReminder(
        id: reminder.id,
        todoId: reminder.todoId,
        dateTime: next,
        reminderType: reminder.reminderType,
      );
      await todoRepository.updateReminder(moved);
      await NotificationService().scheduleReminder(moved, title: todo.name);
      reminders.add(moved);
      changed = true;
    }
    return changed ? todo.copyWith(reminders: reminders) : todo;
  }

  // Tasks stay freely completable/uncompletable — they just only ever earn
  // AP once (completionAwarded latches true and never resets for a
  // one-time Task), and only ever count once in Statistics
  // (completionCounted, same shape).
  Future<ApGrant> toggleCompletion(Todo todo) async {
    final isCompleting = !todo.isCompleted;

    bool completionAwarded = todo.completionAwarded;
    bool completionCounted = todo.completionCounted;
    ApGrant apEarned = ApGrant.none;
    if (isCompleting) {
      if (!todo.completionCounted && await _countCompletion(todo)) {
        completionCounted = true;
      }
      if (!todo.completionAwarded) {
        apEarned = await _grantCompletionAp(todo.difficulty, isHabit: false);
        if (apEarned.amount > 0 || apEarned.bankFull) completionAwarded = true;
      }
    }

    await todoRepository.updateTodo(
      todo.copyWith(
          isCompleted: isCompleting,
          completedAt: isCompleting ? Clock.now() : null,
          clearCompletedAt: !isCompleting,
          completionAwarded: completionAwarded,
          completionCounted: completionCounted),
    );
    await playerCubit.loadCharacter();
    await loadCharacter();
    return apEarned;
  }

  Future<ApGrant> completeHabitOnce(Todo todo) async {
    final result = habitService.completeOnce(todo);
    if (!result.isNewCompletion) {
      await todoRepository.updateTodo(result.updated);
      await loadCharacter();
      return ApGrant.none;
    }

    // Multi-check habits earn AP and a Statistics count every tap by design
    // (each one is a genuinely new completion). Single-check habits toggle
    // like a Task, so they get the same "only the first time" guards.
    final multi = todo.allowsMultipleCompletions;
    bool completionAwarded = result.updated.completionAwarded;
    bool completionCounted = result.updated.completionCounted;
    if ((multi || !todo.completionCounted) && await _countCompletion(todo)) {
      if (!multi) completionCounted = true;
    }
    ApGrant apEarned = ApGrant.none;
    if (multi || !todo.completionAwarded) {
      apEarned = await _grantCompletionAp(todo.difficulty, isHabit: true);
      if ((apEarned.amount > 0 || apEarned.bankFull) && !multi) {
        completionAwarded = true;
      }
    }

    await todoRepository.updateTodo(result.updated.copyWith(
      completionAwarded: completionAwarded,
      completionCounted: completionCounted,
    ));
    await playerCubit.loadCharacter();
    await loadCharacter();
    return apEarned;
  }

  // Every completion counts toward CharacterStats.totalCompleted, whether
  // or not it earns AP (outside combat, past the daily cap). Callers gate
  // repeat calls behind completionCounted so re-toggling can't inflate it.
  // Returns whether it was counted (false only before stats have loaded).
  // Each counted completion also feeds the real-world achievements.
  Future<bool> _countCompletion(Todo todo) async {
    final stats = state.characterStats;
    if (stats == null) return false;
    await characterRepository.updateCharacterStats(
      stats.copyWith(totalCompleted: stats.totalCompleted + 1),
    );
    await achievements.onCompletion(stats.characterId, todo, Clock.now());
    return true;
  }

  // Grants AP, subject to the daily earning cap and then the AP holding cap
  // (vault: Quests/Action Points.md). Returns what actually landed in the
  // bank, and whether some was lost to a full bank: nothing if the daily
  // cap blocks it or the character isn't in combat (no AP outside combat,
  // regardless of what the caller's own UI already confirmed with the
  // player), so callers can decide whether to latch completionAwarded and
  // what feedback to show. Only AP that landed counts toward the daily
  // allowance. Callers reload PlayerCubit afterwards — it holds its own
  // in-memory Character copy (used e.g. by world_tab's combat AP display).
  Future<ApGrant> _grantCompletionAp(DifficultyLevel difficulty,
      {required bool isHabit}) async {
    final character = state.character;
    if (character == null) return ApGrant.none;
    if (!state.isInActiveCombat) return ApGrant.none;

    final dailyEarned = apRewardService.currentDailyEarned(character);
    final rawAmount = apRewardService.apForCompletion(difficulty, isHabit);
    final afterDailyCap = apRewardService.applyDailyCap(dailyEarned, rawAmount);
    if (afterDailyCap <= 0) return ApGrant.none;
    final grant =
        apRewardService.applyHoldingCap(character.actionPoints, afterDailyCap);
    if (grant.amount <= 0) return grant;

    final today = Clock.now();
    await characterRepository.updateCharacter(character.copyWith(
      actionPoints: character.actionPoints + grant.amount,
      dailyApEarned: dailyEarned + grant.amount,
      dailyApEarnedDate: DateTime(today.year, today.month, today.day),
    ));
    return grant;
  }

  Future<void> deleteTodo(Todo todo) async {
    await todoRepository.deleteTodo(todo);
    for (final reminder in todo.reminders) {
      await NotificationService().cancelReminder(reminder.id);
    }
    await loadCharacter();
  }

  void setFilter(TodoFilter filter, {Tag? tag, PriorityLevel? priority}) {
    // Built directly (copyWith keeps the filter) but carrying every other
    // field over, so the status card's motes and timers don't blank out
    // until the next reload.
    emit(TodosOverviewState(
      character: state.character,
      characterStats: state.characterStats,
      mageMotes: state.mageMotes,
      warriorRage: state.warriorRage,
      rogueShadow: state.rogueShadow,
      todos: state.todos,
      availableTags: state.availableTags,
      filter: filter,
      filterTag: filter == TodoFilter.byTag ? tag : null,
      filterPriority: filter == TodoFilter.byPriority ? priority : null,
      sort: state.sort,
      viewMode: state.viewMode,
      activeEncounter: state.activeEncounter,
      activeQuestZone: state.activeQuestZone,
      enemyAttackTimers: state.enemyAttackTimers,
      skillCooldowns: state.skillCooldowns,
    ));
  }

  Future<void> toggleCombatStatusCardExpanded() async {
    final character = state.character;
    if (character == null) return;
    final updated = await characterRepository.updateCharacter(
      character.copyWith(
        combatStatusCardExpanded: !character.combatStatusCardExpanded,
      ),
    );
    if (!isClosed) {
      emit(state.copyWith(character: updated));
    }
  }

  void setSort(TodoSort sort) {
    emit(state.copyWith(sort: sort));
  }

  void setViewMode(TodosViewMode viewMode) {
    emit(state.copyWith(viewMode: viewMode));
  }
}
