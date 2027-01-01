import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/cubits/home/player_state.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/potion_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite/sqflite.dart';

class PlayerCubit extends Cubit<PlayerState> {
  late CharacterRepository characterRepository;
  late SkillService skillService;
  late DevRepository devRepository;
  late AchievementService achievementService;

  PlayerCubit({required Database db, required GameData gameData})
      : super(PlayerState(
          character: null,
          playerSkills: null,
          playerCombatStats: null,
        )) {
    characterRepository = CharacterRepository(db: db);
    skillService = SkillService(gameData: gameData);
    devRepository = DevRepository(db: db);
    achievementService = AchievementService.forGame(db, gameData);
    loadCharacter();
  }

  Future<void> loadCharacter() async {
    var character = (await characterRepository.getActiveCharacter())!;
    final playerSkills = PlayerSkills(
      investedActiveSkills: [],
      activeSkillSlot1: character.activeSkillSlot1 != null
          ? skillService.ownedSkill(character.activeSkillSlot1!)
          : null,
      activeSkillSlot2: character.activeSkillSlot2 != null
          ? skillService.ownedSkill(character.activeSkillSlot2!)
          : null,
      activeSkillSlot3: character.activeSkillSlot3 != null
          ? skillService.ownedSkill(character.activeSkillSlot3!)
          : null,
      activeSkillSlot4: character.activeSkillSlot4 != null
          ? skillService.ownedSkill(character.activeSkillSlot4!)
          : null,
      activeSkillSlot5: character.activeSkillSlot5 != null
          ? skillService.ownedSkill(character.activeSkillSlot5!)
          : null,
    );
    final equipments = character.equippedEquipmentList;
    // There's no "equip slot" concept for passives — having the
    // CharacterSkill row is having it invested/tracked (see the Skill
    // System Foundations ticket, subtask 5). Elemental Affinity is the
    // only one that actually returns anything yet.
    final playerCombatStats = PlayerCombatStats(
      playerLevel: character.level,
      characterClass: character.characterClass,
      equipments: equipments,
      passiveModifiers: skillService.passiveModifiersFor(character),
      potionBonuses: await PotionService(db: characterRepository.db)
          .bonusesFor(character.id),
    );
    // Health can sit above max after max drops (a Health item unequipped,
    // or a change to the max-health formula); bring it back down to max.
    if (character.currentHealth > playerCombatStats.maxHealth) {
      character = await characterRepository.updateCharacter(
          character.copyWith(currentHealth: playerCombatStats.maxHealth));
    }
    final MageMotes? mageMotes = character.characterClass == CharacterClass.mage
        ? await characterRepository.getMageMotes(character.id)
        : null;
    final WarriorRage? warriorRage =
        character.characterClass == CharacterClass.warrior
            ? await characterRepository.getWarriorRage(character.id)
            : null;
    final RogueShadow? rogueShadow =
        character.characterClass == CharacterClass.rogue
            ? await characterRepository.getRogueShadow(character.id)
            : null;
    // Developer free casting and No cooldowns: always off on a real
    // character.
    final devFlags = await devRepository.getFlags(character.id);
    // Achievements read from the character's state (level, skills at Lv5,
    // Masteries, gear, runes, potions, flask). Every change to those
    // reloads the character, so this one check covers them; the first one
    // runs the character's backfill.
    await achievementService.checkState(character.id);
    if (!isClosed) {
      emit(state.copyWith(
          character: character,
          playerSkills: playerSkills,
          playerCombatStats: playerCombatStats,
          mageMotes: mageMotes,
          warriorRage: warriorRage,
          rogueShadow: rogueShadow,
          freeCasting: devFlags.freeCasting,
          noCooldowns: devFlags.noCooldowns));
    }
  }
}
