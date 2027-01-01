import 'package:questvale/services/game_achievements.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'dart:async';
import 'package:questvale/helpers/combat_effect_info.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_event_repository.dart';
import 'package:questvale/cubits/world_tab/questing/combat/floating_numbers.dart';

import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/reconcile_queue.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/combat_events/away_recap.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/potion_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/skill_cooldown_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite/sqflite.dart';

class CombatCubit extends Cubit<CombatState> {
  final String encounterId;
  final QuestZone questZone;
  final PlayerCubit playerCubit;
  late EnemyRepository enemyRepository;
  late ScheduledTimerRepository scheduledTimerRepository;
  late EncounterRepository encounterRepository;
  late CharacterRepository characterRepository;
  late CombatService combatService;
  late EnemyAttackSchedulingService enemyAttackSchedulingService;
  late StatusEffectService statusEffectService;
  late SkillCooldownService skillCooldownService;

  CombatCubit(
      {required this.encounterId,
      required this.questZone,
      required this.playerCubit,
      required Database db})
      : super(CombatState(enemies: [])) {
    enemyRepository = EnemyRepository(db: db);
    scheduledTimerRepository = ScheduledTimerRepository(db: db);
    encounterRepository = EncounterRepository(db: db);
    characterRepository = CharacterRepository(db: db);
    combatService = CombatService(db: db, questZone: questZone);
    enemyAttackSchedulingService = EnemyAttackSchedulingService(db: db)
      ..zoneModifierId = questZone.modifier?.id;
    statusEffectService = StatusEffectService(db: db)
      ..zoneModifierId = questZone.modifier?.id;
    skillCooldownService = SkillCooldownService(db: db);
    init();
  }

  Future<void> init() async {
    _skipSubscription = Clock.skips.listen((_) => reload());
    reload();
  }

  StreamSubscription<Duration>? _skipSubscription;

  @override
  Future<void> close() {
    _skipSubscription?.cancel();
    return super.close();
  }

  // Reloading also reconciles any overdue enemy attack timers (same engine
  // TodosOverviewCubit uses) rather than just re-reading whatever's in the
  // DB — otherwise an attack timer that expires while this page is open
  // would sit frozen at zero forever, since nothing else in this cubit's
  // tree ever resolves it. playerCubit.loadCharacter() keeps the HP/mana
  // bars at the bottom of this page in sync with any damage reconciliation
  // just applied.
  Future<void> reload() => ReconcileQueue.run(_reload);

  Future<void> _reload() async {
    if (isClosed) return;
    var encounter = await encounterRepository.getEncounterById(encounterId);
    final character = (await characterRepository.getActiveCharacter())!;
    // Built locally from `character` (just fetched above) rather than read
    // off playerCubit.state — that state reflects the *previous* reload
    // (playerCubit.loadCharacter() runs after this, further down), so
    // building fresh here avoids reconciling against a stale maxHealth.
    // Passive skill modifiers included, same as PlayerCubit, so max HP
    // here matches the rest of the app.
    final playerCombatStats = PlayerCombatStats(
      playerLevel: character.level,
      characterClass: character.characterClass,
      equipments: character.equippedEquipmentList,
      passiveModifiers: playerCubit.skillService.passiveModifiersFor(character),
      potionBonuses: await PotionService(db: characterRepository.db)
          .bonusesFor(character.id),
    );
    final hooks =
        playerCubit.skillService.combatHooksFor(character, playerCombatStats);
    var reconciliation = await enemyAttackSchedulingService.reconcile(
      encounter: encounter,
      character: character,
      playerCombatStats: playerCombatStats,
      enemyDataFor: questZone.dataFor,
      zoneTier: questZone.tier,
      hooks: hooks,
      zoneModifierId: questZone.modifier?.id,
    );
    // Own reconcile pass for Burn ticks/Slow expiry — a separate call
    // rather than one unified dispatcher, since only these two non-
    // enemyMove kinds exist so far (see ScheduledTimerKind's doc comment).
    // May just have changed enemy HP (Burn), which the `encounter` fetched
    // above predates — re-fetch after it runs.
    final statusResult = await statusEffectService.reconcile(
      encounter: encounter,
      enemyDataFor: combatService.enemyDataFor,
      zoneTier: questZone.tier,
      lifeSteal: playerCombatStats.lifeSteal,
      penetration: playerCombatStats.penetration,
      characterId: character.id,
      playerCombatStats: playerCombatStats,
      hooks: hooks,
    );
    // Enemy DoTs on the player may just have changed HP, so heal and
    // check for defeat against a fresh read.
    var reconciledCharacter =
        await characterRepository.getCharacterById(character.id);
    if (statusResult.lifestealHeal > 0) {
      reconciledCharacter = await combatService.healCharacter(
          reconciledCharacter,
          statusResult.lifestealHeal,
          playerCombatStats.maxHealth);
    }
    // Breaks and a boss's death (B11), after whatever just changed health.
    if (await enemyAttackSchedulingService.resolveFightRules(
      encounter: encounter,
      characterId: character.id,
      playerCombatStats: playerCombatStats,
      enemyDataFor: combatService.enemyDataFor,
      zoneModifierId: questZone.modifier?.id,
    )) {
      // A break may have changed a move or ended the fight.
      final living = {
        for (final e
            in await enemyRepository.getEnemiesByEncounterId(encounterId))
          if (e.currentHealth > 0) e.id,
      };
      reconciliation = ReconciliationResult(
        character: reconciliation.character,
        totalDamageDealt: reconciliation.totalDamageDealt,
        attackTimersByEnemyId: {
          for (final t in await scheduledTimerRepository
              .getTimersByEncounterId(encounterId))
            if (t.kind == ScheduledTimerKind.enemyMove &&
                living.contains(t.ownerId))
              t.ownerId: t,
        },
      );
    }
    encounter = await encounterRepository.getEncounterById(encounterId);
    await playerCubit.loadCharacter();
    // Saves what this pass (and any cast before it) recorded; what just
    // happened plays as floating numbers.
    final flushed = await CombatEvents.flush(enemyRepository.db);
    final flushedAt = Clock.now();
    final liveEvents = flushed.where((e) => isLiveEvent(e, flushedAt)).toList();
    // Anything not yet shown that is too old to play live happened while
    // away (vault: Combat Feedback, "While You Were Away").
    AwayRecap? awayRecap;
    if (!_recapOpen) {
      final unseen = await CombatEventRepository(db: enemyRepository.db)
          .eventsFor(character.id, unseenOnly: true);
      awayRecap = AwayRecap.build(
          unseen.where((e) => !isLiveEvent(e, flushedAt)).toList(),
          characterId: character.id,
          nameOf: (id) => nameOf(id,
              characterId: character.id, enemies: encounter.enemies));
    }
    final statusTimers = (await scheduledTimerRepository
            .getTimersByEncounterId(encounterId))
        .where((t) =>
            t.kind == ScheduledTimerKind.statusEffectTick ||
            t.kind == ScheduledTimerKind.statusEffectExpiry)
        .map((t) => t.nextTriggerAt)
        .toList()
      ..sort();

    // Real skill-cooldown timers, keyed by skill id — the one timer kind
    // this cubit surfaces directly rather than reconciling (a cooldown
    // expiring has no side effect to apply; it just makes the skill
    // castable again). Read per character, not per encounter: cooldowns
    // carry over from fight to fight within a quest, and
    // CombatService.castSkill checks them the same way. They're paused the
    // moment the fight is won (QuestEncounterCubit resumes them when the
    // next fight starts), so time spent on the rewards doesn't count.
    if (encounter.enemies.every((enemy) => enemy.currentHealth <= 0)) {
      await skillCooldownService.pauseAll(character.id);
    }
    final skillCooldowns = await scheduledTimerRepository
        .getSkillCooldownsForCharacter(character.id);

    // One per battlefield place: a summon stands where an enemy fell.
    final enemies = battlefieldEnemies(encounter.enemies);
    final nextAttackDamage =
        await enemyAttackSchedulingService.nextAttackFigures(
      attackTimersByEnemyId: reconciliation.attackTimersByEnemyId,
      enemies: enemies,
      characterId: character.id,
      playerCombatStats: playerCombatStats,
      enemyDataFor: combatService.enemyDataFor,
      hooks: hooks,
    );
    final nextAttackResource =
        await enemyAttackSchedulingService.nextAttackResource(
      attackTimersByEnemyId: reconciliation.attackTimersByEnemyId,
      enemies: enemies,
      characterId: character.id,
      enemyDataFor: combatService.enemyDataFor,
      hooks: hooks,
    );
    // Everything on the player (vault: Combat Feedback, "Statuses"): their
    // own buffs, stances, fields and Shield, and what enemies put on them.
    final playerStatuses = await statusEffectService.statusEffectRepository
        .getInstancesForOwner(character.id);
    final playerStatusEnds = <StatusEffectType, DateTime>{};
    for (final effect in playerStatuses) {
      final ownerId =
          StatusEffectService.timerOwnerId(character.id, effect.effectType);
      final expiry = await scheduledTimerRepository.getTimerForOwner(
          ownerId, ScheduledTimerKind.statusEffectExpiry);
      final tick = expiry != null
          ? null
          : await scheduledTimerRepository.getTimerForOwner(
              ownerId, ScheduledTimerKind.statusEffectTick);
      final timer = expiry ?? tick;
      if (timer != null) {
        playerStatusEnds[effect.effectType] = statusEndFrom(
            nextTriggerAt: timer.nextTriggerAt,
            ticks: tick != null,
            segmentStartedAt: timer.segmentStartedAt,
            remainingWorkMs: timer.remainingWorkMs);
      }
    }
    final enemyStatuses = <String, List<StatusEffectInstance>>{
      for (final enemy in enemies)
        enemy.id: await statusEffectService.statusEffectRepository
            .getInstancesForOwner(enemy.id),
    };
    final enemyMarkers = <String, List<CombatMarker>>{
      for (final enemy in enemies)
        enemy.id: [
          for (final marker in await statusEffectService.markersFor(enemy.id))
            if ((marker.markerType != CombatMarkerType.festering ||
                    StatusEffectService.festeringActive(marker, Clock.now())) &&
                (marker.markerType != CombatMarkerType.deathMark ||
                    StatusEffectService.timedMarkerActive(marker, Clock.now())))
              marker
        ],
    };
    // The player's markers (the self-trick, Payback, Relentless, a live
    // Plague…), less the bookkeeping ones nothing shows.
    final now = Clock.now();
    final ownMarkers = await statusEffectService.markersFor(character.id);
    final playerMarkers = [
      for (final marker in ownMarkers)
        if (markerSwatchColor(marker.markerType) != null &&
            ((marker.markerType != CombatMarkerType.plague &&
                    marker.markerType != CombatMarkerType.condemned &&
                    marker.markerType != CombatMarkerType.eclipsed) ||
                StatusEffectService.timedMarkerActive(marker, now)))
          marker
    ];
    final playerPotions = [
      for (final row in await PotionRepository(db: characterRepository.db)
          .getRunningQuestPotions(character.id))
        if (row.isActive && row.potion != null) row
    ];
    const clockTypes = {
      CombatMarkerType.rockfall,
      CombatMarkerType.tide,
      CombatMarkerType.snowstorm,
      CombatMarkerType.abyss,
    };
    final zoneClocks = [
      for (final marker in ownMarkers)
        if (clockTypes.contains(marker.markerType)) marker
    ];
    CombatStatus newStatus = state.status;
    if (state.status != CombatStatus.complete &&
        state.status != CombatStatus.defeated) {
      if (enemies.every((enemy) => enemy.currentHealth <= 0)) {
        newStatus = CombatStatus.complete;
      } else if (reconciledCharacter.currentHealth <= 0) {
        // Includes a killing blow that landed while the app was closed or
        // the player was on another tab: it's found on the next reload.
        newStatus = CombatStatus.defeated;
      } else {
        newStatus = CombatStatus.idle;
      }
    }
    if (!isClosed) {
      emit(state.copyWith(
        enemies: enemies,
        status: newStatus,
        targetingSkill: null,
        target: SkillTarget.none,
        attackTimers: reconciliation.attackTimersByEnemyId,
        nextAttackDamage: nextAttackDamage,
        nextAttackResource: nextAttackResource,
        playerStatuses: playerStatuses,
        playerStatusEnds: playerStatusEnds,
        skillCooldowns: skillCooldowns,
        enemyStatuses: enemyStatuses,
        enemyMarkers: enemyMarkers,
        playerMarkers: playerMarkers,
        playerPotions: playerPotions,
        zoneClocks: zoneClocks,
        canRigSelf: playerCombatStats.statModifierStats.masterOfTricks > 0,
        liveEvents: liveEvents,
        awayRecap: awayRecap,
        nextStatusDue: statusTimers.isEmpty ? null : statusTimers.first,
        lastEnemyDamageTaken:
            reconciliation.totalDamageDealt + statusResult.playerDamageTaken > 0
                ? reconciliation.totalDamageDealt +
                    statusResult.playerDamageTaken
                : null,
      ));
    }
  }

  void setIdle() {
    emit(
      state.copyWith(
        status: CombatStatus.idle,
        targetingSkill: null,
        target: SkillTarget.none,
      ),
    );
  }

  // Toggles idle <-> confirmingFlee, a
  // no-op from any other status (mirrors QvButton's own guard that used to
  // live at the _CombatActionBar call site before the flee confirmation
  // moved into QuestVitalsAndSkillsCard).
  void onFleeButtonTap() {
    CombatStatus previousStatus = state.status;
    CombatStatus newStatus = previousStatus;

    if (previousStatus == CombatStatus.confirmingFlee) {
      newStatus = CombatStatus.idle;
    } else if (previousStatus == CombatStatus.idle) {
      newStatus = CombatStatus.confirmingFlee;
    }

    emit(state.copyWith(status: newStatus));
  }

  void onSkillButtonTap(BuildContext context, BaseActiveSkill tappedSkill) {
    final CombatState previousState = state;
    CombatStatus newStatus = previousState.status;
    SkillTarget newTarget = previousState.target;
    BaseActiveSkill? newTargetingSkill = previousState.targetingSkill;

    if (previousState.status == CombatStatus.targetingSkill) {
      if (previousState.targetingSkill?.id == tappedSkill.id) {
        newStatus = CombatStatus.idle;
        newTargetingSkill = null;
      } else {
        newTargetingSkill = tappedSkill;
        newTarget = getNewTarget(tappedSkill);
      }
    } else {
      newStatus = CombatStatus.targetingSkill;
      newTargetingSkill = tappedSkill;
      newTarget = getNewTarget(tappedSkill);
    }
    emit(previousState.copyWith(
        status: newStatus,
        target: newTarget,
        targetingSkill: newTargetingSkill));
  }

  SkillTarget getNewTarget(BaseActiveSkill tappedSkill) {
    // TODO: Set new target appropriately based on skill targeting and what enemies are alive, etc.
    if (tappedSkill.data.targetingType == SkillTargetingType.allEnemies) {
      return SkillTarget.all;
    } else if (tappedSkill.data.targetingType ==
        SkillTargetingType.singleEnemy) {
      for (int i = 0; i < state.enemies.length; i++) {
        if (state.enemies[i].currentHealth > 0) {
          return SkillTarget.getEnemyTarget(i);
        }
      }
    } else if (tappedSkill.data.targetingType == SkillTargetingType.self) {
      return SkillTarget.self;
    }
    return SkillTarget.none;
  }

  Future<void> onAttackButtonTap(BuildContext context) async {
    final CombatState previousState = state;
    final playerState = context.read<PlayerCubit>().state;
    final playerCombatStats = playerState.playerCombatStats;
    final character = playerState.character;
    if (playerCombatStats == null || character == null) {
      return;
    }
    if (previousState.status == CombatStatus.targetingSkill &&
        previousState.targetingSkill != null) {
      List<Enemy> targettedEnemies = [];
      if (previousState.target == SkillTarget.all) {
        targettedEnemies = previousState.enemies;
      } else if ([SkillTarget.enemy1, SkillTarget.enemy2, SkillTarget.enemy3]
          .contains(previousState.target)) {
        targettedEnemies = [
          previousState.enemies[previousState.target.getEnemyIndex()]
        ];
      }
      // AP check/spend, cooldown check/arm, and class-resource resolution
      // (Mote generation/consumption for Mage) all happen inside castSkill
      // now — see CombatService.castSkill's doc comment. A blocked cast
      // does nothing and isn't reloaded. The skill buttons already refuse
      // a cast that can't be paid for and say why (combatSkillBlockReason);
      // what's left here is a gate the chosen target fails.
      // The cast's hits, from the events it records (traits count them).
      final eventsBefore = CombatEvents.pending.length;
      final result = await combatService.castSkill(
        skill: previousState.targetingSkill!,
        character: character,
        playerCombatStats: playerCombatStats,
        targets: targettedEnemies,
        encounterId: encounterId,
        hooks: context
            .read<PlayerCubit>()
            .skillService
            .combatHooksFor(character, playerCombatStats),
      );
      if (!result.wasCast) {
        // A gate the chosen target fails (an Open target): say why.
        if (result.blockReason == SkillCastBlockReason.gate &&
            context.mounted) {
          showMessageToast(
              context, previousState.targetingSkill!.data.gate.needs);
        }
        print('Skill cast blocked: ${result.blockReason}');
        return;
      }
      final hitIds = {
        for (final e in CombatEvents.pending.skip(eventsBefore))
          if (e.kind == CombatEventKind.damage &&
              e.cause == CombatEventCause.cast &&
              e.targetId != null &&
              e.targetId != character.id)
            e.targetId!,
      };
      // Achievements: the cast's biggest hit, a Rogue's ambush.
      await GameAchievements(characterRepository.db).castDone(
          character.id,
          previousState.targetingSkill!.data,
          CombatEvents.pending.skip(eventsBefore));
      if (hitIds.isNotEmpty) {
        await enemyAttackSchedulingService.noteCastHits(
            enemyIds: hitIds,
            encounter: await encounterRepository.getEncounterById(encounterId),
            enemyDataFor: combatService.enemyDataFor);
      }
      if (result.becameMastered && context.mounted) {
        // The skill buttons read Mastery from the player's skills.
        showMessageToast(
            context, '${previousState.targetingSkill!.data.name} Mastered!');
        await context.read<PlayerCubit>().loadCharacter();
      }
      await reload();
      if (result.reactions.isNotEmpty && !isClosed) {
        final serials = Map<String, int>.from(state.shockSerials);
        for (final reaction in result.reactions) {
          serials[reaction.enemyId] = (serials[reaction.enemyId] ?? 0) + 1;
        }
        emit(state.copyWith(
            shockSerials: serials, lastReactions: result.reactions));
      }
    }
  }

  // Whether the recap sheet is open: no second one while it is.
  bool _recapOpen = false;

  /// The recap sheet opened: no other opens on top of it.
  void recapOpened(AwayRecap recap) {
    _recapOpen = true;
    emit(state.copyWith(lastRecap: recap));
  }

  /// The recap sheet closed: what it covered has been seen.
  Future<void> recapClosed(AwayRecap recap) async {
    _recapOpen = false;
    await CombatEventRepository(db: enemyRepository.db)
        .markSeenIds(recap.eventIds);
  }

  /// A fight participant's name for the recap and log: the player is
  /// "You", an enemy its zone name.
  String nameOf(String id,
      {required String characterId, List<Enemy>? enemies}) {
    if (id == characterId) return 'You';
    final enemy =
        (enemies ?? state.enemies).firstWhereOrNull((e) => e.id == id);
    if (enemy == null) return 'Enemy';
    return questZone.dataFor(enemy)?.name ?? 'Enemy';
  }

  /// Live events the battlefield played as numbers: the recap won't
  /// repeat them.
  Future<void> markEventsSeen(List<CombatEvent> events) =>
      CombatEventRepository(db: enemyRepository.db).markSeenIds([
        for (final e in events)
          if (e.id != null) e.id!
      ]);

  /// Aims the trick being cast at the player (Master of Tricks).
  void targetSelf() {
    if (!state.canAimAtSelf) return;
    emit(state.copyWith(target: SkillTarget.self));
  }

  /// Aims the skill being cast at the enemy that was tapped.
  void targetEnemy(int enemyIndex) {
    if (state.status != CombatStatus.targetingSkill ||
        state.target == SkillTarget.all) {
      return;
    }
    emit(state.copyWith(target: SkillTarget.getEnemyTarget(enemyIndex)));
  }
}
