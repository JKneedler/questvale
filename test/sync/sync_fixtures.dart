import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> freshDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: QuestvaleDB.version,
        singleInstance: false,
        onCreate: (db, _) => QuestvaleDB.createTables(db),
      ),
    );

// Every row of every table, for comparing whole DBs.
Future<Map<String, List<Map<String, Object?>>>> dumpDb(Database db) async {
  final tables = await db.rawQuery("SELECT name FROM sqlite_master "
      "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name");
  return {
    for (final t in tables)
      t['name'] as String:
          await db.query(t['name'] as String, orderBy: 'rowid'),
  };
}

// A character with a row in every table its unit covers: a tagged to-do
// with a reminder, a quest mid-fight (enemy, attack and cooldown timers,
// statuses and markers on both sides, a reward with an item and a
// material, a potion drunk), gear with a modifier and a rune, materials,
// potions, shop stock, achievements, skills, stats and every class resource; plus a
// combat event and a CharacterSync row, which stay on the device.
Future<void> fillCharacter(Database db, String c, String p,
    {bool isTest = false, int gold = 100}) async {
  final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
  await db.insert('Characters', {
    ...Character(
      id: c,
      name: 'Name $p',
      characterClass: CharacterClass.mage,
      level: 12,
      gold: gold,
      currentExp: 40,
      currentHealth: 61,
      actionPoints: 12,
      themeId: 'violet-dusk',
    ).toMap(),
    'isTest': isTest ? 1 : 0,
  });
  await db.insert('CharacterStats',
      {'characterId': c, 'longestStreakAchieved': 3, 'totalCompleted': 9});
  await db.insert('MageMotes', {'characterId': c, 'fireMotes': 2});
  await db.insert('WarriorRage', {'characterId': c, 'rage': 5});
  await db.insert('RogueShadow', {'characterId': c, 'shadow': 72.5});
  await db.insert('CharacterSkill', {
    'id': '${p}skill',
    'characterId': c,
    'skillId': 'mage-1-arcane_bolt',
    'level': 2
  });
  await db.insert('Todos', {'id': '${p}todo', 'characterId': c, 'name': 'T'});
  await db.insert(
      'CharacterTags', {'id': '${p}tag', 'characterId': c, 'name': 'Work'});
  await db.insert('TodoTags',
      {'id': '${p}tt', 'todoId': '${p}todo', 'characterTagId': '${p}tag'});
  await db.insert('TodoReminders',
      {'id': '${p}rem', 'todoId': '${p}todo', 'dateTime': now});
  await db.insert('Quests', {
    'id': '${p}q',
    'characterId': c,
    'zone': 'fieldlands',
    'numFloors': 1,
    'numEncountersCurFloor': 1,
    'curFloor': 1,
    'curEncounterNum': 1,
    'createdAt': now,
  });
  await db.insert('Encounters', {
    'id': '${p}enc',
    'encounterType': 0,
    'questId': '${p}q',
    'createdAt': now
  });
  await db.insert('Enemies', {
    'id': '${p}enemy',
    'enemyDataId': 'rat',
    'encounterId': '${p}enc',
    'currentHealth': 5,
    'position': 0
  });
  for (final t in [
    ['${p}move', '${p}enemy', '${p}enc', ScheduledTimerKind.enemyMove.index],
    [
      '${p}cd',
      '$c:mage-1-arcane_bolt',
      '',
      ScheduledTimerKind.skillCooldown.index
    ],
  ]) {
    await db.insert('ScheduledTimers', {
      'id': t[0],
      'ownerId': t[1],
      'encounterId': t[2],
      'kind': t[3],
      'payload': '',
      'remainingWorkMs': 1,
      'segmentStartedAt': now,
      'nextTriggerAt': now,
    });
  }
  for (final owner in [c, '${p}enemy']) {
    await db
        .insert('StatusEffectInstances', {'ownerId': owner, 'effectType': 0});
    await db.insert('CombatMarkers', {'ownerId': owner, 'markerType': 0});
  }
  await db.insert('EncounterRewards', {
    'id': '${p}rw',
    'encounterId': '${p}enc',
    'questId': '${p}q',
    'xp': 1,
    'gold': 1
  });
  await db.insert('Equipments', {
    'id': '${p}gear',
    'characterId': c,
    'rarity': 0,
    'type': 0,
    'tier': 1,
    'attackPower': 1,
    'damageType': 0,
    'armorValue': 0,
  });
  await db.insert('StatModifiers',
      {'id': '${p}mod', 'location': 0, 'equipmentId': '${p}gear', 'type': 0});
  await db.insert('StatModifiers',
      {'id': '${p}cmod', 'location': 1, 'characterId': c, 'type': 1});
  await db.insert('Runes', {
    'id': '${p}rune',
    'characterId': c,
    'type': 0,
    'rarity': 0,
    'equipmentId': '${p}gear',
    'socketIndex': 0
  });
  await db.insert('EquipmentEncounterRewards', {
    'id': '${p}eer',
    'encounterRewardId': '${p}rw',
    'equipmentId': '${p}gear'
  });
  await db.insert('EncounterRewardMaterials', {
    'id': '${p}erm',
    'encounterRewardId': '${p}rw',
    'questId': '${p}q',
    'materialId': 'copper-shard',
    'quantity': 1
  });
  await db.insert('CharacterMaterials',
      {'characterId': c, 'materialId': 'copper-shard', 'quantity': 3});
  await db.insert('CharacterPotions',
      {'characterId': c, 'potionId': 'swiftness', 'level': 1, 'slot': 0});
  await db.insert('QuestPotions', {
    'questId': '${p}q',
    'characterId': c,
    'potionId': 'swiftness',
    'level': 1
  });
  await db.insert('ShopStock', {
    'characterId': c,
    'slot': 0,
    'periodStart': now,
    'kind': 0,
    'rarity': 0,
    'tier': 1,
  });
  await db.insert('AchievementCounters',
      {'characterId': c, 'key': 'questsCleared', 'value': 2});
  await db.insert('AchievementProgress', {
    'characterId': c,
    'achievementId': 'quests_cleared',
    'stepReached': 1,
    'earnedAt': now,
  });
  await db.insert(
      'CombatEvents', {'characterId': c, 'at': now, 'kind': 0, 'amount': 3});
  await db.insert('CharacterSync',
      {'characterId': c, 'held': 1, 'lastUploadedHash': 'abc'});
}
