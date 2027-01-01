import 'package:questvale/data/models/achievement_progress.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:sqflite/sqflite.dart';

// What the save says about a character now, for the achievements that can
// be proven from state (vault: Achievements/Overview, "Retroactivity").
class AchievementState {
  final CharacterClass characterClass;
  final int level;
  final int totalCompleted;
  final int longestStreakAchieved;
  final List<CharacterSkill> skills;
  // Every item the character owns, and the ids of the worn ones.
  final List<Equipment> gear;
  final List<String> wornIds;
  final List<Rune> runes;
  final List<CharacterPotion> potions;
  final int flaskTier;

  const AchievementState({
    required this.characterClass,
    required this.level,
    this.totalCompleted = 0,
    this.longestStreakAchieved = 0,
    this.skills = const [],
    this.gear = const [],
    this.wornIds = const [],
    this.runes = const [],
    this.potions = const [],
    this.flaskTier = 1,
  });
}

// Achievement rows (C13): per-character counters, ladder progress, and the
// banked Mastery Tokens column on Characters (only written here).
class AchievementRepository {
  final DatabaseExecutor db;

  AchievementRepository({required this.db});

  static const _c = AchievementCounter.characterIdColumnName;
  static const _k = AchievementCounter.keyColumnName;
  static const _v = AchievementCounter.valueColumnName;

  // ---- Counters ----

  Future<int> getCounter(String characterId, String key) async {
    final rows = await db.query(AchievementCounter.tableName,
        columns: [_v],
        where: '$_c = ? AND $_k = ?',
        whereArgs: [characterId, key]);
    return rows.isEmpty ? 0 : rows.first[_v] as int;
  }

  Future<Map<String, int>> getCounters(String characterId) async {
    final rows = await db.query(AchievementCounter.tableName,
        where: '$_c = ?', whereArgs: [characterId]);
    return {for (final r in rows) r[_k] as String: r[_v] as int};
  }

  Future<void> _ensure(String characterId, String key) => db.rawInsert(
      'INSERT OR IGNORE INTO ${AchievementCounter.tableName} '
      '($_c, $_k, $_v) VALUES (?, ?, 0)',
      [characterId, key]);

  // Adds [by] to the counter; returns its new value.
  Future<int> addToCounter(String characterId, String key, int by) async {
    await _ensure(characterId, key);
    await db.rawUpdate(
        'UPDATE ${AchievementCounter.tableName} SET $_v = $_v + ? '
        'WHERE $_c = ? AND $_k = ?',
        [by, characterId, key]);
    return getCounter(characterId, key);
  }

  // Raises the counter to [value] if that's higher; returns whether it
  // rose.
  Future<bool> raiseCounter(String characterId, String key, int value) async {
    await _ensure(characterId, key);
    final changed = await db.rawUpdate(
        'UPDATE ${AchievementCounter.tableName} SET $_v = ? '
        'WHERE $_c = ? AND $_k = ? AND $_v < ?',
        [value, characterId, key, value]);
    return changed > 0;
  }

  Future<void> setCounter(String characterId, String key, int value) =>
      db.insert(
          AchievementCounter.tableName, {_c: characterId, _k: key, _v: value},
          conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteCounter(String characterId, String key) =>
      db.delete(AchievementCounter.tableName,
          where: '$_c = ? AND $_k = ?', whereArgs: [characterId, key]);

  // ---- Progress ----

  Future<List<AchievementProgress>> getProgress(String characterId) async {
    final rows = await db.query(AchievementProgress.tableName,
        where: '${AchievementProgress.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    return [for (final r in rows) AchievementProgress.fromMap(r)];
  }

  Future<void> upsertProgress(AchievementProgress progress) =>
      db.insert(AchievementProgress.tableName, progress.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);

  // Every ladder's earned steps marked announced (the backfill, shown as
  // one summary instead), or one ladder's.
  Future<void> markAnnounced(String characterId, {String? achievementId}) =>
      db.rawUpdate(
          'UPDATE ${AchievementProgress.tableName} SET '
          '${AchievementProgress.announcedStepColumnName} = '
          '${AchievementProgress.stepReachedColumnName} '
          'WHERE ${AchievementProgress.characterIdColumnName} = ?'
          '${achievementId == null ? '' : ' AND ${AchievementProgress.achievementIdColumnName} = ?'}',
          [characterId, if (achievementId != null) achievementId]);

  Future<void> markSeen(String characterId, {String? achievementId}) =>
      db.rawUpdate(
          'UPDATE ${AchievementProgress.tableName} SET '
          '${AchievementProgress.seenStepColumnName} = '
          '${AchievementProgress.stepReachedColumnName} '
          'WHERE ${AchievementProgress.characterIdColumnName} = ?'
          '${achievementId == null ? '' : ' AND ${AchievementProgress.achievementIdColumnName} = ?'}',
          [characterId, if (achievementId != null) achievementId]);

  // ---- Banked Mastery Tokens ----

  Future<int> getBankedTokens(String characterId) async {
    final rows = await db.query(Character.characterTableName,
        columns: [Character.bankedMasteryTokensColumnName],
        where: '${Character.idColumnName} = ?',
        whereArgs: [characterId]);
    if (rows.isEmpty) return 0;
    return rows.first[Character.bankedMasteryTokensColumnName] as int? ?? 0;
  }

  // Adds [by] (negative to spend), never below 0.
  Future<void> addBankedTokens(String characterId, int by) => db.rawUpdate(
      'UPDATE ${Character.characterTableName} SET '
      '${Character.bankedMasteryTokensColumnName} = '
      'MAX(0, ${Character.bankedMasteryTokensColumnName} + ?) '
      'WHERE ${Character.idColumnName} = ?',
      [by, characterId]);

  // Clears a character's achievements (the dev kit's reset).
  Future<void> deleteAll(String characterId) async {
    await db.delete(AchievementCounter.tableName,
        where: '$_c = ?', whereArgs: [characterId]);
    await db.delete(AchievementProgress.tableName,
        where: '${AchievementProgress.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    await db.update(Character.characterTableName,
        {Character.bankedMasteryTokensColumnName: 0},
        where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
  }

  // ---- State ----

  // Null if there's no such character.
  Future<AchievementState?> readState(String characterId) async {
    final chars = await db.query(Character.characterTableName,
        where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
    if (chars.isEmpty) return null;
    final c = chars.first;
    final stats = await db.query(CharacterStats.characterStatsTableName,
        where: '${CharacterStats.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    final skills = await db.query(CharacterSkill.characterSkillTableName,
        where: '${CharacterSkill.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    final gear = await db.query(Equipment.equipmentTableName,
        columns: [
          Equipment.idColumnName,
          Equipment.characterIdColumnName,
          Equipment.rarityColumnName,
          Equipment.typeColumnName,
          Equipment.tierColumnName,
        ],
        where: '${Equipment.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    final runes = await db.query(Rune.tableName,
        where: '${Rune.characterIdColumnName} = ?', whereArgs: [characterId]);
    final potions = await db.query(CharacterPotion.tableName,
        where: '${CharacterPotion.characterIdColumnName} = ?',
        whereArgs: [characterId]);
    const wornColumns = [
      Character.equippedWeaponColumnName,
      Character.equippedHelmetColumnName,
      Character.equippedChestplateColumnName,
      Character.equippedGlovesColumnName,
      Character.equippedBootsColumnName,
      Character.equippedAmuletColumnName,
      Character.equippedRing1ColumnName,
      Character.equippedRing2ColumnName,
    ];
    return AchievementState(
      characterClass:
          CharacterClass.values[c[Character.characterClassColumnName] as int],
      level: c[Character.levelColumnName] as int,
      totalCompleted: stats.isEmpty
          ? 0
          : stats.first[CharacterStats.totalCompletedColumnName] as int? ?? 0,
      longestStreakAchieved: stats.isEmpty
          ? 0
          : stats.first[CharacterStats.longestStreakAchievedColumnName]
                  as int? ??
              0,
      skills: [
        for (final r in skills)
          CharacterSkill(
            id: r[CharacterSkill.idColumnName] as String,
            characterId: characterId,
            skillId: r[CharacterSkill.skillIdColumnName] as String,
            level: r[CharacterSkill.levelColumnName] as int,
            masteryAp: r[CharacterSkill.masteryApColumnName] as int? ?? 0,
            masteryTokens:
                r[CharacterSkill.masteryTokensColumnName] as int? ?? 0,
          ),
      ],
      gear: [
        for (final r in gear)
          Equipment(
            id: r[Equipment.idColumnName] as String,
            characterId: characterId,
            rarity: Rarity.values[r[Equipment.rarityColumnName] as int],
            type: EquipmentType.values[r[Equipment.typeColumnName] as int],
            tier: r[Equipment.tierColumnName] as int? ?? 1,
            attackPower: 0,
            damageType: DamageType.physical,
            armorValue: 0,
            statModifiers: const [],
          ),
      ],
      wornIds: [
        for (final col in wornColumns)
          if (c[col] != null) c[col] as String,
      ],
      runes: [for (final r in runes) Rune.fromMap(r)],
      potions: [for (final r in potions) CharacterPotion.fromMap(r)],
      flaskTier: c[Character.flaskTierColumnName] as int? ?? 1,
    );
  }
}
