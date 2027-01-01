import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/services/mastery_token_service.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_state.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/services/skill_progression_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite/sqflite.dart';

class SkillsGearUpCubit extends Cubit<SkillsGearUpState> {
  final Database db;
  final GameData gameData;
  final PlayerCubit playerCubit;
  late CharacterRepository characterRepository;
  late SkillProgressionService skillProgressionService;
  // Public — the detail panel needs it to build a preview BaseActiveSkill/
  // BasePassiveSkill instance for description text (see SkillsGearUpPage's
  // widgets). Owning its own instance here rather than reusing
  // PlayerCubit.skillService, same "cubit owns its own repositories"
  // convention EquipmentGearUpCubit already follows.
  late SkillService skillService;

  SkillsGearUpCubit({
    required this.db,
    required this.gameData,
    required this.playerCubit,
    required Character character,
  }) : super(SkillsGearUpState(character: character)) {
    characterRepository = CharacterRepository(db: db);
    skillProgressionService =
        SkillProgressionService(db: db, gameData: gameData);
    skillService = SkillService(gameData: gameData);
    tokenService = MasteryTokenService(db: db, zones: gameData.questZones);
    loadTokens();
  }

  late MasteryTokenService tokenService;

  Future<void> loadTokens() async {
    final banked = await tokenService.bankedTokens(state.character.id);
    final inQuest = await tokenService.inQuest(state.character.id);
    if (isClosed) return;
    emit(state.copyWith(
        bankedTokens: banked,
        inQuest: inQuest,
        movePrice: tokenService.movePrice(state.character.level)));
  }

  // Spends a banked Mastery Token on a Mastered skill (C13).
  Future<bool> addToken(String skillId) async {
    final done = await tokenService.addToken(state.character.id, skillId);
    if (done) await _reload();
    return done;
  }

  // Moves a spent token to another Mastered skill for 1 Q (C13).
  Future<bool> moveToken(String fromSkillId, String toSkillId) async {
    final done = await tokenService.moveToken(
        state.character.id, fromSkillId, toSkillId);
    if (done) await _reload();
    return done;
  }

  Future<void> _reload() async {
    final updated =
        await characterRepository.getCharacterById(state.character.id);
    if (!isClosed) {
      emit(state.copyWith(character: updated));
    }
    await loadTokens();
    await playerCubit.loadCharacter();
  }

  void toggleExpanded(String skillId) {
    final newExpandedId = state.expandedSkillId == skillId ? null : skillId;
    emit(state.withExpandedSkillId(newExpandedId));
  }

  Future<void> unlockSkill(String skillId) async {
    final result = await skillProgressionService.unlockSkill(
        character: state.character, skillId: skillId);
    if (!result.wasUnlocked) return;
    final updated =
        await characterRepository.getCharacterById(state.character.id);
    if (!isClosed) emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  Future<void> upgradeSkill(String skillId) async {
    final result = await skillProgressionService.upgradeSkill(
        character: state.character, skillId: skillId);
    if (!result.wasUpgraded) return;
    final updated =
        await characterRepository.getCharacterById(state.character.id);
    if (!isClosed) emit(state.copyWith(character: updated));
    await playerCubit.loadCharacter();
  }

  // Assigns `skill` (one of the character's owned actives) into
  // activeSkillSlotN, replacing whatever was there — see the Skills UI
  // ticket's subtask 4. Character.copyWithActiveSkillSlot enforces "a
  // skill occupies at most one slot" by clearing any other slot it was
  // already in, so assigning an already-equipped skill to a new slot
  // reads as moving it rather than duplicating it.
  Future<void> assignSkillToSlot(int slotNumber, CharacterSkill skill) async {
    final updatedCharacter =
        state.character.copyWithActiveSkillSlot(slotNumber, skill);
    final persisted =
        await characterRepository.updateCharacter(updatedCharacter);
    if (!isClosed) emit(state.copyWith(character: persisted));
    await playerCubit.loadCharacter();
  }

  // Unassigns slotNumber entirely, leaving it empty.
  Future<void> clearLoadoutSlot(int slotNumber) async {
    final updatedCharacter =
        state.character.copyWithClearedActiveSkillSlot(slotNumber);
    final persisted =
        await characterRepository.updateCharacter(updatedCharacter);
    if (!isClosed) emit(state.copyWith(character: persisted));
    await playerCubit.loadCharacter();
  }
}
