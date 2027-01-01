import 'package:sqflite/sqflite.dart';

// A character and every row it owns: the unit that is backed up, restored
// and handed between devices (vault: Accounts and Data Ownership, "The
// character is the unit of sync"; Cloud Sync).
//
// Each table says how its rows reach a character, as a WHERE clause whose
// `?`s are all the character id. Subqueries name the parent tables, so the
// unit can be read from any DB holding the same schema (the scratch DB a
// restore migrates in, too). `test/sync/character_unit_test.dart` checks
// that every table in the schema is either here or in [deviceOnlyTables],
// and that [delete] removes exactly what CharacterRepository.deleteCharacter
// does. When a table is added, it goes in one list or the other.
class UnitTable {
  final String name;
  final String where;

  const UnitTable(this.name, this.where);

  int get _marks => '?'.allMatches(where).length;

  List<Object?> args(String characterId) => List.filled(_marks, characterId);
}

const _quests = 'SELECT id FROM Quests WHERE characterId = ?';
const _encounters = 'SELECT id FROM Encounters WHERE questId IN ($_quests)';
const _enemies = 'SELECT id FROM Enemies WHERE encounterId IN ($_encounters)';
const _rewards = 'SELECT id FROM EncounterRewards WHERE questId IN ($_quests)';
const _todos = 'SELECT id FROM Todos WHERE characterId = ?';
const _tags = 'SELECT id FROM CharacterTags WHERE characterId = ?';
const _gear = 'SELECT id FROM Equipments WHERE characterId = ?';

class CharacterUnit {
  // Children before parents: [delete] runs in this order, and every
  // subquery's parent table is still intact when its children go.
  static const tables = <UnitTable>[
    UnitTable('TodoReminders', 'todoId IN ($_todos)'),
    UnitTable('TodoTags', 'todoId IN ($_todos) OR characterTagId IN ($_tags)'),
    UnitTable('Todos', 'characterId = ?'),
    UnitTable('CharacterTags', 'characterId = ?'),
    // Enemy moves and status ticks hang off an encounter; skill cooldowns
    // are owned by "{characterId}:{skillId}".
    UnitTable('ScheduledTimers',
        "encounterId IN ($_encounters) OR ownerId = ? OR ownerId LIKE ? || ':%'"),
    UnitTable('StatusEffectInstances', 'ownerId = ? OR ownerId IN ($_enemies)'),
    UnitTable('CombatMarkers', 'ownerId = ? OR ownerId IN ($_enemies)'),
    UnitTable('EquipmentEncounterRewards', 'encounterRewardId IN ($_rewards)'),
    UnitTable('EncounterRewardMaterials', 'questId IN ($_quests)'),
    UnitTable('EncounterRewards', 'questId IN ($_quests)'),
    UnitTable('Enemies', 'encounterId IN ($_encounters)'),
    UnitTable('Encounters', 'questId IN ($_quests)'),
    UnitTable('QuestPotions', 'characterId = ?'),
    UnitTable('Quests', 'characterId = ?'),
    UnitTable('StatModifiers', 'characterId = ? OR equipmentId IN ($_gear)'),
    UnitTable('Runes', 'characterId = ?'),
    UnitTable('Equipments', 'characterId = ?'),
    UnitTable('CharacterPotions', 'characterId = ?'),
    UnitTable('ShopStock', 'characterId = ?'),
    UnitTable('CharacterSkill', 'characterId = ?'),
    UnitTable('CharacterStats', 'characterId = ?'),
    UnitTable('MageMotes', 'characterId = ?'),
    UnitTable('WarriorRage', 'characterId = ?'),
    UnitTable('RogueShadow', 'characterId = ?'),
    UnitTable('CharacterMaterials', 'characterId = ?'),
    UnitTable('AchievementCounters', 'characterId = ?'),
    UnitTable('AchievementProgress', 'characterId = ?'),
    UnitTable('Characters', 'id = ?'),
  ];

  // Tables that never leave the device (vault: Accounts and Data
  // Ownership). CombatEvents and CharacterSync still reach a character, so
  // deleting one clears them separately.
  static const deviceOnlyTables = <String>{
    'AppSettings',
    'CombatEvents',
    'CharacterSync',
  };

  // Every row of the character's unit, by table. Rows come back in rowid
  // order, so the same data always reads the same way.
  static Future<Map<String, List<Map<String, Object?>>>> read(
      DatabaseExecutor db, String characterId) async {
    final rows = <String, List<Map<String, Object?>>>{};
    for (final table in tables) {
      rows[table.name] = await db.query(table.name,
          where: table.where,
          whereArgs: table.args(characterId),
          orderBy: 'rowid');
    }
    return rows;
  }

  // Removes the character's unit (not its device-only rows).
  static Future<void> delete(DatabaseExecutor db, String characterId) async {
    for (final table in tables) {
      await db.delete(table.name,
          where: table.where, whereArgs: table.args(characterId));
    }
  }
}
