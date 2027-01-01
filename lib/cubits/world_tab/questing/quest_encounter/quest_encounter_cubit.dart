import 'dart:math';

import 'package:questvale/combat_events/combat_event_repository.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_state.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/shrine_blessing.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/flask_service.dart';
import 'package:questvale/services/game_achievements.dart';
import 'package:questvale/services/potion_service.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:questvale/services/notification_service.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/mote_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/skill_cooldown_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/helpers/clock.dart';

class QuestEncounterCubit extends Cubit<QuestEncounterState> {
  late QuestRepository questRepository;
  late QuestService questService;
  late EncounterRepository encounterRepository;
  late EnemyRepository enemyRepository;
  late CharacterRepository characterRepository;
  late EnemyAttackSchedulingService enemyAttackSchedulingService;
  late SkillService skillService;
  late StatusEffectService statusEffectService;
  late SkillCooldownService skillCooldownService;
  late MaterialRepository materialRepository;
  late DevRepository devRepository;
  late FlaskService flaskService;
  late PotionService potionService;

  final QuestZone questZone;

  QuestEncounterCubit(
      {required Quest quest,
      required QuestStatus initialQuestStatus,
      required Database db,
      required GameData gameData,
      required this.questZone})
      : super(QuestEncounterState(
            quest: quest, questStatus: initialQuestStatus)) {
    questRepository = QuestRepository(db: db);
    encounterRepository = EncounterRepository(db: db);
    enemyRepository = EnemyRepository(db: db);
    characterRepository = CharacterRepository(db: db);
    questService = QuestService(db: db);
    enemyAttackSchedulingService = EnemyAttackSchedulingService(db: db)
      ..zoneModifierId = questZone.modifier?.id;
    enemyAttackSchedulingService.combatService.statusEffectService
        .zoneModifierId = questZone.modifier?.id;
    skillService = SkillService(gameData: gameData);
    statusEffectService = StatusEffectService(db: db);
    skillCooldownService = SkillCooldownService(db: db);
    materialRepository = MaterialRepository(db: db);
    devRepository = DevRepository(db: db);
    flaskService = FlaskService(db: db, questZone: questZone);
    potionService = PotionService(db: db);
    init();
  }

  Future<void> init() async {
    loadQuest();
  }

  Future<void> loadQuest() async {
    var quest = await questRepository.getQuest(state.quest.characterId);
    if (quest == null) {
      throw Exception('Quest not found');
    }
    var encounter = await encounterRepository.getEncounterByQuestId(quest.id);
    if (quest.completedAt == null) {
      if (encounter == null) {
        encounter = await _generateEncounter();
        // Generating can mark the floor's Shrine or Campfire as used.
        quest = await questRepository.getQuest(quest.characterId) ?? quest;
      }
      await _syncSkillCooldowns(quest.characterId, encounter);
    }
    if (quest.completedAt != null) {
      emit(state.copyWith(
          questStatus: QuestStatus.questCompleted, quest: quest));
    } else if (encounter != null) {
      if (encounter.completedAt != null) {
        emit(state.copyWith(
            questStatus: QuestStatus.encounterCompleted,
            encounter: encounter,
            quest: quest));
      } else {
        emit(state.copyWith(
            questStatus: QuestStatus.encounterInProgress,
            encounter: encounter,
            quest: quest));
      }
    }
  }

  // Skill cooldowns only count down during a fight (vault: Quests/Action
  // Points.md): running while a fight is in progress, paused in a chest
  // room or once the fight is won.
  Future<void> _syncSkillCooldowns(
      String characterId, Encounter encounter) async {
    final inFight = encounter.completedAt == null &&
        encounter.encounterType.isCombatEncounter();
    if (inFight) {
      await skillCooldownService.resumeAll(characterId,
          rate: await statusEffectService.cooldownRate(characterId));
    } else {
      await skillCooldownService.pauseAll(characterId);
    }
  }

  Future<Encounter> _generateEncounter() async {
    final quest = await questRepository.getQuest(state.quest.characterId);
    if (quest == null) {
      throw Exception('Quest not found');
    }
    // Training Grounds fights hold the dummies picked in its setup sheet.
    final newEncounter = await questService.generateEncounter(quest, questZone,
        fixedEnemyIds: questZone.isDev && questZone.scriptedRooms.isEmpty
            ? await devRepository.getTrainingSetup()
            : null);
    await encounterRepository.insertEncounter(newEncounter);
    // A Shrine or Campfire uses up its floor's one.
    final noted = QuestService.noteRoom(quest, newEncounter.encounterType);
    if (noted != quest) await questRepository.updateQuest(noted);
    // A Player Ambush: every running skill cooldown ends as the fight
    // starts (vault: Quests/Overview, "Player Ambush").
    if (newEncounter.encounterType == EncounterType.playerAmbush) {
      await skillCooldownService.clearAll(quest.characterId);
    }
    // An Enemy Ambush: every enemy's first attack lands 30s in.
    final lands = newEncounter.encounterType == EncounterType.enemyAmbush
        ? QuestService.enemyAmbushFirstStrike
        : null;
    for (var enemy in newEncounter.enemies) {
      await enemyRepository.insertEnemy(enemy);
      final enemyData = questZone.dataFor(enemy);
      // Training Grounds dummies with no attacks never get a timer.
      if (enemyData != null && enemyData.attacks.isNotEmpty) {
        await enemyAttackSchedulingService.scheduleNextMove(
          enemy: enemy,
          enemyData: enemyData,
          encounter: newEncounter,
          lands: lands,
          // A returning mini-boss may open with a fixed move.
          move: enemyData.openingMoveFor(enemy.returnCount),
        );
      }
    }
    // The zone's opening state (Sucking mud: every enemy starts Stuck).
    await ZoneModifiers.onFightStart(
        questZone.modifier?.id,
        enemyAttackSchedulingService.combatService.statusEffectService,
        newEncounter.enemies,
        newEncounter.id,
        characterId: quest.characterId);
    // A running Brine Elixir's Shield comes back as each fight starts.
    if (newEncounter.encounterType.isCombatEncounter()) {
      final character =
          await characterRepository.getCharacterById(quest.characterId);
      await potionService.onFightStart(quest.characterId, newEncounter.id,
          shieldCap: _combatStatsFor(character).shieldCap);
    }
    return newEncounter;
  }

  Future<void> completeEncounter() async {
    final quest = state.quest;
    // The fight is won: cooldowns stop counting down until the next one.
    await skillCooldownService.pauseAll(quest.characterId);
    final encounter = state.encounter;
    if (encounter == null) return;
    // A second tap (or a reload mid-way) mustn't pay the encounter twice.
    // Shrines, Campfires and Stranded Merchants pay nothing; their effect
    // is taken by receiveBlessing / restAtCampfire / the Merchant's sheet.
    final pays = encounter.encounterType.isCombatEncounter() ||
        encounter.encounterType.isChestEncounter();
    if (pays &&
        await encounterRepository
                .getEncounterRewardByEncounterId(encounter.id) ==
            null) {
      final character =
          await characterRepository.getCharacterById(quest.characterId);
      final isFight = encounter.encounterType.isCombatEncounter();
      await _payReward(questService.generateEncounterReward(
          character, encounter, quest, questZone,
          extraGain: isFight
              ? await statusEffectService.blessingFightGain(quest.characterId)
              : 0));
      // Achievements: the fight's enemies, or the chest (once, like the
      // reward).
      final achievements = GameAchievements(questRepository.db);
      if (isFight) {
        await achievements.fightWon(quest.characterId, encounter, questZone);
      } else {
        await achievements.roomDone(
            quest.characterId, encounter.encounterType, questZone);
      }
      // A won fight counts down the Shrine's blessing (once: guarded by
      // the reward above).
      if (isFight) {
        await statusEffectService.countDownBlessing(quest.characterId);
        // And the running misc potions' buffs (C3).
        await potionService.countDownFight(quest.characterId);
      }
    }
    await encounterRepository
        .updateEncounter(encounter.copyWith(completedAt: Clock.now()));
    // A won fight's events end as its rewards open (vault: Combat
    // Feedback, "Combat Events").
    await _endCombatEvents(quest.characterId);
    loadQuest();
  }

  // A Shrine: take [blessing] for the next fights, and the room is done
  // (vault: Quests/Overview, "Shrine Room").
  Future<void> receiveBlessing(ShrineBlessing blessing) async {
    final encounter = state.encounter;
    if (encounter == null ||
        !encounter.encounterType.isShrineEncounter() ||
        encounter.completedAt != null) {
      return;
    }
    await statusEffectService.bless(state.quest.characterId, blessing);
    await GameAchievements(questRepository.db)
        .roomDone(state.quest.characterId, encounter.encounterType, questZone);
    await completeEncounter();
  }

  // A Campfire: heal half of max health, end every running cooldown and
  // refill the Health Flask (misc potions don't refill: one drink per
  // quest). Then the room is done (vault: Quests/Overview, "Campfire").
  static const double campfireHeal = 0.5;

  // Health after resting: half of max health back, never past it.
  static int campfireHealth(int current, int maxHealth) =>
      min(maxHealth, current + (maxHealth * campfireHeal).round());

  Future<void> restAtCampfire() async {
    final encounter = state.encounter;
    if (encounter == null ||
        !encounter.encounterType.isCampfireEncounter() ||
        encounter.completedAt != null) {
      return;
    }
    final characterId = state.quest.characterId;
    final character = await characterRepository.getCharacterById(characterId);
    final maxHealth = _combatStatsFor(character).maxHealth;
    await characterRepository.updateCharacter(character.copyWith(
        currentHealth: campfireHealth(character.currentHealth, maxHealth)));
    await skillCooldownService.clearAll(characterId);
    await flaskService.refill(characterId);
    await GameAchievements(questRepository.db)
        .roomDone(characterId, encounter.encounterType, questZone);
    await completeEncounter();
  }

  // A Stranded Merchant: move on. Whatever wasn't bought is gone with it
  // (vault: Buying & Selling, "Stranded Merchant"). Buying happens in the
  // Merchant's sheet, through ShopService.
  Future<void> leaveMerchant() async {
    final encounter = state.encounter;
    if (encounter == null ||
        !encounter.encounterType.isMerchantEncounter() ||
        encounter.completedAt != null) {
      return;
    }
    await GameAchievements(questRepository.db)
        .roomDone(state.quest.characterId, encounter.encounterType, questZone);
    await completeEncounter();
  }

  // Records a reward and puts it on the character: exp (with level-ups),
  // gold, and materials into the inventory. Gear is inserted with the
  // reward itself.
  Future<void> _payReward(EncounterReward reward) async {
    final character =
        await characterRepository.getCharacterById(state.quest.characterId);
    await encounterRepository.insertEncounterReward(reward);
    await materialRepository.addMaterials(character.id, reward.materialRewards);
    final levelUp = LevelingService.applyExp(
      level: character.level,
      currentExp: character.currentExp,
      expGained: reward.xp,
    );
    await characterRepository.updateCharacter(character.copyWith(
      level: levelUp.level,
      currentExp: levelUp.currentExp,
      gold: character.gold + reward.gold,
      skillPoints: character.skillPoints + levelUp.skillPointsGained,
    ));
    await GameAchievements(questRepository.db)
        .rewardPaid(character.id, reward, questZone);
  }

  // Clearing the last room pays the zone's completion bonus; fleeing and
  // dying don't reach here (vault: Quests/Overview, "Completion Bonus").
  Future<void> _payCompletionBonus(Quest quest) async {
    final existing = await encounterRepository.getEncounterRewardByEncounterId(
        EncounterReward.completionEncounterId(quest.id));
    if (existing != null) return;
    final character =
        await characterRepository.getCharacterById(quest.characterId);
    await _payReward(
        questService.generateCompletionReward(character, quest, questZone));
  }

  Future<void> nextEncounter() async {
    final quest = state.quest;
    await _cleanEncounter();
    await _endCombatEvents(quest.characterId);
    if (QuestService.isOnLastEncounter(quest)) {
      await statusEffectService.clearQuestMarkers(quest.characterId);
      await skillCooldownService.clearAll(quest.characterId);
      await _resetClassResource(quest.characterId);
      await _payCompletionBonus(quest);
      await questRepository.updateQuest(quest.copyWith(
          completedAt: Clock.now(), endReason: QuestEndReason.completed));
      await GameAchievements(questRepository.db)
          .questEnded(quest.characterId, questZone, QuestEndReason.completed);
    } else {
      // A new floor starts at its first room with its own room count.
      await questRepository.updateQuest(questService.advance(quest, questZone));
    }
    loadQuest();
  }

  // Cancels any still-pending attack-incoming notifications for `encounterId`
  // before clearing its ScheduledTimers, so a defeated/abandoned encounter's
  // enemies can't notify the player about an attack that will never land.
  Future<void> _clearEncounterTimers(String encounterId) async {
    final timers = await enemyAttackSchedulingService.scheduledTimerRepository
        .getTimersByEncounterId(encounterId);
    for (final timer in timers) {
      await NotificationService().cancelEnemyAttackWarning(timer.id);
    }
    await enemyAttackSchedulingService.scheduledTimerRepository
        .deleteTimersByEncounterId(encounterId);
  }

  Future<void> _cleanEncounter() async {
    final quest = state.quest;
    final encounter = await encounterRepository.getEncounterByQuestId(quest.id);
    if (encounter != null) {
      await statusEffectService.clearEncounterEffects(
          encounter, quest.characterId);
      await enemyRepository.deleteEnemiesByEncounterId(encounter.id);
      await _clearEncounterTimers(encounter.id);
      await encounterRepository.deleteEncounter(encounter);
    }
  }

  // Fleeing and dying end the quest the same way: everything earned so far
  // is kept and the quest summary is shown (vault: Quests/Overview,
  // "Failure & Death"). "Return to town" there runs finishQuest.
  Future<void> fleeQuest() => _endQuestEarly(QuestEndReason.fled);

  // Called when the player's health reaches 0 in a fight.
  Future<void> onPlayerDefeated() => _endQuestEarly(QuestEndReason.defeated);

  bool _endingEarly = false;

  Future<void> _endQuestEarly(QuestEndReason reason) async {
    if (_endingEarly || state.quest.completedAt != null) return;
    _endingEarly = true;
    final quest = state.quest;
    // Vault design ("Post-Quest Recovery"): health restores whether a quest
    // is finished OR failed — fleeing counts as failing, same as finishQuest.
    await _healToFull(quest.characterId);
    await skillCooldownService.clearAll(quest.characterId);
    await _resetClassResource(quest.characterId);
    // The fight is over: no more enemy attacks, warnings or status effects
    // (a lingering Shield would otherwise carry into the next quest). The
    // encounter row itself stays until finishQuest, like any finished quest.
    final encounter = await encounterRepository.getEncounterByQuestId(quest.id);
    if (encounter != null) {
      await statusEffectService.clearEncounterEffects(
          encounter, quest.characterId,
          endingQuest: true);
      await _clearEncounterTimers(encounter.id);
    }
    await statusEffectService.clearQuestMarkers(quest.characterId);
    await questRepository.updateQuest(
        quest.copyWith(completedAt: Clock.now(), endReason: reason));
    await GameAchievements(questRepository.db)
        .questEnded(quest.characterId, questZone, reason);
    await loadQuest();
    _endingEarly = false;
  }

  // Full heal when a quest ends (finished or fled — see finishQuest/
  // fleeQuest), not at quest start — players should always begin a quest at
  // full HP, and healing at the end of the prior one covers that even if
  // the next quest is started immediately with no real-world task in
  // between to trigger anything else. Matches the vault's "Post-Quest
  // Recovery" design (health restores whether a quest is finished or
  // failed). maxHealth is computed the same way PlayerCubit.loadCharacter
  // does (equipment + passive skill modifiers), so this can't drift from
  // what the rest of the app considers "full" for this character.
  Future<void> _healToFull(String characterId) async {
    final character = await characterRepository.getCharacterById(characterId);
    await characterRepository.updateCharacter(character.copyWith(
        currentHealth: _combatStatsFor(character).maxHealth));
  }

  PlayerCombatStats _combatStatsFor(Character character) => PlayerCombatStats(
        playerLevel: character.level,
        characterClass: character.characterClass,
        equipments: character.equippedEquipmentList,
        passiveModifiers: skillService.passiveModifiersFor(character),
      );

  // Class resources last the quest and reset when it ends, however it ends
  // (vault: Skills Overview, Class Resources): the Mage's bank empties,
  // Rage empties, and the Rogue's Shadow is discarded — refilled, since
  // every quest starts full.
  Future<void> _resetClassResource(String characterId) async {
    final character = await characterRepository.getCharacterById(characterId);
    if (character.characterClass == CharacterClass.mage) {
      await MoteService(characterRepository: characterRepository)
          .emptyBank(characterId);
    }
    if (character.characterClass == CharacterClass.warrior) {
      await RageService(characterRepository: characterRepository)
          .empty(characterId);
    }
    if (character.characterClass == CharacterClass.rogue) {
      await ShadowService(characterRepository: characterRepository)
          .fill(characterId);
    }
  }

  // Deletes the fight's combat events (and any not saved yet).
  Future<void> _endCombatEvents(String characterId) async {
    CombatEvents.clear();
    await CombatEventRepository(db: questRepository.db).deleteFor(characterId);
  }

  Future<void> finishQuest() async {
    final quest = state.quest;
    // A lost or fled fight's events last until the summary closes.
    await _endCombatEvents(quest.characterId);
    await _healToFull(quest.characterId);
    await skillCooldownService.clearAll(quest.characterId);
    await _resetClassResource(quest.characterId);
    await questRepository.deleteQuest(quest);
    await statusEffectService.clearQuestMarkers(quest.characterId);
    final encounter = await encounterRepository.getEncounterByQuestId(quest.id);
    await encounterRepository.deleteEncounterRewardsByQuestId(quest.id);
    if (encounter != null) {
      await statusEffectService.clearEncounterEffects(
          encounter, quest.characterId);
      await encounterRepository.deleteEncounter(encounter);
      await enemyRepository.deleteEnemiesByEncounterId(encounter.id);
      await _clearEncounterTimers(encounter.id);
    }
    emit(state.copyWith(questStatus: QuestStatus.questDeleted));
  }
}
