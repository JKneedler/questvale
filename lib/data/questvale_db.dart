import 'dart:math';

import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:path/path.dart';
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
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/models/todo_tag.dart';
import 'package:questvale/data/models/todo_reminder.dart';
import 'package:questvale/data/models/character_tag.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class QuestvaleDB {
  static Future<Database> initializeDB() async {
    return await openDatabase(join(await getDatabasesPath(), 'questvaledb'),
        onCreate: (db, version) async {
      await db.execute(Todo.createTableSQL);
      await db.execute(TodoTag.createTableSQL);
      await db.execute(TodoReminder.createTableSQL);
      await db.execute(CharacterTag.createTableSQL);
      await db.execute(Character.createTableSQL);
      await db.execute(CharacterStats.createTableSQL);
      await db.execute(MageMotes.createTableSQL);
      final CharacterRepository characterRepo = CharacterRepository(db: db);
      final characterId = Uuid().v4();
      // Arcane Bolt is the class's free, always-available basic attack
      // (see its own doc comment) — the only skill a fresh character
      // starts with. Every other skill, including Firebolt, is unlocked
      // with Skill Points via SkillProgressionService (see the Skills UI
      // ticket) rather than seeded for free.
      final activeSkillSlot1 = CharacterSkill(
        id: Uuid().v4(),
        characterId: characterId,
        skillId: 'mage-1-arcane_bolt',
        level: 1,
      );
      // Starting maxHealth for a fresh Level 1 Mage with no gear yet —
      // routed through PlayerCombatStats' canonical formula rather than
      // hand-duplicating it (same reasoning as SettingsCubit.resetCharacter).
      final starterMaxHealth = PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: const [],
      ).maxHealth;
      // Every new character starts with their class's Tier I weapon
      // equipped (vault: Equipment/Overview, "Starting Gear"); its row is
      // inserted once the Equipment table exists, below.
      final starterWeapon =
          EquipmentService.starterWeaponFor(characterId, CharacterClass.mage);
      characterRepo.insertCharacter(
        Character(
          id: characterId,
          name: 'Doug',
          characterClass: CharacterClass.mage,
          level: 1,
          gold: 1997,
          currentExp: 0,
          currentHealth: starterMaxHealth,
          actionPoints: 10,
          skills: [],
          activeSkillSlot1: activeSkillSlot1,
          equippedWeapon: starterWeapon,
        ),
      );
      await db.insert(CharacterStats.characterStatsTableName,
          CharacterStats(characterId: characterId).toMap());
      await db.insert(MageMotes.mageMotesTableName,
          MageMotes(characterId: characterId).toMap());
      await db.execute(CharacterSkill.createTableSQL);
      characterRepo.insertCharacterSkill(
        activeSkillSlot1,
      );
      await db.execute(Quest.createTableSQL);
      await db.execute(Encounter.createTableSQL);
      await db.execute(EncounterReward.createTableSQL);

      await db.execute(Equipment.createTableSQL);
      await db.execute(EquipmentEncounterReward.createTableSQL);
      await db.execute(StatModifier.createTableSQL);
      await EquipmentRepository(db: db).insertEquipment(starterWeapon);

      await db.execute(Enemy.createTableSQL);
      await db.execute(ScheduledTimer.createTableSQL);
      await db.execute(StatusEffectInstance.createTableSQL);
      await db.execute(CharacterMaterial.createTableSQL);
      await db.execute(EncounterRewardMaterial.createTableSQL);
    }, onUpgrade: (db, oldVersion, newVersion) async {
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
        final columns = await db.rawQuery(
            'PRAGMA table_info(${CharacterTag.characterTagTableName})');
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
        // v21, not v20: A8 (equipment cleanup) took v20 in parallel. The
        // column check keeps this safe to run whichever lands first.
        final columns =
            await db.rawQuery('PRAGMA table_info(${Todo.todoTableName})');
        final hasCompletedAt = columns
            .any((column) => column['name'] == Todo.completedAtColumnName);
        if (!hasCompletedAt) {
          await db.execute(
              'ALTER TABLE ${Todo.todoTableName} ADD COLUMN ${Todo.completedAtColumnName} INTEGER');
        }
      }
    }, version: 21);
  }

  // Version 19 (Quest Logic Pass, A5): AP Efficiency is removed from the
  // game (vault: Equipment Modifiers). It was StatModifierType index 8, so
  // every saved modifier above it moves down one, and each saved AP
  // Efficiency modifier is re-rolled from its item's slot pool (skipping
  // types the item already has) so items keep one modifier per rarity
  // step. A modifier with no item, or with nothing left to roll, is
  // deleted. The old immunity entries (20–22) become the resist entries
  // (19–21); nothing ever rolled them.
  static Future<void> migrateRemoveApEfficiency(DatabaseExecutor db,
      {Random? random}) async {
    const oldApEfficiencyIndex = 8;
    const s = StatModifier.statModifierTableName;
    const e = Equipment.equipmentTableName;
    const c = Character.characterTableName;
    final apRows = await db.rawQuery('''
      SELECT $s.${StatModifier.idColumnName} AS id,
        $s.${StatModifier.equipmentIdColumnName} AS equipmentId,
        $e.${Equipment.typeColumnName} AS equipmentType,
        $c.${Character.characterClassColumnName} AS characterClass
      FROM $s
      LEFT JOIN $e ON $e.${Equipment.idColumnName} = $s.${StatModifier.equipmentIdColumnName}
      LEFT JOIN $c ON $c.${Character.idColumnName} = $e.${Equipment.characterIdColumnName}
      WHERE $s.${StatModifier.typeColumnName} = $oldApEfficiencyIndex
    ''');
    await db.rawUpdate(
        'UPDATE $s SET ${StatModifier.typeColumnName} = ${StatModifier.typeColumnName} - 1 '
        'WHERE ${StatModifier.typeColumnName} > $oldApEfficiencyIndex');

    final rng = random ?? Random();
    for (final row in apRows) {
      final id = row['id'] as String;
      final equipmentType = row['equipmentType'] as int?;
      final classIndex = row['characterClass'] as int?;
      if (equipmentType == null) {
        await db.delete(s,
            where: '${StatModifier.idColumnName} = ?', whereArgs: [id]);
        continue;
      }
      final existing = (await db.query(s,
              columns: [StatModifier.typeColumnName],
              where:
                  '${StatModifier.equipmentIdColumnName} = ? AND ${StatModifier.idColumnName} != ?',
              whereArgs: [row['equipmentId'], id]))
          .map((r) => r[StatModifier.typeColumnName] as int)
          .toSet();
      final pool = StatModifierType.availableStatModifierTypes(
              EquipmentType.values[equipmentType].slot,
              CharacterClass.values[classIndex ?? CharacterClass.mage.index])
          .where((t) => !existing.contains(t.index))
          .toList();
      if (pool.isEmpty) {
        await db.delete(s,
            where: '${StatModifier.idColumnName} = ?', whereArgs: [id]);
        continue;
      }
      await db.update(
          s,
          {
            StatModifier.typeColumnName:
                StatModifierType.pickFromPool(pool, rng).index
          },
          where: '${StatModifier.idColumnName} = ?',
          whereArgs: [id]);
    }
  }
}
