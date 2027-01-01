import 'package:questvale/combat_events/combat_event.dart';
import 'dart:math';

import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:path/path.dart';
import 'package:questvale/data/models/app_setting.dart';
import 'package:questvale/data/models/character_material.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/equipment_encounter_reward.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/todo_tag.dart';
import 'package:questvale/data/models/todo_reminder.dart';
import 'package:questvale/data/models/character_tag.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/data/models/shop_offer.dart';
import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/models/achievement_progress.dart';

class QuestvaleDB {
  static const version = 47;

  static Future<Database> initializeDB() async {
    return await openDatabase(join(await getDatabasesPath(), 'questvaledb'),
        onCreate: (db, version) => createTables(db),
        onUpgrade: upgradeTables,
        version: version);
  }

  // A fresh install's schema. No character is seeded: the app opens on the
  // character select page (vault: Character Select).
  static Future<void> createTables(Database db) async {
    await db.execute(Todo.createTableSQL);
    await db.execute(TodoTag.createTableSQL);
    await db.execute(TodoReminder.createTableSQL);
    await db.execute(CharacterTag.createTableSQL);
    await db.execute(Character.createTableSQL);
    await db.execute(CharacterStats.createTableSQL);
    await db.execute(MageMotes.createTableSQL);
    await db.execute(WarriorRage.createTableSQL);
    await db.execute(RogueShadow.createTableSQL);
    await db.execute(CharacterSkill.createTableSQL);
    await db.execute(Quest.createTableSQL);
    await db.execute(Encounter.createTableSQL);
    await db.execute(EncounterReward.createTableSQL);

    await db.execute(Equipment.createTableSQL);
    await db.execute(EquipmentEncounterReward.createTableSQL);
    await db.execute(StatModifier.createTableSQL);
    await db.execute(Rune.createTableSQL);

    await db.execute(Enemy.createTableSQL);
    await db.execute(ScheduledTimer.createTableSQL);
    await db.execute(StatusEffectInstance.createTableSQL);
    await db.execute(CombatMarker.createTableSQL);
    await db.execute(CharacterMaterial.createTableSQL);
    await db.execute(EncounterRewardMaterial.createTableSQL);
    await db.execute(AppSetting.createTableSQL);
    await db.execute(CombatEvent.createTableSQL);
    await db.execute(CharacterPotion.createTableSQL);
    await db.execute(QuestPotion.createTableSQL);
    await db.execute(ShopOffer.createTableSQL);
    await db.execute(CharacterSync.createTableSQL);
    await db.execute(AchievementCounter.createTableSQL);
    await db.execute(AchievementProgress.createTableSQL);
  }

  static Future<void> upgradeTables(
      Database db, int oldVersion, int newVersion) async {
    // TodoTag/CharacterTag were never added to a version-gated migration
    // block when the tags feature shipped, so any install that upgraded
    // through that point instead of a fresh install never got these
    // tables — every tag-related insert then silently failed. Run
    // unconditionally (IF NOT EXISTS) on every upgrade rather than
    // guessing which version boundary they should have belonged to.
    await db.execute(TodoTag.createTableSQL
        .replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));
    await db.execute(CharacterTag.createTableSQL
        .replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));

    if (oldVersion < 2) {
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.isHabitColumnName} BOOLEAN DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.timeframeColumnName} INTEGER');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.allowsMultipleCompletionsColumnName} BOOLEAN DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.completionsInCurrentPeriodColumnName} INTEGER DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.currentStreakColumnName} INTEGER DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.currentPeriodStartColumnName} INTEGER');
    }
    if (oldVersion < 3) {
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN ${Character.dailyApEarnedColumnName} INTEGER DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN ${Character.dailyApEarnedDateColumnName} INTEGER');
    }
    if (oldVersion < 4) {
      // Column was named apAwarded at the time; renamed to
      // completionAwarded in the version 6 migration below.
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN apAwarded BOOLEAN DEFAULT 0');
    }
    if (oldVersion < 5) {
      await db.execute(
          'ALTER TABLE ${TodoReminder.todoReminderTableName} ADD COLUMN ${TodoReminder.reminderTypeColumnName} INTEGER');
    }
    if (oldVersion < 6) {
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} RENAME COLUMN apAwarded TO ${Todo.completionAwardedColumnName}');
      // Columns were briefly on Characters directly; moved to their own
      // CharacterStats table in the version 7 migration below.
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN longestStreakAchieved INTEGER DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN totalCompleted INTEGER DEFAULT 0');
    }
    if (oldVersion < 7) {
      await db.execute(CharacterStats.createTableSQL);
      // Backfill from Characters for anyone who already has those columns
      // (from the version 6 migration above); harmless no-op otherwise
      // since a fresh version-6 install never had them at all.
      final hasLegacyColumns = (await db
              .rawQuery('PRAGMA table_info(${Character.characterTableName})'))
          .any((column) => column['name'] == 'longestStreakAchieved');
      if (hasLegacyColumns) {
        await db.execute('''
            INSERT INTO ${CharacterStats.characterStatsTableName} (
              ${CharacterStats.characterIdColumnName},
              ${CharacterStats.longestStreakAchievedColumnName},
              ${CharacterStats.totalCompletedColumnName}
            )
            SELECT ${Character.idColumnName}, longestStreakAchieved, totalCompleted
            FROM ${Character.characterTableName}
          ''');
        await db.execute(
            'ALTER TABLE ${Character.characterTableName} DROP COLUMN longestStreakAchieved');
        await db.execute(
            'ALTER TABLE ${Character.characterTableName} DROP COLUMN totalCompleted');
      }
    }
    if (oldVersion < 8) {
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN ${Character.themeIdColumnName} TEXT NOT NULL DEFAULT \'$DEFAULT_THEME_ID\'');
    }
    if (oldVersion < 9) {
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.repeatIntervalColumnName} INTEGER DEFAULT 1');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.repeatWeekdaysColumnName} INTEGER DEFAULT 0');
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.monthlyRepeatModeColumnName} INTEGER DEFAULT 0');
    }
    if (oldVersion < 10) {
      // Tags were simplified to name-only; colorIndex/iconIndex only
      // exist on installs that had the table pre-simplification (a
      // fresh IF NOT EXISTS create above already omits them).
      final columns = await db
          .rawQuery('PRAGMA table_info(${CharacterTag.characterTagTableName})');
      final hasColorIndex = columns.any((c) => c['name'] == 'colorIndex');
      if (hasColorIndex) {
        await db.execute(
            'ALTER TABLE ${CharacterTag.characterTagTableName} DROP COLUMN colorIndex');
        await db.execute(
            'ALTER TABLE ${CharacterTag.characterTagTableName} DROP COLUMN iconIndex');
      }
    }
    if (oldVersion < 11) {
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN ${Character.combatStatusCardExpandedColumnName} BOOLEAN NOT NULL DEFAULT 1');
    }
    if (oldVersion < 12) {
      await db.execute(ScheduledTimer.createTableSQL);
    }
    if (oldVersion < 13) {
      // Mage's Mana -> Motes rework: new per-class resource table (see
      // MageMotes doc comment), plus dropping the now-retired Mana
      // columns off Character. Every install below version 13 always had
      // currentMana (it's been NOT NULL since the very first schema), so
      // this drop needs no existence check unlike some earlier ones.
      await db.execute(MageMotes.createTableSQL);
      final characterIds = await db.query(Character.characterTableName,
          columns: [Character.idColumnName]);
      for (final row in characterIds) {
        await db.insert(
            MageMotes.mageMotesTableName,
            MageMotes(characterId: row[Character.idColumnName] as String)
                .toMap());
      }
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} DROP COLUMN currentMana');
    }
    if (oldVersion < 14) {
      // Skill System Foundations subtask 3: Burn/Slow's runtime model —
      // see StatusEffectInstance's doc comment. New table only, no
      // backfill needed (no prior version ever had status effects).
      await db.execute(StatusEffectInstance.createTableSQL);
    }
    if (oldVersion < 15) {
      // Skills UI subtask 1: unspent Skill Points, earned by leveling up
      // (see LevelingService) and spent unlocking/upgrading skills.
      await db.execute(
          'ALTER TABLE ${Character.characterTableName} ADD COLUMN ${Character.skillPointsColumnName} INTEGER NOT NULL DEFAULT 0');
    }
    if (oldVersion < 16) {
      // Statistics count every completion, not just AP-earning ones —
      // see Todo.completionCounted. Anything already awarded AP was
      // already counted, so it starts latched.
      await db.execute(
          'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.completionCountedColumnName} BOOLEAN DEFAULT 0');
      await db.execute(
          'UPDATE ${Todo.todoTableName} SET ${Todo.completionCountedColumnName} = ${Todo.completionAwardedColumnName}');
    }
    if (oldVersion < 17) {
      // How a quest ended (completed / fled / defeated), so the summary
      // page can say so — see Quest.endReason. Null reads as completed.
      await db.execute(
          'ALTER TABLE ${Quest.questTableName} ADD COLUMN ${Quest.endReasonColumnName} INTEGER');
    }
    if (oldVersion < 18) {
      // The materials inventory, and what each encounter reward gave
      // (Quest Logic Pass, A4). Both are CREATE TABLE IF NOT EXISTS.
      await db.execute(CharacterMaterial.createTableSQL);
      await db.execute(EncounterRewardMaterial.createTableSQL);
    }
    if (oldVersion < 19) {
      await migrateRemoveApEfficiency(db);
    }
    if (oldVersion < 21) {
      // When a Task was checked off, so the Today filter can keep it
      // (dimmed) until the next rollover — see Todo.completedAt. Tasks
      // already done have no date and read as finished before today.
      // The column check keeps this safe to run whichever of v21 and
      // A8's cleanup (v22) a device saw first.
      final columns =
          await db.rawQuery('PRAGMA table_info(${Todo.todoTableName})');
      final hasCompletedAt =
          columns.any((column) => column['name'] == Todo.completedAtColumnName);
      if (!hasCompletedAt) {
        await db.execute(
            'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.completedAtColumnName} INTEGER');
      }
    }
    if (oldVersion < 22) {
      // Equipment data cleanup (A8). Planned as v20; v21 landed first.
      // Runs only while StatModifiers still has its tier column (the
      // migration drops it in the same transaction), so it never remaps
      // a database twice.
      await migrateEquipmentCleanup(db);
    }
    if (oldVersion < 23) {
      // Shared combat core (C12): charged/spent statuses and markers.
      await migrateCombatChargesAndMarkers(db);
    }
    if (oldVersion < 24) {
      // Mote Potency removed (C10). A database older than v22 had its
      // modifiers written straight to today's indexes by v22 above, so
      // only v22/v23 modifiers still need remapping.
      await migrateRemoveMotePotency(db, remapModifiers: oldVersion >= 22);
    }
    if (oldVersion < 25) {
      // Mastery progress and tokens (C10).
      await migrateSkillMastery(db);
    }
    if (oldVersion < 26) {
      // The mote bank remembers its last banked element (C10, Attuned
      // Bolt).
      await migrateMoteLastBanked(db);
    }
    if (oldVersion < 27) {
      // Multiple characters (QUES-34): the active character is the
      // newest lastPlayedAt. The save from before becomes the first and
      // active character; nothing else is touched.
      await migrateMultipleCharacters(db);
    }
    if (oldVersion < 28) {
      // Developer test kit (QUES-33): device settings, and the test
      // character flag, clock offset and free casting on Characters. Every
      // existing character stays a real one (isTest 0).
      await migrateDevTestKit(db);
    }
    if (oldVersion < 29) {
      // Developer test kit (QUES-33): the No cooldowns toggle.
      await migrateNoCooldowns(db);
    }
    if (oldVersion < 30) {
      // The Warrior (C7): its Rage table.
      await migrateWarriorRage(db);
    }
    if (oldVersion < 31) {
      // The Warrior (C7): Unyielding's once-per-quest flag.
      await migrateUnyieldingUsed(db);
    }
    if (oldVersion < 32) {
      // The Rogue (C11): its Shadow table.
      await migrateRogueShadow(db);
    }
    if (oldVersion < 33) {
      // The Rogue (C11): markers remember when they were set and whom they
      // point at (Dormant Toxin, Turncoat).
      await migrateMarkerTimes(db);
    }
    if (oldVersion < 34) {
      // Combat feedback (QUES-35): one fight's combat events.
      await migrateCombatEvents(db);
    }
    if (oldVersion < 35) {
      // New encounter types (C6): an enemy can spawn as an Elite.
      await migrateEliteEnemies(db);
    }
    if (oldVersion < 36) {
      // New encounter types (C6): one Shrine and one Campfire per floor.
      await migrateQuestRoomFloors(db);
    }
    if (oldVersion < 37) {
      // Enemy summons (C6): a summoned add pays no reward.
      await migrateSummonedEnemies(db);
    }
    if (oldVersion < 38) {
      // Zone bosses (C8): a mini-boss remembers how often it returned.
      await migrateEnemyReturnCount(db);
    }
    if (oldVersion < 39) {
      // Runes (C5): their own table, in the bag or in a socket.
      await migrateRunes(db);
    }
    if (oldVersion < 40) {
      // Rune drops (C5): a rune remembers the quest reward it came from.
      await migrateRuneRewardId(db);
    }
    if (oldVersion < 41) {
      // The Health Flask (C3): its tier on the character, its used charges
      // on the quest.
      await migrateHealthFlask(db);
    }
    if (oldVersion < 42) {
      // Brewing (C3): the potions a character has brewed, their levels and
      // loadout slots.
      await migrateCharacterPotions(db);
    }
    if (oldVersion < 43) {
      // Misc potions in play (C3): the potions drunk in each quest.
      await migrateQuestPotions(db);
    }
    if (oldVersion < 44) {
      // The Town Shop (C4): each character's daily stock.
      await migrateShopStock(db);
    }
    if (oldVersion < 45) {
      // The Stranded Merchant (C4): one per floor, and what was bought.
      await migrateStrandedMerchant(db);
    }
    if (oldVersion < 46) {
      // Cloud sync (QUES-46): this device's per-character bookkeeping.
      await migrateCharacterSync(db);
    }
    if (oldVersion < 47) {
      // Achievements (C13): counters, ladder progress and banked Mastery
      // Tokens. The one-time backfill runs later, from the app, since it
      // needs the catalogue (AchievementService.ensureBackfilled).
      await migrateAchievements(db);
    }
  }

  // Version 47 (C13). Creates the two achievement tables and adds
  // Characters.bankedMasteryTokens; every step checks first, so running it
  // twice is harmless.
  static Future<void> migrateAchievements(DatabaseExecutor db) async {
    await db.execute(AchievementCounter.createTableSQL);
    await db.execute(AchievementProgress.createTableSQL);
    const t = Character.characterTableName;
    const column = Character.bankedMasteryTokensColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == column)) return;
    await db.execute(
        'ALTER TABLE $t ADD COLUMN $column INTEGER NOT NULL DEFAULT 0');
  }

  // Version 46 (QUES-46). IF NOT EXISTS, so running it twice is harmless.
  static Future<void> migrateCharacterSync(DatabaseExecutor db) =>
      db.execute(CharacterSync.createTableSQL);

  // Version 40 (C5). Adds Runes.rewardId; checks first, so running it twice
  // is harmless. Runs after migrateRunes, whose table already has it on a
  // fresh v39 → v40 path through createTableSQL.
  static Future<void> migrateRuneRewardId(DatabaseExecutor db) async {
    const t = Rune.tableName;
    const column = Rune.rewardIdColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == column)) return;
    await db.execute('ALTER TABLE $t ADD COLUMN $column VARCHAR');
  }

  // Version 39 (C5). Creates the Runes table; IF NOT EXISTS, so running it
  // twice is harmless.
  static Future<void> migrateRunes(DatabaseExecutor db) async {
    await db.execute(Rune.createTableSQL
        .replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));
  }

  // Version 38 (C8). Adds Enemies.returnCount; checks first, so running it
  // twice is harmless.
  static Future<void> migrateEnemyReturnCount(DatabaseExecutor db) async {
    const t = Enemy.enemyTableName;
    const column = Enemy.returnCountColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == column)) return;
    await db.execute(
        'ALTER TABLE $t ADD COLUMN $column INTEGER NOT NULL DEFAULT 0');
  }

  // Version 45 (C4). Adds Quests.merchantFloor and
  // Encounters.merchantBought, skipping any column already there, so
  // running it twice is harmless.
  static Future<void> migrateStrandedMerchant(DatabaseExecutor db) async {
    Future<void> add(String table, String column, String type) async {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      if (columns.any((c) => c['name'] == column)) return;
      await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
    }

    await add(Quest.questTableName, Quest.merchantFloorColumnName, 'INTEGER');
    await add(Encounter.encounterTableName, Encounter.merchantBoughtColumnName,
        'INTEGER NOT NULL DEFAULT 0');
  }

  // Version 44 (C4). IF NOT EXISTS, so running it twice is harmless.
  static Future<void> migrateShopStock(DatabaseExecutor db) =>
      db.execute(ShopOffer.createTableSQL);

  // Version 43 (C3). IF NOT EXISTS, so running it twice is harmless.
  static Future<void> migrateQuestPotions(DatabaseExecutor db) =>
      db.execute(QuestPotion.createTableSQL);

  // Version 42 (C3). IF NOT EXISTS, so running it twice is harmless.
  static Future<void> migrateCharacterPotions(DatabaseExecutor db) =>
      db.execute(CharacterPotion.createTableSQL);

  // Version 41 (C3). Adds Characters.flaskTier (default Tier I) and
  // Quests.flaskChargesUsed (default 0, a full flask), skipping any column
  // already there, so running it twice is harmless.
  static Future<void> migrateHealthFlask(DatabaseExecutor db) async {
    Future<void> add(String table, String column, int value) async {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      if (columns.any((c) => c['name'] == column)) return;
      await db.execute(
          'ALTER TABLE $table ADD COLUMN $column INTEGER NOT NULL DEFAULT $value');
    }

    await add(Character.characterTableName, Character.flaskTierColumnName, 1);
    await add(Quest.questTableName, Quest.flaskChargesUsedColumnName, 0);
  }

  // Version 37 (C6). Adds Enemies.isSummoned; checks first, so running it
  // twice is harmless.
  static Future<void> migrateSummonedEnemies(DatabaseExecutor db) async {
    const t = Enemy.enemyTableName;
    const column = Enemy.isSummonedColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == column)) return;
    await db.execute(
        'ALTER TABLE $t ADD COLUMN $column INTEGER NOT NULL DEFAULT 0');
  }

  // Version 36 (C6). Adds Quests.shrineFloor and campfireFloor, skipping
  // any column already there, so running it twice is harmless.
  static Future<void> migrateQuestRoomFloors(DatabaseExecutor db) async {
    const t = Quest.questTableName;
    final columns = (await db.rawQuery('PRAGMA table_info($t)'))
        .map((c) => c['name'] as String)
        .toSet();
    for (final column in [
      Quest.shrineFloorColumnName,
      Quest.campfireFloorColumnName,
    ]) {
      if (!columns.contains(column)) {
        await db.execute('ALTER TABLE $t ADD COLUMN $column INTEGER');
      }
    }
  }

  // Version 35 (C6). Checks first, so running it twice is harmless.
  static Future<void> migrateEliteEnemies(DatabaseExecutor db) async {
    const t = Enemy.enemyTableName;
    const column = Enemy.isEliteColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == column)) return;
    await db.execute(
        'ALTER TABLE $t ADD COLUMN $column INTEGER NOT NULL DEFAULT 0');
  }

  // Version 34 (QUES-35). IF NOT EXISTS, so running it twice is harmless.
  static Future<void> migrateCombatEvents(DatabaseExecutor db) =>
      db.execute(CombatEvent.createTableSQL);

  // Version 33 (C11). Adds CombatMarkers.setAt and refId, skipping any
  // column already there, so running it twice is harmless.
  static Future<void> migrateMarkerTimes(DatabaseExecutor db) async {
    final columns =
        (await db.rawQuery('PRAGMA table_info(${CombatMarker.tableName})'))
            .map((c) => c['name'] as String)
            .toSet();
    if (!columns.contains(CombatMarker.setAtColumnName)) {
      await db.execute('ALTER TABLE ${CombatMarker.tableName} '
          'ADD COLUMN ${CombatMarker.setAtColumnName} INTEGER');
    }
    if (!columns.contains(CombatMarker.refIdColumnName)) {
      await db.execute('ALTER TABLE ${CombatMarker.tableName} '
          'ADD COLUMN ${CombatMarker.refIdColumnName} VARCHAR');
    }
  }

  // Version 32 (C11). IF NOT EXISTS, so running it twice is harmless. No
  // rows are seeded: a Rogue's row is created with the character, or
  // lazily (full) on first read.
  static Future<void> migrateRogueShadow(DatabaseExecutor db) async {
    await db.execute(RogueShadow.createTableSQL
        .replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));
  }

  // Version 31 (C7). Checks first, so running it twice is harmless (and a
  // v30 table created by the new SQL already has the column).
  static Future<void> migrateUnyieldingUsed(DatabaseExecutor db) async {
    const t = WarriorRage.tableName;
    const c = WarriorRage.unyieldingUsedColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((row) => row['name'] == c)) return;
    await db.execute('ALTER TABLE $t ADD COLUMN $c INTEGER NOT NULL DEFAULT 0');
  }

  // Version 30 (C7). IF NOT EXISTS, so running it twice is harmless. No
  // rows are seeded: a Warrior's row is created with the character, or
  // lazily on first read.
  static Future<void> migrateWarriorRage(DatabaseExecutor db) async {
    await db.execute(WarriorRage.createTableSQL
        .replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));
  }

  // Version 29 (QUES-33). Checks first, so running it twice is harmless.
  static Future<void> migrateNoCooldowns(DatabaseExecutor db) async {
    const t = Character.characterTableName;
    const column = Character.noCooldownsColumnName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == column)) return;
    await db.execute(
        'ALTER TABLE $t ADD COLUMN $column INTEGER NOT NULL DEFAULT 0');
  }

  // Version 28 (QUES-33). Checks first, so running it twice is harmless.
  static Future<void> migrateDevTestKit(DatabaseExecutor db) async {
    await db.execute(AppSetting.createTableSQL
        .replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'));
    const t = Character.characterTableName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    bool has(String name) => columns.any((c) => c['name'] == name);
    for (final column in [
      Character.isTestColumnName,
      Character.clockOffsetMsColumnName,
      Character.freeCastingColumnName,
    ]) {
      if (!has(column)) {
        await db.execute(
            'ALTER TABLE $t ADD COLUMN $column INTEGER NOT NULL DEFAULT 0');
      }
    }
  }

  // Version 27 (QUES-34): Characters gets createdAt (orders the select
  // page) and lastPlayedAt (the newest is the active character). Existing
  // rows are stamped in rowid order, the order getSingleCharacter() used
  // to read them in, so the character the app was showing stays active.
  // Checks first, so running it twice is harmless.
  static Future<void> migrateMultipleCharacters(DatabaseExecutor db,
      {DateTime? now}) async {
    const t = Character.characterTableName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    bool has(String name) => columns.any((c) => c['name'] == name);
    if (!has(Character.createdAtColumnName)) {
      await db.execute(
          'ALTER TABLE $t ADD COLUMN ${Character.createdAtColumnName} INTEGER');
    }
    if (!has(Character.lastPlayedAtColumnName)) {
      await db.execute(
          'ALTER TABLE $t ADD COLUMN ${Character.lastPlayedAtColumnName} INTEGER');
    }
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final rows = await db.query(t,
        columns: [
          Character.idColumnName,
          Character.createdAtColumnName,
          Character.lastPlayedAtColumnName,
        ],
        orderBy: 'rowid');
    final anyPlayed =
        rows.any((r) => r[Character.lastPlayedAtColumnName] != null);
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final values = <String, Object?>{
        if (row[Character.createdAtColumnName] == null)
          Character.createdAtColumnName: stamp + i,
        if (i == 0 && !anyPlayed) Character.lastPlayedAtColumnName: stamp,
      };
      if (values.isEmpty) continue;
      await db.update(t, values,
          where: '${Character.idColumnName} = ?',
          whereArgs: [row[Character.idColumnName]]);
    }
  }

  // Version 26 (C10): the mote bank's most recently banked element, which
  // Arcane Bolt's Mastery (Attuned Bolt) strikes with. NULL until the next
  // mote is banked. Checks first, so running it twice is harmless.
  static Future<void> migrateMoteLastBanked(DatabaseExecutor db) async {
    const t = MageMotes.mageMotesTableName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    if (columns.any((c) => c['name'] == MageMotes.lastBankedColumnName)) {
      return;
    }
    await db.execute(
        'ALTER TABLE $t ADD COLUMN ${MageMotes.lastBankedColumnName} INTEGER');
  }

  // Version 25 (C10): Mastery progress and tokens on each owned skill
  // (vault: Skills Overview → Mastery). Existing skills start at 0 AP.
  // Checks first, so running it twice is harmless.
  static Future<void> migrateSkillMastery(DatabaseExecutor db) async {
    const t = CharacterSkill.characterSkillTableName;
    final columns = await db.rawQuery('PRAGMA table_info($t)');
    bool has(String name) => columns.any((c) => c['name'] == name);
    if (!has(CharacterSkill.masteryApColumnName)) {
      await db.execute('ALTER TABLE $t ADD COLUMN '
          '${CharacterSkill.masteryApColumnName} INTEGER NOT NULL DEFAULT 0');
    }
    if (!has(CharacterSkill.masteryTokensColumnName)) {
      await db.execute('ALTER TABLE $t ADD COLUMN '
          '${CharacterSkill.masteryTokensColumnName} INTEGER NOT NULL DEFAULT 0');
    }
  }

  // Version 24 (Mage Tiers 2–5, C10): Mote Potency is removed from the game
  // (vault: Mage skill tree, 2026-12-26).
  // - StatModifierType index 20 (Mote Potency) is gone, so every later
  //   index moves down one. Any saved Mote Potency modifier is re-rolled
  //   from its item's pool like v22 did (gear stopped rolling it in v22, so
  //   there should be none).
  // - The Mote Potency passive became Kindling Spirit: saved skill rows are
  //   renamed, keeping their level, so the skill point isn't lost.
  static Future<void> migrateRemoveMotePotency(DatabaseExecutor db,
      {bool remapModifiers = true, Random? random}) async {
    await db.update(
      CharacterSkill.characterSkillTableName,
      {CharacterSkill.skillIdColumnName: kindlingSpiritSkillId},
      where: '${CharacterSkill.skillIdColumnName} = ?',
      whereArgs: [motePotencySkillId],
    );
    if (!remapModifiers) return;
    final rows = await _savedModifierRows(db);
    final plan = planModifierRemap(rows, v23ToV24TypeIndex, random ?? Random());
    await _applyModifierPlan(db, plan);
  }

  static const motePotencySkillId = 'mage-1-mote_potency';
  static const kindlingSpiritSkillId = 'mage-1-kindling_spirit';

  // v23 StatModifierType index → v24's (today's), or null for Mote Potency.
  static int? v23ToV24TypeIndex(int v23Index) {
    const motePotency = 20;
    if (v23Index == motePotency) return null;
    return v23Index > motePotency ? v23Index - 1 : v23Index;
  }

  // Every saved modifier with its item's type and its owner's class.
  static Future<List<SavedModifierRow>> _savedModifierRows(
      DatabaseExecutor db) async {
    const s = StatModifier.statModifierTableName;
    const e = Equipment.equipmentTableName;
    const c = Character.characterTableName;
    final rows = await db.rawQuery('''
      SELECT $s.${StatModifier.idColumnName} AS id,
        $s.${StatModifier.equipmentIdColumnName} AS equipmentId,
        $s.${StatModifier.typeColumnName} AS type,
        $e.${Equipment.typeColumnName} AS equipmentType,
        $c.${Character.characterClassColumnName} AS characterClass
      FROM $s
      LEFT JOIN $e ON $e.${Equipment.idColumnName} = $s.${StatModifier.equipmentIdColumnName}
      LEFT JOIN $c ON $c.${Character.idColumnName} = $e.${Equipment.characterIdColumnName}
    ''');
    return [
      for (final row in rows)
        SavedModifierRow(
          id: row['id'] as String,
          equipmentId: row['equipmentId'] as String?,
          savedType: row['type'] as int,
          equipmentType: row['equipmentType'] as int?,
          characterClass: row['characterClass'] as int?,
        ),
    ];
  }

  static Future<void> _applyModifierPlan(
      DatabaseExecutor db, Map<String, int?> plan) async {
    const s = StatModifier.statModifierTableName;
    for (final entry in plan.entries) {
      if (entry.value == null) {
        await db.delete(s,
            where: '${StatModifier.idColumnName} = ?', whereArgs: [entry.key]);
      } else {
        await db.update(s, {StatModifier.typeColumnName: entry.value},
            where: '${StatModifier.idColumnName} = ?', whereArgs: [entry.key]);
      }
    }
  }

  // Version 23 (C12): a charges column on status instances (charged /
  // spent, vault: Status Effects) and the markers table. Both steps check
  // first, so running it twice is harmless. Existing statuses read as
  // spent (0 charges); they recharge on their next application.
  static Future<void> migrateCombatChargesAndMarkers(
      DatabaseExecutor db) async {
    final columns = await db.rawQuery(
        'PRAGMA table_info(${StatusEffectInstance.statusEffectInstanceTableName})');
    final hasCharges = columns.any(
        (column) => column['name'] == StatusEffectInstance.chargesColumnName);
    if (!hasCharges) {
      await db.execute(
          'ALTER TABLE ${StatusEffectInstance.statusEffectInstanceTableName} '
          'ADD COLUMN ${StatusEffectInstance.chargesColumnName} '
          'INTEGER NOT NULL DEFAULT 0');
    }
    await db.execute(CombatMarker.createTableSQL);
  }

  // Version 19 (Quest Logic Pass, A5): AP Efficiency is removed from the
  // game (vault: Equipment Modifiers). It was StatModifierType index 8, so
  // every saved modifier above it moves down one. Saved AP Efficiency
  // modifiers are turned into index 8 (Status Effect Chance at v19), which
  // v22 always re-rolls from the item's pool — so this step doesn't depend
  // on today's enum. The old immunity entries (20–22) became the resist
  // entries (19–21); nothing ever rolled them.
  static Future<void> migrateRemoveApEfficiency(DatabaseExecutor db) async {
    const oldApEfficiencyIndex = 8;
    const s = StatModifier.statModifierTableName;
    const type = StatModifier.typeColumnName;
    await db.rawUpdate(
        'UPDATE $s SET $type = $type - 1 WHERE $type > $oldApEfficiencyIndex');
  }

  // Version 22 (Equipment data cleanup, A8; planned as v20):
  // - Status Effect Chance (v19 index 8) and Focus/Resource Regen (13) are
  //   removed from the game (B10), so every later index moves down; new
  //   types are appended (see StatModifierType).
  // - Every saved modifier the item's class can't roll in that slot any
  //   more (the vault's per-class pools: removed types, Mote Potency on
  //   gear, a Mage's Physical %, Armor on gloves or boots…) is re-rolled
  //   from the pool, skipping types the item already has, so items keep
  //   one modifier per rarity step. With nothing left to roll, or no item,
  //   it's deleted.
  // - The per-modifier `tier` column is dropped: modifiers take their
  //   item's tier (B6).
  static Future<void> migrateEquipmentCleanup(DatabaseExecutor db,
      {Random? random}) async {
    const s = StatModifier.statModifierTableName;
    final columns = await db.rawQuery('PRAGMA table_info($s)');
    if (!columns.any((column) => column['name'] == 'tier')) {
      return; // already cleaned up (a device that ran this as v20)
    }
    final plan =
        planEquipmentCleanup(await _savedModifierRows(db), random ?? Random());
    await _applyModifierPlan(db, plan);
    await db.execute('ALTER TABLE $s DROP COLUMN tier');
  }

  // v19 StatModifierType index → today's, or null if the type is gone.
  static int? v19ToV22TypeIndex(int v19Index) {
    const statusEffectChance = 8;
    const resourceRegen = 13;
    if (v19Index == statusEffectChance || v19Index == resourceRegen) {
      return null;
    }
    return v19Index -
        (v19Index > statusEffectChance ? 1 : 0) -
        (v19Index > resourceRegen ? 1 : 0);
  }

  // v22 index → today's. v22 writes today's indexes, so it maps through
  // every later removal (v24: Mote Potency).
  static int? v19ToCurrentTypeIndex(int v19Index) {
    final v22 = v19ToV22TypeIndex(v19Index);
    return v22 == null ? null : v23ToV24TypeIndex(v22);
  }

  // The v22 migration's decisions, as pure logic: saved modifier id →
  // its new type index, or null to delete it. Rows already valid are
  // included too (their index may have moved).
  static Map<String, int?> planEquipmentCleanup(
          List<SavedModifierRow> rows, Random random) =>
      planModifierRemap(rows, v19ToCurrentTypeIndex, random);

  // Remaps saved modifiers to today's enum: [toCurrent] turns a saved
  // index into today's (null when the type is gone). Every modifier its
  // item's class can't roll in that slot any more is re-rolled from the
  // pool, skipping types the item already has; with nothing left (or no
  // item) it's deleted. Pure.
  static Map<String, int?> planModifierRemap(List<SavedModifierRow> rows,
      int? Function(int savedIndex) toCurrent, Random random) {
    final plan = <String, int?>{};
    final byItem = <String?, List<SavedModifierRow>>{};
    for (final row in rows) {
      if (row.equipmentType == null) {
        // Not on an item (or its item is gone): keep only if the type
        // still exists.
        final mapped = toCurrent(row.savedType);
        plan[row.id] = mapped != null && mapped < StatModifierType.values.length
            ? mapped
            : null;
      } else {
        byItem.putIfAbsent(row.equipmentId, () => []).add(row);
      }
    }
    for (final itemRows in byItem.values) {
      final first = itemRows.first;
      final pool = StatModifierType.availableStatModifierTypes(
          EquipmentType.values[first.equipmentType!].slot,
          CharacterClass
              .values[first.characterClass ?? CharacterClass.mage.index]);
      final taken = <StatModifierType>{};
      final toReroll = <SavedModifierRow>[];
      for (final row in itemRows) {
        final mapped = toCurrent(row.savedType);
        final type = mapped == null || mapped >= StatModifierType.values.length
            ? null
            : StatModifierType.values[mapped];
        if (type != null && pool.contains(type) && !taken.contains(type)) {
          taken.add(type);
          plan[row.id] = type.index;
        } else {
          toReroll.add(row);
        }
      }
      for (final row in toReroll) {
        final left = pool.where((t) => !taken.contains(t)).toList();
        if (left.isEmpty) {
          plan[row.id] = null;
          continue;
        }
        final picked = StatModifierType.pickFromPool(left, random);
        taken.add(picked);
        plan[row.id] = picked.index;
      }
    }
    return plan;
  }
}

// One saved StatModifier row as a migration reads it; [savedType] is the
// index as saved, in that migration's old enum order.
class SavedModifierRow {
  final String id;
  final String? equipmentId;
  final int savedType;
  final int? equipmentType;
  final int? characterClass;

  const SavedModifierRow({
    required this.id,
    this.equipmentId,
    required this.savedType,
    this.equipmentType,
    this.characterClass,
  });
}
