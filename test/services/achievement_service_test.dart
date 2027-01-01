import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/achievement_progress.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/achievement_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/sync_fixtures.dart';

final catalogue = AchievementData.listFromJson(
    jsonDecode(File('data/achievements.json').readAsStringSync()) as List);
final zones = GameData.fromJson(
  materialsJson:
      jsonDecode(File('data/materials.json').readAsStringSync()) as List,
  questZonesJson:
      jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
).questZones;
final skills = [
  for (final s
      in jsonDecode(File('data/skills.json').readAsStringSync()) as List)
    SkillData.fromJson(s as Map<String, dynamic>),
];

AchievementData byId(String id) => catalogue.firstWhere((a) => a.id == id);

Future<void> addCharacter(Database db, String id,
    {CharacterClass characterClass = CharacterClass.mage,
    int level = 1,
    int totalCompleted = 0,
    int longestStreak = 0}) async {
  await db.insert(
      Character.characterTableName,
      Character(
        id: id,
        name: id,
        characterClass: characterClass,
        level: level,
        gold: 0,
        currentExp: 0,
        currentHealth: 10,
        actionPoints: 0,
      ).toMap());
  await db.insert('CharacterStats', {
    'characterId': id,
    'totalCompleted': totalCompleted,
    'longestStreakAchieved': longestStreak,
  });
}

List<String> ids(List<AchievementEarn> earns) =>
    [for (final e in earns) '${e.achievement.id} ${e.step}'];

void main() {
  sqfliteFfiInit();

  group('the catalogue', () {
    test('ids are unique and steps climb', () {
      expect(catalogue.map((a) => a.id).toSet().length, catalogue.length);
      for (final a in catalogue) {
        final ats = [
          for (final s in a.steps)
            if (!s.isAll) s.at!
        ];
        for (var i = 1; i < ats.length; i++) {
          expect(ats[i], greaterThan(ats[i - 1]), reason: a.id);
        }
        if (a.steps.any((s) => s.isAll)) {
          expect(a.steps.last.isAll, isTrue, reason: '${a.id}: "all" is last');
        }
      }
    });

    test('24 Mastery Tokens: 9 real-world, 15 in-game', () {
      int tokens(Iterable<AchievementData> list) =>
          list.fold(0, (sum, a) => sum + a.totalTokens);
      expect(tokens(catalogue), 24);
      expect(
          tokens(catalogue
              .where((a) => a.category == AchievementCategory.realWorld)),
          9);
      for (final a in catalogue) {
        expect(a.kind == AchievementKind.token, a.totalTokens > 0,
            reason: '${a.id}: token ladders and only they pay tokens');
      }
    });

    test('every metric is recorded by a hook or worked out', () {
      final service = AchievementService(
          repository: AchievementRepository(db: _noDb),
          catalogue: catalogue,
          zones: zones,
          skills: skills);
      for (final a in catalogue) {
        if (a.steps.any((s) => s.isAll)) {
          for (final c in CharacterClass.values) {
            expect(service.allFor(a.metric, c), greaterThan(0), reason: a.id);
          }
        }
      }
      expect(
          service.allFor(
              AchievementMetrics.masteredSkills, CharacterClass.rogue),
          23);
      expect(
          service.allFor(AchievementMetrics.bestiaryZones, CharacterClass.mage),
          12);
    });
  });

  group('AchievementService', () {
    late Database db;
    late AchievementRepository repo;
    late AchievementService service;

    setUp(() async {
      db = await freshDb();
      repo = AchievementRepository(db: db);
      service = AchievementService(
          repository: repo, catalogue: catalogue, zones: zones, skills: skills);
    });
    tearDown(() => db.close());

    test('a counter awards each step it reaches, in order, once', () async {
      await addCharacter(db, 'a');
      expect(await service.increment('a', AchievementMetrics.questsCleared),
          isNotEmpty);
      final earns = await service
          .increment('a', AchievementMetrics.questsCleared, by: 60);
      expect(ids(earns), ['quests_cleared 2', 'quests_cleared 3']);
      expect(await service.increment('a', AchievementMetrics.questsCleared),
          isEmpty);
    });

    test('token steps bank Mastery Tokens; badge steps pay nothing', () async {
      await addCharacter(db, 'a');
      await service.ensureBackfilled('a');
      final earns =
          await service.increment('a', AchievementMetrics.activeDays, by: 100);
      expect(ids(earns), ['active_days 1', 'active_days 2', 'active_days 3']);
      expect([for (final e in earns) e.tokens], [0, 1, 1]);
      expect(await service.bankedTokens('a'), 2);
      expect(await service.badgeCount('a'), 1);
    });

    test('bests only rise', () async {
      await addCharacter(db, 'a');
      expect(
          ids(await service.recordBest('a', AchievementMetrics.bigHit, 1500)),
          ['big_hit 1']);
      expect(await service.recordBest('a', AchievementMetrics.bigHit, 900),
          isEmpty);
      expect(await repo.getCounter('a', AchievementMetrics.bigHit), 1500);
    });

    test('Zone conquered counts real zones once each, never dev zones',
        () async {
      await addCharacter(db, 'a');
      await service.ensureBackfilled('a');
      expect(await service.recordFlag('a', 'boss:training-grounds'), isEmpty);
      expect(ids(await service.recordFlag('a', 'boss:fieldlands')),
          ['zones_conquered 1']);
      expect(await service.recordFlag('a', 'boss:fieldlands'), isEmpty);
      expect(ids(await service.recordFlag('a', 'boss:ashfen-marsh')),
          ['zones_conquered 2']);
      expect(await service.bankedTokens('a'), 2);
    });

    test('the Bestiary counts a zone once its whole roster is defeated',
        () async {
      await addCharacter(db, 'a');
      final roster = zones.first.shownEnemies;
      for (final e in roster.skip(1)) {
        expect(await service.recordFlag('a', 'kill:${e.id}'), isEmpty);
      }
      expect(ids(await service.recordFlag('a', 'kill:${roster.first.id}')),
          ['bestiary 1']);
    });

    test('Zone veteran reads the most-cleared zone', () async {
      await addCharacter(db, 'a');
      await service.increment('a', 'clears:fieldlands', by: 20);
      await service.increment('a', 'clears:verdant-hollow', by: 24);
      expect(ids(await service.increment('a', 'clears:verdant-hollow')),
          ['zone_veteran 1']);
    });

    test('class feats only count for their class', () async {
      await addCharacter(db, 'w', characterClass: CharacterClass.warrior);
      expect(
          await service.increment('w', AchievementMetrics.motesSpent, by: 5000),
          isEmpty);
      expect(
          ids(await service.increment('w', AchievementMetrics.rageFilled,
              by: 100)),
          ['warrior_rage 1']);
      final cards = await service.cards('w');
      expect(cards.any((c) => c.achievement.id == 'mage_motes'), isFalse);
      expect(cards.any((c) => c.achievement.id == 'warrior_rage'), isTrue);
    });

    group('state checks', () {
      Future<void> addSkill(String id, int level, {int ap = 0}) =>
          db.insert('CharacterSkill', {
            'id': 'a-$id',
            'characterId': 'a',
            'skillId': id,
            'level': level,
            'masteryAp': ap,
          });

      test('Masteries count Mastered actives and pay on 1, 5 and 10', () async {
        await addCharacter(db, 'a');
        await service.ensureBackfilled('a');
        final actives = [
          for (final s in skills)
            if (s.characterClass == CharacterClass.mage &&
                s.type == SkillType.active)
              s.id
        ];
        final passive = skills.firstWhere((s) =>
            s.characterClass == CharacterClass.mage &&
            s.type == SkillType.passive);
        await addSkill(passive.id, 5, ap: 999);
        expect(await service.checkState('a'), isEmpty);
        for (var i = 0; i < 5; i++) {
          await addSkill(actives[i], 5, ap: 150);
        }
        final earns = await service.checkState('a');
        expect(ids(earns), ['masteries 1', 'masteries 2', 'skills_lv5 1']);
        expect(await service.bankedTokens('a'), 2);
      });

      test('gear, runes, potions and the flask', () async {
        await addCharacter(db, 'a');
        await service.ensureBackfilled('a');
        final worn = <String, String>{};
        const slots = [
          EquipmentType.staff,
          EquipmentType.helmet,
          EquipmentType.chestplate,
          EquipmentType.gloves,
          EquipmentType.boots,
          EquipmentType.amulet,
          EquipmentType.ring,
          EquipmentType.ring,
        ];
        const columns = [
          Character.equippedWeaponColumnName,
          Character.equippedHelmetColumnName,
          Character.equippedChestplateColumnName,
          Character.equippedGlovesColumnName,
          Character.equippedBootsColumnName,
          Character.equippedAmuletColumnName,
          Character.equippedRing1ColumnName,
          Character.equippedRing2ColumnName,
        ];
        for (var i = 0; i < slots.length; i++) {
          await db.insert('Equipments', {
            'id': 'g$i',
            'characterId': 'a',
            'rarity': Rarity.legendary.index,
            'type': slots[i].index,
            'tier': i == 0 ? 6 : 3,
            'attackPower': 0,
            'damageType': 0,
            'armorValue': 0,
          });
          worn[columns[i]] = 'g$i';
        }
        await db.update('Characters', worn);
        expect(ids(await service.checkState('a')),
            ['tier6_legendary 1', 'all_legendary 1']);

        // Legendary: 2 sockets each, 3 on the chest; fill all but one.
        var rune = 0;
        Future<void> socket(String item, int index) => db.insert('Runes', {
              'id': 'r${rune++}',
              'characterId': 'a',
              'type': 0,
              'rarity': Rarity.legendary.index,
              'equipmentId': item,
              'socketIndex': index,
            });
        for (var i = 0; i < slots.length; i++) {
          for (var s = 0; s < (i == 2 ? 3 : 2); s++) {
            if (i == 7 && s == 1) continue;
            await socket('g$i', s);
          }
        }
        expect(ids(await service.checkState('a')), ['legendary_rune 1']);
        await socket('g7', 1);
        expect(ids(await service.checkState('a')), ['every_socket 1']);

        for (final p in Potion.all) {
          await db.insert('CharacterPotions',
              {'characterId': 'a', 'potionId': p.id, 'level': 5});
        }
        await db.update('Characters', {'flaskTier': 6});
        expect(ids(await service.checkState('a')).toSet(), {
          'brew_every 1',
          'potion_lv5 1',
          'all_potions_lv5 1',
          'brewing_rank 1',
          'flask_tier 1',
        });
      });
    });

    group('backfill', () {
      test('awards what the save proves, silently, as one summary', () async {
        await addCharacter(db, 'a',
            level: 40, totalCompleted: 120, longestStreak: 35);
        for (var i = 0; i < 5; i++) {
          final s = skills
              .where((s) =>
                  s.characterClass == CharacterClass.mage &&
                  s.type == SkillType.active)
              .elementAt(i);
          await db.insert('CharacterSkill', {
            'id': 'a-$i',
            'characterId': 'a',
            'skillId': s.id,
            'level': 5,
            'masteryAp': i == 0 ? 200 : 0,
          });
        }
        final summary = await service.ensureBackfilled('a');
        // Level I–III, Completions I–II, Skills at Lv5 I, Habit streak I
        // (7) as badges; Habit streak II (30) and the 1st Mastery as tokens.
        expect(summary!.badges, 7);
        expect(summary.tokens, 2);
        expect(await service.bankedTokens('a'), 2);
        expect(await service.pendingAnnouncements('a'), isEmpty);
        expect(await service.hasUnseen('a'), isTrue);
        final pending = await service.pendingBackfill('a');
        expect([pending!.badges, pending.tokens], [7, 2]);
        await service.clearPendingBackfill('a');
        expect(await service.pendingBackfill('a'), isNull);
        expect(await service.ensureBackfilled('a'), isNull);
        // Event ladders start at 0.
        final cards = await service.cards('a');
        expect(
            cards
                .firstWhere((c) => c.achievement.id == 'zones_conquered')
                .stepReached,
            0);
      });

      test('a fresh character has nothing to show', () async {
        await addCharacter(db, 'a');
        final summary = await service.ensureBackfilled('a');
        expect(summary!.isEmpty, isTrue);
        expect(await service.pendingBackfill('a'), isNull);
      });

      test('the first earn on an old save runs the backfill first', () async {
        await addCharacter(db, 'a', level: 20);
        final earns =
            await service.increment('a', AchievementMetrics.questsCleared);
        expect(ids(earns), ['quests_cleared 1']);
        expect(
            ids(await service.pendingAnnouncements('a')), ['quests_cleared 1']);
        expect((await service.pendingBackfill('a'))!.badges, 2);
      });
    });

    test('the queue and "New" dots', () async {
      await addCharacter(db, 'a');
      await service.ensureBackfilled('a');
      await service.increment('a', AchievementMetrics.questsCleared, by: 10);
      await service.increment('a', AchievementMetrics.chestsOpened, by: 50);
      expect(ids(await service.pendingAnnouncements('a')),
          ['quests_cleared 1', 'quests_cleared 2', 'chests_opened 1']);
      await service.markAnnounced('a', achievementId: 'quests_cleared');
      expect(ids(await service.pendingAnnouncements('a')), ['chests_opened 1']);
      expect(await service.hasUnseen('a'), isTrue);
      await service.markSeen('a');
      expect(await service.hasUnseen('a'), isFalse);
    });

    test('deleting a character deletes its achievements', () async {
      await addCharacter(db, 'a');
      await addCharacter(db, 'b');
      await service.increment('a', AchievementMetrics.questsCleared);
      await service.increment('b', AchievementMetrics.questsCleared);
      await CharacterRepository(db: db).deleteCharacter('a');
      for (final t in [
        AchievementCounter.tableName,
        AchievementProgress.tableName
      ]) {
        final rows = await db.query(t);
        expect(rows.every((r) => r['characterId'] == 'b'), isTrue);
        expect(rows, isNotEmpty);
      }
    });
  });

  test('v46 → v47 adds the tables and the banked-tokens column', () async {
    final db = await freshDb();
    await addCharacter(db, 'a');
    await db.execute('DROP TABLE AchievementCounters');
    await db.execute('DROP TABLE AchievementProgress');
    await db.execute('ALTER TABLE Characters DROP COLUMN bankedMasteryTokens');
    await QuestvaleDB.upgradeTables(db, 46, 47);
    await QuestvaleDB.migrateAchievements(db);
    expect(await AchievementRepository(db: db).getBankedTokens('a'), 0);
    expect(await db.query('AchievementCounters'), isEmpty);
    expect(await db.query('AchievementProgress'), isEmpty);
    await db.close();
  });
}

// Pure helpers never touch the DB.
final Database _noDb = _NoDb();

class _NoDb implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('no DB');
}
