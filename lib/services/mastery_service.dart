import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/repositories/character_repository.dart';

// One skill's Mastery state (vault: Skills Overview → Mastery). Shared by
// every class: nothing here knows about Mage, Warrior or Rogue.
//
// - Every active skill (the basic attack included) tracks progress as AP
//   spent casting it, from its first cast. Passives are never cast, so they
//   never progress.
// - It's Mastered at max level (Lv5) once progress reaches the threshold
//   (draft 150 AP).
// - Mastery Tokens (Achievements, not built yet) grow the Mastery's effect:
//   at most 3 per skill. Each skill's Mastery reads [tokens] for its own
//   token steps (e.g. Fireburst's second hit 50% → 100%), via [tokenStep].
class SkillMastery {
  static const thresholdAp = 150;
  static const requiredLevel = 5;
  static const maxTokens = 3;

  final int level;
  final int apSpent;
  final int tokens;

  const SkillMastery({this.level = 1, this.apSpent = 0, this.tokens = 0});

  static const none = SkillMastery();

  factory SkillMastery.of(CharacterSkill skill) => SkillMastery(
        level: skill.level,
        apSpent: skill.masteryAp,
        tokens: skill.masteryTokens,
      );

  static bool mastered({required int level, required int apSpent}) =>
      level >= requiredLevel && apSpent >= thresholdAp;

  bool get isMastered => mastered(level: level, apSpent: apSpent);

  bool get atRequiredLevel => level >= requiredLevel;

  // Progress toward the AP threshold, 0–1 (the level requirement is shown
  // separately).
  double get progress => (apSpent / thresholdAp).clamp(0.0, 1.0).toDouble();

  int get apToGo => (thresholdAp - apSpent).clamp(0, thresholdAp).toInt();

  // Tokens that count: only on a Mastered skill, capped at 3.
  int get activeTokens => isMastered ? tokens.clamp(0, maxTokens).toInt() : 0;

  // A Mastery's value with its token steps: [base] at 0 tokens, [max] at
  // 3, evenly between (Fireburst: tokenStep(0.5, 1.0)). Pure.
  double tokenStep(double base, double max) =>
      base + (max - base) * activeTokens / maxTokens;

  // Whether a token can be spent on this skill (the hook Achievements'
  // Guild Hall will call).
  bool get canTakeToken => isMastered && tokens < maxTokens;
}

// Records Mastery progress. Called by CombatService.castSkill after every
// successful cast of any class's active skill.
class MasteryService {
  final CharacterRepository characterRepository;

  MasteryService({required this.characterRepository});

  // Adds [apSpent] to [skillId]'s progress. Returns whether this cast made
  // the skill Mastered (it wasn't before, and is now).
  Future<bool> recordCast({
    required String characterId,
    required String skillId,
    required int apSpent,
  }) async {
    if (apSpent <= 0) return false;
    final updated =
        await characterRepository.addMasteryAp(characterId, skillId, apSpent);
    if (updated == null) return false;
    return becameMastered(
        level: updated.level,
        apBefore: updated.masteryAp - apSpent,
        apAfter: updated.masteryAp);
  }

  // Pure: did going from [apBefore] to [apAfter] at [level] cross into
  // Mastery?
  static bool becameMastered(
          {required int level, required int apBefore, required int apAfter}) =>
      !SkillMastery.mastered(level: level, apSpent: apBefore) &&
      SkillMastery.mastered(level: level, apSpent: apAfter);
}
