import 'package:questvale/data/models/achievement_progress.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/character_summary.dart';
import 'package:questvale/data/models/character_tag.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/todo_tag.dart';
import 'package:questvale/data/models/character_material.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/equipment_encounter_reward.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/todo_reminder.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/models/character_sync.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/data/models/shop_offer.dart';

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

  // Counts real characters by default; [test] counts test characters
  // instead (they have their own cap; vault: Account Page, "Test
  // characters").
  Future<int> countCharacters({bool test = false}) async {
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM ${Character.characterTableName} '
        'WHERE ${Character.isTestColumnName} = ?',
        [test ? 1 : 0]);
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
             $c.${Character.isTestColumnName} AS isTest,
             EXISTS (SELECT 1 FROM $q
                     WHERE $q.${Quest.characterIdColumnName} = $c.${Character.idColumnName}
                       AND $q.${Quest.completedAtColumnName} IS NULL) AS inQuest,
             EXISTS (SELECT 1 FROM ${CharacterSync.tableName} s
                     WHERE s.${CharacterSync.characterIdColumnName} = $c.${Character.idColumnName}
                       AND s.${CharacterSync.heldColumnName} = 0) AS heldElsewhere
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
          isTest: (row['isTest'] as int? ?? 0) == 1,
          heldElsewhere: (row['heldElsewhere'] as int) == 1,
        ),
    ];
  }

  // The notifications a character has scheduled on this device, without
  // deleting anything: cancelled when another device takes the character
  // over (vault: Accounts and Data Ownership, "Two devices").
  Future<CharacterDeletion> notificationIds(String characterId) async {
    const t = ScheduledTimer.scheduledTimerTableName;
    final reminders = await db.rawQuery('''
      SELECT r.${TodoReminder.idColumnName} AS id
      FROM ${TodoReminder.todoReminderTableName} r
      JOIN ${Todo.todoTableName} t
        ON t.${Todo.idColumnName} = r.${TodoReminder.todoIdColumnName}
      WHERE t.${Todo.characterIdColumnName} = ?
    ''', [characterId]);
    final warnings = await db.rawQuery('''
      SELECT $t.${ScheduledTimer.idColumnName} AS id
      FROM $t
      JOIN ${Encounter.encounterTableName} e
        ON e.${Encounter.idColumnName} = $t.${ScheduledTimer.encounterIdColumnName}
      JOIN ${Quest.questTableName} q
        ON q.${Quest.idColumnName} = e.${Encounter.questIdColumnName}
      WHERE q.${Quest.characterIdColumnName} = ?
        AND $t.${ScheduledTimer.kindColumnName} = ${ScheduledTimerKind.enemyMove.index}
    ''', [characterId]);
    return CharacterDeletion(
      reminderIds: [for (final r in reminders) r['id'] as String],
      enemyWarningTimerIds: [for (final r in warnings) r['id'] as String],
    );
  }

  // A character's reminders still to come, with their to-do's name, to
  // schedule on this device after it arrived from the account.
  Future<List<MapEntry<TodoReminder, String>>> upcomingReminders(
      String characterId, DateTime after) async {
    final rows = await db.rawQuery('''
      SELECT r.*, t.${Todo.nameColumnName} AS todoName
      FROM ${TodoReminder.todoReminderTableName} r
      JOIN ${Todo.todoTableName} t
        ON t.${Todo.idColumnName} = r.${TodoReminder.todoIdColumnName}
      WHERE t.${Todo.characterIdColumnName} = ?
        AND r.${TodoReminder.dateTimeColumnName} > ?
    ''', [characterId, after.millisecondsSinceEpoch]);
    return [
      for (final r in rows)
        MapEntry(
          TodoReminder(
            id: r[TodoReminder.idColumnName] as String,
            todoId: r[TodoReminder.todoIdColumnName] as String,
            dateTime: DateTime.fromMillisecondsSinceEpoch(
                r[TodoReminder.dateTimeColumnName] as int),
            reminderType: r[TodoReminder.reminderTypeColumnName] == null
                ? null
                : ReminderType
                    .values[r[TodoReminder.reminderTypeColumnName] as int],
          ),
          r['todoName'] as String,
        ),
    ];
  }

  // DELETE a character and every row it owns, in one transaction (vault:
  // Character Select, "Deleting a character"). Returns the ids whose
  // notifications the caller must cancel: to-do reminders and enemy
  // attack warnings (each scheduled under its own id).
  Future<CharacterDeletion> deleteCharacter(String characterId) =>
      db.transaction((txn) async {
        Future<List<String>> idsWhere(
            String table, String idColumn, String column, List<String> values,
            {String? extraWhere}) async {
          if (values.isEmpty) return const [];
          final rows = await txn.query(table,
              columns: [idColumn],
              where: '$column IN (${_marks(values)})'
                  '${extraWhere == null ? '' : ' AND $extraWhere'}',
              whereArgs: values);
          return [for (final r in rows) r[idColumn] as String];
        }

        Future<void> deleteWhere(
            String table, String column, List<String> values) async {
          if (values.isEmpty) return;
          await txn.delete(table,
              where: '$column IN (${_marks(values)})', whereArgs: values);
        }

        final me = [characterId];

        // To-dos, their reminders and tags.
        final todoIds = await idsWhere(Todo.todoTableName, Todo.idColumnName,
            Todo.characterIdColumnName, me);
        final reminderIds = await idsWhere(TodoReminder.todoReminderTableName,
            TodoReminder.idColumnName, TodoReminder.todoIdColumnName, todoIds);
        final tagIds = await idsWhere(CharacterTag.characterTagTableName,
            CharacterTag.idColumnName, CharacterTag.characterIdColumnName, me);
        await deleteWhere(TodoReminder.todoReminderTableName,
            TodoReminder.todoIdColumnName, todoIds);
        await deleteWhere(
            TodoTag.todoTagTableName, TodoTag.todoIdColumnName, todoIds);
        await deleteWhere(
            TodoTag.todoTagTableName, TodoTag.characterTagIdColumnName, tagIds);
        await deleteWhere(Todo.todoTableName, Todo.characterIdColumnName, me);
        await deleteWhere(CharacterTag.characterTagTableName,
            CharacterTag.characterIdColumnName, me);

        // Quests and everything hanging off them.
        final questIds = await idsWhere(Quest.questTableName,
            Quest.idColumnName, Quest.characterIdColumnName, me);
        final encounterIds = await idsWhere(Encounter.encounterTableName,
            Encounter.idColumnName, Encounter.questIdColumnName, questIds);
        final enemyIds = await idsWhere(Enemy.enemyTableName,
            Enemy.idColumnName, Enemy.encounterIdColumnName, encounterIds);
        final rewardIds = await idsWhere(
            EncounterReward.encounterRewardTableName,
            EncounterReward.idColumnName,
            EncounterReward.questIdColumnName,
            questIds);
        final warningTimerIds = await idsWhere(
            ScheduledTimer.scheduledTimerTableName,
            ScheduledTimer.idColumnName,
            ScheduledTimer.encounterIdColumnName,
            encounterIds,
            extraWhere: '${ScheduledTimer.kindColumnName} = '
                '${ScheduledTimerKind.enemyMove.index}');
        await deleteWhere(ScheduledTimer.scheduledTimerTableName,
            ScheduledTimer.encounterIdColumnName, encounterIds);
        await txn.delete(ScheduledTimer.scheduledTimerTableName,
            where: '${ScheduledTimer.ownerIdColumnName} = ? '
                'OR ${ScheduledTimer.ownerIdColumnName} LIKE ?',
            whereArgs: [characterId, '$characterId:%']);
        final owners = [characterId, ...enemyIds];
        await deleteWhere(StatusEffectInstance.statusEffectInstanceTableName,
            StatusEffectInstance.ownerIdColumnName, owners);
        await deleteWhere(
            CombatMarker.tableName, CombatMarker.ownerIdColumnName, owners);
        await deleteWhere(
            EquipmentEncounterReward.equipmentEncounterRewardTableName,
            EquipmentEncounterReward.encounterRewardIdColumnName,
            rewardIds);
        await deleteWhere(EncounterRewardMaterial.tableName,
            EncounterRewardMaterial.questIdColumnName, questIds);
        await deleteWhere(EncounterReward.encounterRewardTableName,
            EncounterReward.questIdColumnName, questIds);
        await deleteWhere(
            Enemy.enemyTableName, Enemy.encounterIdColumnName, encounterIds);
        await deleteWhere(Encounter.encounterTableName,
            Encounter.questIdColumnName, questIds);
        await deleteWhere(
            Quest.questTableName, Quest.characterIdColumnName, me);

        // Gear and its modifiers.
        final equipmentIds = await idsWhere(Equipment.equipmentTableName,
            Equipment.idColumnName, Equipment.characterIdColumnName, me);
        await deleteWhere(StatModifier.statModifierTableName,
            StatModifier.equipmentIdColumnName, equipmentIds);
        await deleteWhere(StatModifier.statModifierTableName,
            StatModifier.characterIdColumnName, me);
        await deleteWhere(
            Equipment.equipmentTableName, Equipment.characterIdColumnName, me);
        await deleteWhere(Rune.tableName, Rune.characterIdColumnName, me);
        await deleteWhere(CharacterPotion.tableName,
            CharacterPotion.characterIdColumnName, me);
        await deleteWhere(
            QuestPotion.tableName, QuestPotion.characterIdColumnName, me);
        await deleteWhere(
            ShopOffer.tableName, ShopOffer.characterIdColumnName, me);

        // The character's own rows.
        await deleteWhere(CharacterSkill.characterSkillTableName,
            CharacterSkill.characterIdColumnName, me);
        await deleteWhere(CharacterStats.characterStatsTableName,
            CharacterStats.characterIdColumnName, me);
        await deleteWhere(
            MageMotes.mageMotesTableName, MageMotes.characterIdColumnName, me);
        await deleteWhere(
            WarriorRage.tableName, WarriorRage.characterIdColumnName, me);
        await deleteWhere(
            RogueShadow.tableName, RogueShadow.characterIdColumnName, me);
        await deleteWhere(CharacterMaterial.tableName,
            CharacterMaterial.characterIdColumnName, me);
        await deleteWhere(AchievementCounter.tableName,
            AchievementCounter.characterIdColumnName, me);
        await deleteWhere(AchievementProgress.tableName,
            AchievementProgress.characterIdColumnName, me);
        await deleteWhere(
            CombatEvent.tableName, CombatEvent.characterIdColumn, me);
        await deleteWhere(
            CharacterSync.tableName, CharacterSync.characterIdColumnName, me);
        await deleteWhere(
            Character.characterTableName, Character.idColumnName, me);

        return CharacterDeletion(
            reminderIds: reminderIds, enemyWarningTimerIds: warningTimerIds);
      });

  static String _marks(List<String> values) =>
      List.filled(values.length, '?').join(',');

  // Renames a character (Account → Name).
  Future<void> renameCharacter(String id, String name) async {
    await db.update(
        Character.characterTableName, {Character.nameColumnName: name},
        where: '${Character.idColumnName} = ?', whereArgs: [id]);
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

  // WARRIOR RAGE METHODS
  // Lazily created on first read, like getMageMotes: no row means 0 Rage.
  Future<WarriorRage> getWarriorRage(String characterId) async {
    final maps = await db.query(
      WarriorRage.tableName,
      where: '${WarriorRage.characterIdColumnName} = ?',
      whereArgs: [characterId],
      limit: 1,
    );
    if (maps.isEmpty) {
      final rage = WarriorRage(characterId: characterId);
      await db.insert(WarriorRage.tableName, rage.toMap());
      return rage;
    }
    return WarriorRage(
      characterId: characterId,
      rage: maps[0][WarriorRage.rageColumnName] as int? ?? 0,
      unyieldingUsed:
          (maps[0][WarriorRage.unyieldingUsedColumnName] as int? ?? 0) == 1,
    );
  }

  Future<void> updateWarriorRage(WarriorRage rage) async {
    await db.insert(WarriorRage.tableName, rage.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ROGUE SHADOW METHODS
  // Lazily created on first read, full (vault: every quest starts full).
  // The row is the bar as last saved; ShadowService settles the refill.
  Future<RogueShadow> getRogueShadow(String characterId) async {
    final maps = await db.query(
      RogueShadow.tableName,
      where: '${RogueShadow.characterIdColumnName} = ?',
      whereArgs: [characterId],
      limit: 1,
    );
    if (maps.isEmpty) {
      final shadow = RogueShadow.full(characterId, Clock.now());
      await db.insert(RogueShadow.tableName, shadow.toMap());
      return shadow;
    }
    return RogueShadow.fromMap(maps[0]);
  }

  Future<void> updateRogueShadow(RogueShadow shadow) async {
    await db.insert(RogueShadow.tableName, shadow.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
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

  Future<void> deleteCharacterSkill(String id) async {
    await db.delete(
      CharacterSkill.characterSkillTableName,
      where: '${CharacterSkill.idColumnName} = ?',
      whereArgs: [id],
    );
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

// What deleting a character left for the caller to cancel.
class CharacterDeletion {
  final List<String> reminderIds;
  final List<String> enemyWarningTimerIds;

  const CharacterDeletion(
      {required this.reminderIds, required this.enemyWarningTimerIds});
}
