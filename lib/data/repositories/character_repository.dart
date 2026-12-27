import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/character_summary.dart';
import 'package:questvale/data/models/character_tag.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/todo_tag.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:sqflite/sqflite.dart';

class CharacterRepository {
  final Database db;

  late EquipmentRepository equipmentRepository;

  CharacterRepository({required this.db}) {
    equipmentRepository = EquipmentRepository(db: db);
  }

  // The active character: the newest lastPlayedAt (vault: Character
  // Select). Null when there are no characters yet (a fresh install).
  Future<Character?> getActiveCharacter() async {
    final id = await getActiveCharacterId();
    return id == null ? null : getCharacterById(id);
  }

  // Ties (and characters never played) fall back to creation order, so
  // there is always exactly one answer while any character exists.
  Future<String?> getActiveCharacterId() async {
    final rows = await db.query(
      Character.characterTableName,
      columns: [Character.idColumnName],
      orderBy: '${Character.lastPlayedAtColumnName} IS NULL, '
          '${Character.lastPlayedAtColumnName} DESC, '
          '${Character.createdAtColumnName}, rowid',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first[Character.idColumnName] as String;
  }

  // Makes [id] the active character.
  Future<void> markPlayed(String id, {DateTime? now}) async {
    await db.update(
      Character.characterTableName,
      {
        Character.lastPlayedAtColumnName:
            (now ?? DateTime.now()).millisecondsSinceEpoch,
      },
      where: '${Character.idColumnName} = ?',
      whereArgs: [id],
    );
  }

  Future<int> countCharacters() async {
    final rows = await db
        .rawQuery('SELECT COUNT(*) AS n FROM ${Character.characterTableName}');
    return rows.first['n'] as int;
  }

  // Every character, in the order they were created, with what the select
  // page shows. One query; no gear or skills are loaded.
  Future<List<CharacterSummary>> getCharacterSummaries() async {
    const c = Character.characterTableName;
    const q = Quest.questTableName;
    final rows = await db.rawQuery('''
      SELECT $c.${Character.idColumnName} AS id,
             $c.${Character.nameColumnName} AS name,
             $c.${Character.characterClassColumnName} AS characterClass,
             $c.${Character.levelColumnName} AS level,
             $c.${Character.lastPlayedAtColumnName} AS lastPlayedAt,
             EXISTS (SELECT 1 FROM $q
                     WHERE $q.${Quest.characterIdColumnName} = $c.${Character.idColumnName}
                       AND $q.${Quest.completedAtColumnName} IS NULL) AS inQuest
      FROM $c
      ORDER BY $c.${Character.createdAtColumnName}, $c.rowid
    ''');
    return [
      for (final row in rows)
        CharacterSummary(
          id: row['id'] as String,
          name: row['name'] as String,
          characterClass: CharacterClass.values[row['characterClass'] as int],
          level: row['level'] as int,
          lastPlayedAt: row['lastPlayedAt'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(row['lastPlayedAt'] as int),
          inQuest: (row['inQuest'] as int) == 1,
        ),
    ];
  }

  // GET by id
  Future<Character> getCharacterById(String id) async {
    final characterMaps = await db.query(
      Character.characterTableName,
      where: '${Character.idColumnName} = ?',
      whereArgs: [id],
      limit: 1,
    );
    final character = await _getCharacterFromMap(characterMaps[0]);
    return character;
  }

  // UPDATE by character
  Future<Character> updateCharacter(Character updateCharacter) async {
    await db.update(
      Character.characterTableName,
      updateCharacter.toMap(),
      where: '${Character.idColumnName} = ?',
      whereArgs: [updateCharacter.id],
    );
    final character = await getCharacterById(updateCharacter.id);
    return character;
  }

  // INSERT character
  Future<void> insertCharacter(Character insertCharacter) async {
    await db.insert(
      Character.characterTableName,
      insertCharacter.toMap(),
    );
  }

  // CHARACTER TAGS METHODS
  Future<List<CharacterTag>> getCharacterTags(String characterId) async {
    final tagMaps = await db.query(
      CharacterTag.characterTagTableName,
      where: '${CharacterTag.characterIdColumnName} = ?',
      whereArgs: [characterId],
    );

    return [
      for (final tagMap in tagMaps)
        CharacterTag(
          id: tagMap[CharacterTag.idColumnName] as String,
          characterId: tagMap[CharacterTag.characterIdColumnName] as String,
          name: tagMap[CharacterTag.nameColumnName] as String,
        ),
    ];
  }

  Future<void> createCharacterTag(CharacterTag tag) async {
    await db.insert(
      CharacterTag.characterTagTableName,
      tag.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateCharacterTag(CharacterTag tag) async {
    await db.update(
      CharacterTag.characterTagTableName,
      tag.toMap(),
      where: '${CharacterTag.idColumnName} = ?',
      whereArgs: [tag.id],
    );
  }

  Future<void> deleteCharacterTag(CharacterTag tag) async {
    await db.delete(
      CharacterTag.characterTagTableName,
      where: '${CharacterTag.idColumnName} = ?',
      whereArgs: [tag.id],
    );
  }

  // Deletes every tag the character owns, and any TodoTags rows
  // referencing them so no todo is left pointing at a deleted tag.
  Future<void> deleteAllTags(String characterId) async {
    final tags = await getCharacterTags(characterId);
    if (tags.isEmpty) return;
    final tagIds = tags.map((tag) => tag.id).toList();
    await db.delete(
      TodoTag.todoTagTableName,
      where:
          '${TodoTag.characterTagIdColumnName} IN (${List.filled(tagIds.length, '?').join(',')})',
      whereArgs: tagIds,
    );
    await db.delete(
      CharacterTag.characterTagTableName,
      where: '${CharacterTag.characterIdColumnName} = ?',
      whereArgs: [characterId],
    );
  }

  Future<void> printCharacters() async {
    final characterMaps = await db.query(Character.characterTableName);
  }

  Future<Character> _getCharacterFromMap(Map<String, Object?> map) async {
    final skills =
        await getSkillsByCharacterId(map[Character.idColumnName] as String);
    final skillSlot1 = map[Character.skillSlot1ColumnName] as String?;
    final activeSkillSlot1 =
        skillSlot1 != null ? await getSkillById(skillSlot1) : null;
    final skillSlot2 = map[Character.skillSlot2ColumnName] as String?;
    final activeSkillSlot2 =
        skillSlot2 != null ? await getSkillById(skillSlot2) : null;
    final skillSlot3 = map[Character.skillSlot3ColumnName] as String?;
    final activeSkillSlot3 =
        skillSlot3 != null ? await getSkillById(skillSlot3) : null;
    final skillSlot4 = map[Character.skillSlot4ColumnName] as String?;
    final activeSkillSlot4 =
        skillSlot4 != null ? await getSkillById(skillSlot4) : null;
    final skillSlot5 = map[Character.skillSlot5ColumnName] as String?;
    final activeSkillSlot5 =
        skillSlot5 != null ? await getSkillById(skillSlot5) : null;

    final equippedWeapon = map[Character.equippedWeaponColumnName] as String?;
    final weapon = equippedWeapon != null
        ? await equipmentRepository.getEquipmentById(equippedWeapon)
        : null;
    final equippedHelmet = map[Character.equippedHelmetColumnName] as String?;
    final helmet = equippedHelmet != null
        ? await equipmentRepository.getEquipmentById(equippedHelmet)
        : null;
    final equippedChestplate =
        map[Character.equippedChestplateColumnName] as String?;
    final chestplate = equippedChestplate != null
        ? await equipmentRepository.getEquipmentById(equippedChestplate)
        : null;
    final equippedGloves = map[Character.equippedGlovesColumnName] as String?;
    final gloves = equippedGloves != null
        ? await equipmentRepository.getEquipmentById(equippedGloves)
        : null;
    final equippedBoots = map[Character.equippedBootsColumnName] as String?;
    final boots = equippedBoots != null
        ? await equipmentRepository.getEquipmentById(equippedBoots)
        : null;
    final equippedAmulet = map[Character.equippedAmuletColumnName] as String?;
    final amulet = equippedAmulet != null
        ? await equipmentRepository.getEquipmentById(equippedAmulet)
        : null;
    final equippedRing1 = map[Character.equippedRing1ColumnName] as String?;
    final ring1 = equippedRing1 != null
        ? await equipmentRepository.getEquipmentById(equippedRing1)
        : null;
    final equippedRing2 = map[Character.equippedRing2ColumnName] as String?;
    final ring2 = equippedRing2 != null
        ? await equipmentRepository.getEquipmentById(equippedRing2)
        : null;

    final character = Character(
      id: map[Character.idColumnName] as String,
      name: map[Character.nameColumnName] as String,
      characterClass:
          CharacterClass.values[map[Character.characterClassColumnName] as int],
      level: map[Character.levelColumnName] as int,
      gold: map[Character.goldColumnName] as int,
      currentExp: map[Character.currentExpColumnName] as int,
      currentHealth: map[Character.currentHealthColumnName] as int,
      actionPoints: map[Character.actionPointsColumnName] as int,
      equippedWeapon: weapon,
      equippedHelmet: helmet,
      equippedChestplate: chestplate,
      equippedGloves: gloves,
      equippedBoots: boots,
      equippedAmulet: amulet,
      equippedRing1: ring1,
      equippedRing2: ring2,
      skills: skills,
      activeSkillSlot1: activeSkillSlot1,
      activeSkillSlot2: activeSkillSlot2,
      activeSkillSlot3: activeSkillSlot3,
      activeSkillSlot4: activeSkillSlot4,
      activeSkillSlot5: activeSkillSlot5,
      dailyApEarned: map[Character.dailyApEarnedColumnName] as int? ?? 0,
      dailyApEarnedDate: map[Character.dailyApEarnedDateColumnName] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              map[Character.dailyApEarnedDateColumnName] as int)
          : null,
      themeId: map[Character.themeIdColumnName] as String? ?? DEFAULT_THEME_ID,
      combatStatusCardExpanded:
          map[Character.combatStatusCardExpandedColumnName] != 0,
      skillPoints: map[Character.skillPointsColumnName] as int? ?? 0,
    );
    return character;
  }

  // CHARACTER STATS METHODS
  Future<CharacterStats> getCharacterStats(String characterId) async {
    final maps = await db.query(
      CharacterStats.characterStatsTableName,
      where: '${CharacterStats.characterIdColumnName} = ?',
      whereArgs: [characterId],
      limit: 1,
    );
    if (maps.isEmpty) {
      final stats = CharacterStats(characterId: characterId);
      await db.insert(CharacterStats.characterStatsTableName, stats.toMap());
      return stats;
    }
    final map = maps[0];
    return CharacterStats(
      characterId: map[CharacterStats.characterIdColumnName] as String,
      longestStreakAchieved:
          map[CharacterStats.longestStreakAchievedColumnName] as int? ?? 0,
      totalCompleted: map[CharacterStats.totalCompletedColumnName] as int? ?? 0,
    );
  }

  Future<void> updateCharacterStats(CharacterStats stats) async {
    await db.update(
      CharacterStats.characterStatsTableName,
      stats.toMap(),
      where: '${CharacterStats.characterIdColumnName} = ?',
      whereArgs: [stats.characterId],
    );
  }

  // MAGE MOTES METHODS
  // Same lazy-create-on-first-read shape as getCharacterStats above — a
  // character (in practice, any Mage) with no row yet just means "no motes
  // banked," not a missing-data error.
  Future<MageMotes> getMageMotes(String characterId) async {
    final maps = await db.query(
      MageMotes.mageMotesTableName,
      where: '${MageMotes.characterIdColumnName} = ?',
      whereArgs: [characterId],
      limit: 1,
    );
    if (maps.isEmpty) {
      final motes = MageMotes(characterId: characterId);
      await db.insert(MageMotes.mageMotesTableName, motes.toMap());
      return motes;
    }
    final map = maps[0];
    return MageMotes(
      characterId: map[MageMotes.characterIdColumnName] as String,
      fireMotes: map[MageMotes.fireMotesColumnName] as int? ?? 0,
      iceMotes: map[MageMotes.iceMotesColumnName] as int? ?? 0,
      lastBanked: map[MageMotes.lastBankedColumnName] == null
          ? null
          : MoteElement.values[map[MageMotes.lastBankedColumnName] as int],
    );
  }

  Future<void> updateMageMotes(MageMotes motes) async {
    await db.update(
      MageMotes.mageMotesTableName,
      motes.toMap(),
      where: '${MageMotes.characterIdColumnName} = ?',
      whereArgs: [motes.characterId],
    );
  }

  Future<void> insertCharacterSkill(CharacterSkill skill) async {
    await db.insert(CharacterSkill.characterSkillTableName, skill.toMap());
  }

  Future<void> updateCharacterSkill(CharacterSkill skill) async {
    await db.update(
      CharacterSkill.characterSkillTableName,
      skill.toMap(),
      where: '${CharacterSkill.idColumnName} = ?',
      whereArgs: [skill.id],
    );
  }

  // Adds [ap] to a skill's Mastery progress (MasteryService.recordCast).
  // Returns the updated row, or null if the character doesn't own it.
  Future<CharacterSkill?> addMasteryAp(
      String characterId, String skillId, int ap) async {
    await db.rawUpdate(
      'UPDATE ${CharacterSkill.characterSkillTableName} '
      'SET ${CharacterSkill.masteryApColumnName} = '
      '${CharacterSkill.masteryApColumnName} + ? '
      'WHERE ${CharacterSkill.characterIdColumnName} = ? '
      'AND ${CharacterSkill.skillIdColumnName} = ?',
      [ap, characterId, skillId],
    );
    final rows = await db.query(
      CharacterSkill.characterSkillTableName,
      where: '${CharacterSkill.characterIdColumnName} = ? '
          'AND ${CharacterSkill.skillIdColumnName} = ?',
      whereArgs: [characterId, skillId],
      limit: 1,
    );
    return rows.isEmpty ? null : _getSkillFromMap(rows.first);
  }

  Future<List<CharacterSkill>> getSkillsByCharacterId(
      String characterId) async {
    final skillMaps = await db.query(
      CharacterSkill.characterSkillTableName,
      where: '${CharacterSkill.characterIdColumnName} = ?',
      whereArgs: [characterId],
    );
    return skillMaps.map((skillMap) => _getSkillFromMap(skillMap)).toList();
  }

  Future<void> deleteAllSkillsForCharacter(String characterId) async {
    await db.delete(
      CharacterSkill.characterSkillTableName,
      where: '${CharacterSkill.characterIdColumnName} = ?',
      whereArgs: [characterId],
    );
  }

  Future<CharacterSkill?> getSkillById(String? skillId) async {
    if (skillId == null) return null;

    final skillMap = await db.query(
      CharacterSkill.characterSkillTableName,
      where: '${CharacterSkill.idColumnName} = ?',
      whereArgs: [skillId],
      limit: 1,
    );

    return skillMap.isEmpty ? null : _getSkillFromMap(skillMap.first);
  }

  CharacterSkill _getSkillFromMap(Map<String, Object?> map) {
    return CharacterSkill(
      id: map[CharacterSkill.idColumnName] as String,
      characterId: map[CharacterSkill.characterIdColumnName] as String,
      skillId: map[CharacterSkill.skillIdColumnName] as String,
      level: map[CharacterSkill.levelColumnName] as int,
      masteryAp: map[CharacterSkill.masteryApColumnName] as int? ?? 0,
      masteryTokens: map[CharacterSkill.masteryTokensColumnName] as int? ?? 0,
    );
  }
}
