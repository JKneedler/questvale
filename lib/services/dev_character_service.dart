import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

// Developer character setup (vault: Account Page, "Character setup and free
// casting"). The rules are pure statics; the instance writes them. Callers
// only use this on a test character.
class DevCharacterService {
  final CharacterRepository characterRepository;

  DevCharacterService({required Database db})
      : characterRepository = CharacterRepository(db: db);

  // Set level: exp to 0 at [level] (1–120), and the skill points the level
  // ups in between would have paid. Lowering the level takes none back.
  static Character withLevel(Character character, int level) {
    final target = level.clamp(1, LevelingService.maxLevel).toInt();
    return character.copyWith(
      level: target,
      currentExp: 0,
      skillPoints: character.skillPoints + max(0, target - character.level),
    );
  }

  // What a skill's row should become, or null to remove it. Level 0 means
  // not owned (the class's free basic attack can't go below 1). Mastered
  // needs level 5, so it raises the level; turning it off clears the
  // Mastery AP. Tokens are 0–3. Tier level gates are ignored on purpose.
  static CharacterSkill? plannedSkill({
    required CharacterSkill? existing,
    required String characterId,
    required String skillId,
    required int level,
    required bool mastered,
    required int tokens,
    bool isStarter = false,
    String Function()? newId,
  }) {
    var target = level.clamp(0, SkillMastery.requiredLevel).toInt();
    if (isStarter && target < 1) target = 1;
    if (mastered) target = SkillMastery.requiredLevel;
    if (target == 0) return null;
    final existingAp = existing?.masteryAp ?? 0;
    final masteryAp = mastered
        ? max(existingAp, SkillMastery.thresholdAp)
        : (existingAp >= SkillMastery.thresholdAp ? 0 : existingAp);
    final base = existing ??
        CharacterSkill(
          id: (newId ?? () => const Uuid().v4())(),
          characterId: characterId,
          skillId: skillId,
          level: target,
        );
    return base.copyWith(
      level: target,
      masteryAp: masteryAp,
      masteryTokens: tokens.clamp(0, SkillMastery.maxTokens).toInt(),
    );
  }

  // Writes [plannedSkill]'s answer for one skill, unslotting a skill that's
  // removed. Returns the character as saved.
  Future<Character> setSkill(
    Character character, {
    required String skillId,
    required int level,
    required bool mastered,
    required int tokens,
    bool isStarter = false,
  }) async {
    final existing =
        character.skills.firstWhereOrNull((s) => s.skillId == skillId);
    final planned = plannedSkill(
      existing: existing,
      characterId: character.id,
      skillId: skillId,
      level: level,
      mastered: mastered,
      tokens: tokens,
      isStarter: isStarter,
    );
    if (planned == null) {
      if (existing == null) return character;
      var unslotted = character;
      for (var slot = 1; slot <= 5; slot++) {
        if (unslotted.activeSkillSlotAt(slot)?.skillId == skillId) {
          unslotted = unslotted.copyWithClearedActiveSkillSlot(slot);
        }
      }
      if (unslotted != character) {
        await characterRepository.updateCharacter(unslotted);
      }
      await characterRepository.deleteCharacterSkill(existing.id);
    } else if (existing == null) {
      await characterRepository.insertCharacterSkill(planned);
    } else {
      await characterRepository.updateCharacterSkill(planned);
    }
    return characterRepository.getCharacterById(character.id);
  }

  // Every skill in [skillIds] at Lv5 and Mastered, keeping tokens.
  Future<Character> masterAll(
      Character character, Iterable<String> skillIds) async {
    for (final skillId in skillIds) {
      final existing =
          character.skills.firstWhereOrNull((s) => s.skillId == skillId);
      final planned = plannedSkill(
        existing: existing,
        characterId: character.id,
        skillId: skillId,
        level: SkillMastery.requiredLevel,
        mastered: true,
        tokens: existing?.masteryTokens ?? 0,
      )!;
      if (existing == null) {
        await characterRepository.insertCharacterSkill(planned);
      } else {
        await characterRepository.updateCharacterSkill(planned);
      }
    }
    return characterRepository.getCharacterById(character.id);
  }

  // The character with nothing worn. Character.copyWith can't null a field
  // (its `?? this.field` pattern treats an explicit null as "unchanged"),
  // so this builds a new Character, omitting every equipped* param.
  static Character unequipped(Character c) => Character(
        id: c.id,
        name: c.name,
        characterClass: c.characterClass,
        level: c.level,
        gold: c.gold,
        currentExp: c.currentExp,
        currentHealth: c.currentHealth,
        actionPoints: c.actionPoints,
        skills: c.skills,
        activeSkillSlot1: c.activeSkillSlot1,
        activeSkillSlot2: c.activeSkillSlot2,
        activeSkillSlot3: c.activeSkillSlot3,
        activeSkillSlot4: c.activeSkillSlot4,
        activeSkillSlot5: c.activeSkillSlot5,
        dailyApEarned: c.dailyApEarned,
        dailyApEarnedDate: c.dailyApEarnedDate,
        themeId: c.themeId,
        skillPoints: c.skillPoints,
        combatStatusCardExpanded: c.combatStatusCardExpanded,
      );
}
