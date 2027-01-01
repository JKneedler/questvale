import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/shop_service.dart';
import 'package:sqflite/sqflite.dart';

enum TokenMoveBlock { notMastered, noToken, full, inQuest, gold }

/// Spending Mastery Tokens (C13; vault: Skills Overview → Mastery, "Spending
/// tokens happens in the skill tree"). Tokens earned from achievements bank
/// on the character ([Character.bankedMasteryTokensColumnName]) and are
/// spent on Mastered skills, at most [SkillMastery.maxTokens] each.
/// - **Add** moves a banked token onto a Mastered skill: free, and allowed
///   in a quest too, since it's pure gain.
/// - **Move** takes a spent token from one Mastered skill to another for
///   1 Q of the character's current tier (the Forge and Shop's unit),
///   outside a quest only.
class MasteryTokenService {
  final Database db;
  final List<QuestZone> zones;

  MasteryTokenService({required this.db, required this.zones});

  /// The price of moving one token, in gold: 1 Q of [level]'s tier.
  int movePrice(int level) =>
      ForgeService.questGold(ShopService.currentTier(level, zones), zones);

  Future<int> bankedTokens(String characterId) =>
      AchievementRepository(db: db).getBankedTokens(characterId);

  /// A quest is running (finished ones wait on their summary and count as
  /// over, as for potions).
  Future<bool> inQuest(String characterId) async {
    final rows = await db.query(Quest.questTableName,
        columns: [Quest.completedAtColumnName],
        where: '${Quest.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    return rows.any((r) => r[Quest.completedAtColumnName] == null);
  }

  /// Spends one banked token on [skillId]. False when there's none banked,
  /// or the skill isn't Mastered or is full.
  Future<bool> addToken(String characterId, String skillId) =>
      db.transaction((txn) async {
        final repo = AchievementRepository(db: txn);
        if (await repo.getBankedTokens(characterId) <= 0) return false;
        final skill = await _skill(txn, characterId, skillId);
        if (skill == null || !SkillMastery.of(skill).canTakeToken) {
          return false;
        }
        await repo.addBankedTokens(characterId, -1);
        await _setTokens(txn, skill, skill.masteryTokens + 1);
        return true;
      });

  /// Why a token can't move from [from] to [to] now, or null if it can.
  TokenMoveBlock? moveBlock({
    required CharacterSkill from,
    required CharacterSkill to,
    required int gold,
    required int level,
    required bool inQuest,
  }) {
    if (inQuest) return TokenMoveBlock.inQuest;
    if (from.masteryTokens <= 0) return TokenMoveBlock.noToken;
    if (!SkillMastery.of(to).isMastered) return TokenMoveBlock.notMastered;
    if (!SkillMastery.of(to).canTakeToken) return TokenMoveBlock.full;
    if (gold < movePrice(level)) return TokenMoveBlock.gold;
    return null;
  }

  /// Moves one token from [fromSkillId] to [toSkillId] and takes the gold,
  /// all or nothing. False if [moveBlock] says no.
  Future<bool> moveToken(
          String characterId, String fromSkillId, String toSkillId) =>
      db.transaction((txn) async {
        if (fromSkillId == toSkillId) return false;
        final character = await _character(txn, characterId);
        final from = await _skill(txn, characterId, fromSkillId);
        final to = await _skill(txn, characterId, toSkillId);
        if (character == null || from == null || to == null) return false;
        final gold = character[Character.goldColumnName] as int? ?? 0;
        final level = character[Character.levelColumnName] as int? ?? 1;
        final questRows = await txn.query(Quest.questTableName,
            columns: [Quest.completedAtColumnName],
            where: '${Quest.characterIdColumnName} = ?',
            whereArgs: [characterId]);
        final inQuest =
            questRows.any((r) => r[Quest.completedAtColumnName] == null);
        if (moveBlock(
                from: from,
                to: to,
                gold: gold,
                level: level,
                inQuest: inQuest) !=
            null) {
          return false;
        }
        await txn.update(Character.characterTableName,
            {Character.goldColumnName: gold - movePrice(level)},
            where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
        await _setTokens(txn, from, from.masteryTokens - 1);
        await _setTokens(txn, to, to.masteryTokens + 1);
        return true;
      });

  Future<Map<String, Object?>?> _character(
      DatabaseExecutor txn, String characterId) async {
    final rows = await txn.query(Character.characterTableName,
        where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
    return rows.isEmpty ? null : rows.first;
  }

  Future<CharacterSkill?> _skill(
      DatabaseExecutor txn, String characterId, String skillId) async {
    final rows = await txn.query(CharacterSkill.characterSkillTableName,
        where: '${CharacterSkill.characterIdColumnName} = ? AND '
            '${CharacterSkill.skillIdColumnName} = ?',
        whereArgs: [characterId, skillId]);
    if (rows.isEmpty) return null;
    final map = rows.first;
    return CharacterSkill(
      id: map[CharacterSkill.idColumnName] as String,
      characterId: map[CharacterSkill.characterIdColumnName] as String,
      skillId: map[CharacterSkill.skillIdColumnName] as String,
      level: map[CharacterSkill.levelColumnName] as int,
      masteryAp: map[CharacterSkill.masteryApColumnName] as int? ?? 0,
      masteryTokens: map[CharacterSkill.masteryTokensColumnName] as int? ?? 0,
    );
  }

  Future<void> _setTokens(
          DatabaseExecutor txn, CharacterSkill skill, int tokens) =>
      txn.update(CharacterSkill.characterSkillTableName,
          {CharacterSkill.masteryTokensColumnName: tokens},
          where: '${CharacterSkill.idColumnName} = ?', whereArgs: [skill.id]);
}
