import 'dart:async';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/cubits/home/nav_cubit.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/home/player_state.dart';
import 'package:questvale/cubits/settings/settings_state.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/repositories/todo_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:questvale/services/dev_character_service.dart';
import 'package:questvale/services/dev_preset_service.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/services/notification_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/services/flask_service.dart';
import 'package:uuid/uuid.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

class SettingsCubit extends Cubit<SettingsState> {
  final Database db;
  final GameData gameData;
  final PlayerCubit playerCubit;
  final ThemeCubit themeCubit;
  final NavCubit navCubit;
  // The developer tools below change only a test character (vault:
  // Account Page, "Test characters"). The page hides them on a real
  // one; this is the second lock.
  final bool isTestCharacter;
  late EquipmentRepository equipmentRepository;
  late CharacterRepository characterRepository;
  late QuestRepository questRepository;
  late EncounterRepository encounterRepository;
  late TodoRepository todoRepository;
  late ScheduledTimerRepository scheduledTimerRepository;

  SettingsCubit(
      {required this.db,
      required this.gameData,
      required this.playerCubit,
      required this.themeCubit,
      required this.navCubit,
      required this.isTestCharacter,
      required Character character})
      : super(SettingsState(character: character)) {
    equipmentRepository = EquipmentRepository(db: db);
    characterRepository = CharacterRepository(db: db);
    questRepository = QuestRepository(db: db);
    encounterRepository = EncounterRepository(db: db);
    todoRepository = TodoRepository(db: db);
    scheduledTimerRepository = ScheduledTimerRepository(db: db);
    // The actions below write the whole character row from this state, so a
    // copy from before a quest would undo the exp and gold earned since.
    _playerSubscription = playerCubit.stream.listen((playerState) {
      final latest = playerState.character;
      if (latest != null && !isClosed) emit(state.copyWith(character: latest));
    });
  }

  late final StreamSubscription<PlayerState> _playerSubscription;

  @override
  Future<void> close() {
    _playerSubscription.cancel();
    return super.close();
  }

  void setTheme(String themeId) => themeCubit.setTheme(themeId);

  // Every admin action below finishes with playerCubit.loadCharacter() —
  // PlayerCubit holds the canonical Character used elsewhere (world_tab,
  // todo_tab's AP display, etc.) and won't pick up any of these mutations
  // until reloaded, regardless of whether the action touched the Character
  // row itself.
  Future<void> generateLoot() async {
    if (!isTestCharacter) return;
    // One of each rarity, then five more at random, made the way drops
    // are, at Tier I.
    final random = Random();
    final rarities = [
      ...Rarity.values,
      for (var i = 0; i < 5; i++)
        Rarity.values[random.nextInt(Rarity.values.length)],
    ];
    for (final rarity in rarities) {
      final equipment = EquipmentService.generateDrop(state.character,
          rarity: rarity, tier: 1, random: random);
      await equipmentRepository.insertEquipment(equipment);
    }
    await playerCubit.loadCharacter();
  }

  // Account → Name (vault: Character Select, "Names"). The name is
  // trimmed; the sheet only offers Save for a valid one.
  Future<void> renameCharacter(String name) async {
    await characterRepository.renameCharacter(state.character.id, name.trim());
    final updated =
        await characterRepository.getCharacterById(state.character.id);
    emit(state.copyWith(character: updated));
    final notifications = NotificationService();
    if (notifications.characterLabel != null) {
      notifications.characterLabel = updated.name;
    }
    await playerCubit.loadCharacter();
  }

  // Developer gear builder: saves [item] (built by GearBuilder) to the bag,
  // and wears it if [equip]. A ring goes on an empty ring finger first.
  Future<void> createGear(Equipment item, {bool equip = false}) async {
    if (!isTestCharacter) return;
    await equipmentRepository.insertEquipment(item);
    if (equip) {
      final character = state.character;
      final Character worn;
      if (item.type.slot == EquipmentSlot.ring) {
        worn =
            character.equippedRing1 != null && character.equippedRing2 == null
                ? character.copyWith(equippedRing2: item)
                : character.copyWith(equippedRing1: item);
      } else {
        worn = character.copyWithEquippedForSlot(item.type.slot, item);
      }
      final updated = await characterRepository.updateCharacter(worn);
      emit(state.copyWith(character: updated));
    }
    await playerCubit.loadCharacter();
  }

  // For testing the Forge without clearing quests.
  Future<void> addGold(int amount) async {
    if (!isTestCharacter) return;
    final updated = await characterRepository.updateCharacter(
      state.character.copyWith(gold: state.character.gold + amount),
    );
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  // Adds [amount] of the Tier I upgrade material; returns its name.
  // Adds [amount] of every tier's upgrade material (Copper … Shadow
  // Shard), so the Forge can be tested at any tier. Returns how many kinds
  // were added; null on a real character.
  Future<int?> addUpgradeMaterials(int amount) async {
    if (!isTestCharacter) return null;
    final shards = [
      for (final m in gameData.materials)
        if (m.upgradeTier != null)
          MaterialAmount(materialId: m.id, quantity: amount),
    ];
    if (shards.isEmpty) return 0;
    await MaterialRepository(db: db).addMaterials(state.character.id, shards);
    await playerCubit.loadCharacter();
    return shards.length;
  }

  // Dev: [amount] of every brewing ingredient (C3): each zone's herb and
  // every part its enemies drop. Returns how many kinds, or null on a real
  // character.
  Future<int?> addIngredients(int amount) async {
    if (!isTestCharacter) return null;
    final ids = <String>{
      for (final zone in gameData.questZones) ...[
        if (zone.herbId != null) zone.herbId!,
        for (final enemy in zone.enemies)
          for (final drop in enemy.drops)
            if (drop.material != null &&
                drop.material!.useCases.contains(DropItemUseCase.alchemy) &&
                !enemy.retired)
              drop.material!.id,
      ],
    };
    await MaterialRepository(db: db).addMaterials(state.character.id, [
      for (final id in ids) MaterialAmount(materialId: id, quantity: amount)
    ]);
    await playerCubit.loadCharacter();
    return ids.length;
  }

  // Dev: every potion brewed to Lv5 (C3), so the loadout and every
  // buff can be tested. Slots are kept. Test characters only.
  Future<bool> maxAllPotions() async {
    if (!isTestCharacter) return false;
    final repository = PotionRepository(db: db);
    for (final potion in Potion.all) {
      await repository.setPotionLevel(
          state.character.id, potion.id, Potion.maxLevel);
    }
    await playerCubit.loadCharacter();
    return true;
  }

  // Dev: [count] random runes the class can use, each at a random rarity,
  // into the bag (C5). Test characters only; returns null otherwise.
  Future<int?> addRandomRunes(int count) async {
    if (!isTestCharacter) return null;
    final rng = Random();
    final character = state.character;
    await RuneService(db: db).addRunes([
      for (var i = 0; i < count; i++)
        RuneService.generate(character.id, character.characterClass,
            rarity: Rarity.values[rng.nextInt(Rarity.values.length)],
            random: rng),
    ]);
    await playerCubit.loadCharacter();
    return count;
  }

  // Dev: [amount] Rune Dust (C5). Test characters only.
  Future<bool> addRuneDust(int amount) async {
    if (!isTestCharacter) return false;
    await MaterialRepository(db: db).addMaterials(state.character.id, [
      MaterialAmount(materialId: RuneService.runeDustId, quantity: amount),
    ]);
    await playerCubit.loadCharacter();
    return true;
  }

  // Achievements and Mastery Tokens (C13). Test characters only.
  AchievementService get _achievements =>
      AchievementService.forGame(db, gameData);

  Future<bool> grantMasteryTokens(int count) async {
    if (!isTestCharacter) return false;
    await _achievements.grantTokens(state.character.id, count);
    await playerCubit.loadCharacter();
    return true;
  }

  // Every ladder to its last step; null on a real character.
  Future<int?> earnEveryAchievement() async {
    if (!isTestCharacter) return null;
    final earns = await _achievements.earnEverything(state.character.id);
    await playerCubit.loadCharacter();
    return earns.length;
  }

  Future<bool> resetAchievements() async {
    if (!isTestCharacter) return false;
    await _achievements.resetAll(state.character.id);
    await playerCubit.loadCharacter();
    return true;
  }

  // Developer character setup (vault: Account Page, "Character setup and
  // free casting"). Test characters only.
  int _maxHealthAt(Character character) => PlayerCombatStats(
        playerLevel: character.level,
        characterClass: character.characterClass,
        equipments: character.equippedEquipmentList,
        passiveModifiers:
            playerCubit.skillService.passiveModifiersFor(character),
      ).maxHealth;

  Future<void> setLevel(int level) async {
    if (!isTestCharacter) return;
    final levelled = DevCharacterService.withLevel(state.character, level);
    final updated = await characterRepository.updateCharacter(
        levelled.copyWith(currentHealth: _maxHealthAt(levelled)));
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  // The class's skills, in skill-tree order.
  List<SkillData> get classSkills => gameData.skills
      .where((s) => s.characterClass == state.character.characterClass)
      .toList();

  Future<void> setSkill(String skillId,
      {required int level, required bool mastered, required int tokens}) async {
    if (!isTestCharacter) return;
    final updated = await DevCharacterService(db: db).setSkill(
      state.character,
      skillId: skillId,
      level: level,
      mastered: mastered,
      tokens: tokens,
      isStarter: state.character.characterClass.starterSkillId == skillId,
    );
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  Future<void> masterAllSkills() async {
    if (!isTestCharacter) return;
    final updated = await DevCharacterService(db: db)
        .masterAll(state.character, classSkills.map((s) => s.id));
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  // AP to its cap and health to full. Leaves dailyApEarned alone, so
  // testing doesn't use up the day's AP.
  Future<void> refill() async {
    if (!isTestCharacter) return;
    final character = state.character;
    final updated =
        await characterRepository.updateCharacter(character.copyWith(
      actionPoints: gameData.balance.apHoldingHardCap,
      currentHealth: _maxHealthAt(character),
    ));
    await FlaskService(db: db).refill(character.id);
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  // Developer: the Health Flask's next tier, wrapping VI back to I.
  // Returns the new tier, or null on a real character.
  Future<int?> cycleFlaskTier() async {
    if (!isTestCharacter) return null;
    final repository = PotionRepository(db: db);
    final tier = await repository.getFlaskTier(state.character.id);
    final next = tier >= HealthFlask.maxTier ? 1 : tier + 1;
    await repository.setFlaskTier(state.character.id, next);
    navCubit.requestCombatRefresh();
    return next;
  }

  // Developer presets (vault: Account Page, "Presets"): level, skills,
  // gear and free casting in one go. Returns false on a real character.
  Future<bool> applyPreset(DevPreset preset) async {
    if (!isTestCharacter) return false;
    final updated = await DevPresetService(db: db, gameData: gameData)
        .apply(state.character.id, preset);
    if (updated == null) return false;
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
    navCubit.requestCombatRefresh();
    return true;
  }

  Future<void> setFreeCasting(bool on) async {
    if (!isTestCharacter) return;
    await DevRepository(db: db).setFreeCasting(state.character.id, on);
    await playerCubit.loadCharacter();
  }

  // Turning No cooldowns on also clears the cooldowns already running, so
  // every skill is ready straight away.
  Future<void> setNoCooldowns(bool on) async {
    if (!isTestCharacter) return;
    await DevRepository(db: db).setNoCooldowns(state.character.id, on);
    if (on) {
      await resetAllSkillCooldowns();
    } else {
      await playerCubit.loadCharacter();
    }
  }

  // Developer: +50 Mastery AP on every owned skill (passives too; they
  // never show it), to test Mastery without weeks of casting.
  Future<void> addMasteryApToAllSkills() async {
    if (!isTestCharacter) return;
    final character = state.character;
    for (final skill in character.skills) {
      await characterRepository.addMasteryAp(character.id, skill.skillId, 50);
    }
    final updated = await characterRepository.getCharacterById(character.id);
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  Future<void> deleteAllTags() async {
    if (!isTestCharacter) return;
    await characterRepository.deleteAllTags(state.character.id);
    await playerCubit.loadCharacter();
  }

  Future<void> deleteAllTodos() async {
    if (!isTestCharacter) return;
    await todoRepository.deleteAllTodosForCharacter(state.character.id);
    await playerCubit.loadCharacter();
  }

  // Re-equips a fresh starter weapon after clearing everything — leaving
  // the character fully unequipped would mean 0 base attack power (and so
  // 0 damage) now that CombatService actually consults it, per the Skill
  // System Foundations ticket's damage seam.
  Future<void> deleteAllEquipment() async {
    if (!isTestCharacter) return;
    final cleared = await characterRepository
        .updateCharacter(DevCharacterService.unequipped(state.character));
    await equipmentRepository.deleteAllEquipmentForCharacter(cleared.id);
    final weapon = EquipmentService.generateStarterWeapon(cleared);
    await equipmentRepository.insertEquipment(weapon);
    final updated = await characterRepository.updateCharacter(
        cleared.copyWithEquippedForSlot(EquipmentSlot.weapon, weapon));
    emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  // Uses getQuestsForCharacter (never throws on >1 row), not getQuest — a
  // debug recovery action can't depend on the very "at most one quest row"
  // invariant it might be the one called on to repair. Previously this
  // called getQuest first, which throws on a character with more than one
  // stray quest row, so the action couldn't self-recover from that state
  // and had to be fixed by hand in the DB. Loops over every quest row
  // found (0, 1, or many) and cleans each one's encounter/rewards before
  // deleting all of them.
  Future<void> cancelQuest() async {
    if (!isTestCharacter) return;
    final quests =
        await questRepository.getQuestsForCharacter(state.character.id);
    for (final quest in quests) {
      final encounter =
          await encounterRepository.getEncounterByQuestId(quest.id);
      if (encounter != null) {
        await encounterRepository.enemyRepository
            .deleteEnemiesByEncounterId(encounter.id);
        await encounterRepository.deleteEncounter(encounter);
      }
      await encounterRepository.deleteEncounterRewardsByQuestId(quest.id);
    }
    await questRepository.deleteQuestsForCharacter(state.character.id);
    // Ending a quest resets its skill cooldowns, cancelled or not.
    await scheduledTimerRepository
        .deleteSkillCooldownsForCharacter(state.character.id);
    await playerCubit.loadCharacter();
  }

  // Clears every skillCooldown ScheduledTimer so every skill (in or out of
  // combat) reads as ready again. The home overview's Skills row picks this
  // up on its own next TodosOverviewCubit.loadCharacter() (its periodic
  // countdown ticker already reloads once a timer it's watching expires,
  // and it re-reads on tab focus regardless), but a CombatCubit — if a
  // combat encounter happens to be live right now — has no such trigger of
  // its own for a change that didn't come from combat, so it's nudged directly
  // via NavCubit's cross-tab signal (see NavState.combatRefreshRequestId).
  Future<void> resetAllSkillCooldowns() async {
    if (!isTestCharacter) return;
    // Only the active character's: other characters keep theirs.
    await scheduledTimerRepository
        .deleteSkillCooldownsForCharacter(state.character.id);
    await playerCubit.loadCharacter();
    navCubit.requestCombatRefresh();
  }

  // Drops every enemy in the fight in progress to 0 health and returns how
  // many that was (0 when there's no fight). The live CombatCubit is then
  // nudged to reload, so the win goes through the same path as a real one:
  // it sees everyone down, completes the encounter and pays the reward.
  // Training Grounds: every living dummy back to full health. Returns how
  // many, or 0 when there's no Training Grounds fight in progress.
  Future<int> resetDummies() async {
    if (!isTestCharacter) return 0;
    final quest = await questRepository.getQuest(state.character.id);
    if (quest == null || quest.completedAt != null) return 0;
    final zone = gameData.zoneById(quest.zoneId);
    if (zone == null || !zone.isDev) return 0;
    final encounter = await encounterRepository.getEncounterByQuestId(quest.id);
    if (encounter == null || encounter.completedAt != null) return 0;
    var reset = 0;
    for (final enemy in encounter.enemies) {
      final data = zone.dataFor(enemy);
      if (data == null || enemy.currentHealth <= 0) continue;
      await encounterRepository.enemyRepository
          .updateEnemy(enemy.copyWith(currentHealth: data.health));
      reset++;
    }
    if (reset > 0) navCubit.requestCombatRefresh();
    return reset;
  }

  Future<int> defeatAllEnemies() async {
    if (!isTestCharacter) return 0;
    final quests =
        await questRepository.getQuestsForCharacter(state.character.id);
    var defeated = 0;
    for (final quest in quests) {
      // A fled quest keeps its unfinished encounter; that fight is over.
      if (quest.completedAt != null) continue;
      final encounter =
          await encounterRepository.getEncounterByQuestId(quest.id);
      if (encounter == null ||
          encounter.completedAt != null ||
          !encounter.encounterType.isCombatEncounter()) {
        continue;
      }
      for (final enemy in encounter.enemies) {
        if (enemy.currentHealth <= 0) continue;
        await encounterRepository.enemyRepository
            .updateEnemy(enemy.copyWith(currentHealth: 0));
        defeated++;
      }
    }
    if (defeated > 0) navCubit.requestCombatRefresh();
    return defeated;
  }

  Future<void> resetCharacter() async {
    if (!isTestCharacter) return;
    final c = state.character;

    // Clear out any invested/leveled skills first, then recreate exactly
    // the loadout QuestvaleDB.initializeDB() seeds a brand-new character
    // with — just Arcane Bolt, the class's free basic attack. Every other
    // skill (Firebolt included) is unlocked with Skill Points via
    // SkillProgressionService, not seeded for free, so a reset character
    // ends up back at that same starting point rather than with a loadout
    // it hasn't earned.
    await characterRepository.deleteAllSkillsForCharacter(c.id);
    final activeSkillSlot1 = CharacterSkill(
      id: const Uuid().v4(),
      characterId: c.id,
      skillId: 'mage-1-arcane_bolt',
      level: 1,
    );
    await characterRepository.insertCharacterSkill(activeSkillSlot1);

    // No gear at this point (about to be wiped below anyway), so
    // PlayerCombatStats.maxHealth here is exactly
    // the class's level-1 base health (no per-level term yet) — routed
    // through the one canonical formula instead of hand-duplicating it, so
    // this can't drift out of sync with it again. Uses level 1 (not
    // c.level) since a reset character's level resets too, same as
    // QuestvaleDB.initializeDB()'s brand-new character.
    final resetMaxHealth = PlayerCombatStats(
      playerLevel: 1,
      characterClass: c.characterClass,
      equipments: const [],
    ).maxHealth;
    final reset = Character(
      id: c.id,
      name: c.name,
      characterClass: c.characterClass,
      level: 1,
      gold: 0,
      currentExp: 0,
      currentHealth: resetMaxHealth,
      actionPoints: 0,
      // equipped* omitted -> null (unequipped). skills defaults to const [].
      activeSkillSlot1: activeSkillSlot1,
      dailyApEarned: 0,
      themeId: c.themeId,
      // Invested skills were just wiped above, so any unspent points reset
      // to 0 too rather than carrying over — consistent with the rest of
      // this reset.
      skillPoints: 0,
    );
    final updated = await characterRepository.updateCharacter(reset);
    await equipmentRepository.deleteAllEquipmentForCharacter(updated.id);
    await MaterialRepository(db: db).deleteMaterialsForCharacter(updated.id);
    await characterRepository
        .updateCharacterStats(CharacterStats(characterId: updated.id));
    if (updated.characterClass == CharacterClass.mage) {
      await characterRepository
          .updateMageMotes(MageMotes(characterId: updated.id));
    }
    if (updated.characterClass == CharacterClass.warrior) {
      await characterRepository
          .updateWarriorRage(WarriorRage(characterId: updated.id));
    }
    if (updated.characterClass == CharacterClass.rogue) {
      await characterRepository
          .updateRogueShadow(RogueShadow.full(updated.id, Clock.now()));
    }

    // Re-equip a starter weapon rather than leaving the reset character
    // fully unequipped — same reasoning as deleteAllEquipment above.
    final weapon = EquipmentService.generateStarterWeapon(updated);
    await equipmentRepository.insertEquipment(weapon);
    final equipped = await characterRepository.updateCharacter(
        updated.copyWithEquippedForSlot(EquipmentSlot.weapon, weapon));

    emit(state.copyWith(character: equipped));
    await playerCubit.loadCharacter();
  }
}
