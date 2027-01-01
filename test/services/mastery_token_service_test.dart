import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/mastery_tokens_row.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/mastery_token_service.dart';
import 'package:questvale/services/shop_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/sync_fixtures.dart';
import 'achievement_fixtures.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late MasteryTokenService service;
  late AchievementRepository repo;

  Future<void> skill(String id, {bool mastered = true, int tokens = 0}) =>
      db.insert(CharacterSkill.characterSkillTableName, {
        CharacterSkill.idColumnName: 'a-$id',
        CharacterSkill.characterIdColumnName: 'a',
        CharacterSkill.skillIdColumnName: id,
        CharacterSkill.levelColumnName: mastered ? 5 : 4,
        CharacterSkill.masteryApColumnName: SkillMastery.thresholdAp,
        CharacterSkill.masteryTokensColumnName: tokens,
      });

  Future<int> tokensOn(String id) async =>
      (await db.query(CharacterSkill.characterSkillTableName,
              where: '${CharacterSkill.skillIdColumnName} = ?',
              whereArgs: [id]))
          .first[CharacterSkill.masteryTokensColumnName] as int;

  Future<int> gold() async => (await db.query(Character.characterTableName))
      .first[Character.goldColumnName] as int;

  Future<void> setGold(int gold) =>
      db.update(Character.characterTableName, {Character.goldColumnName: gold});

  Future<void> startQuest({bool finished = false}) =>
      db.insert(Quest.questTableName, {
        Quest.idColumnName: 'q',
        Quest.characterIdColumnName: 'a',
        Quest.zoneColumnName: 'fieldlands',
        Quest.numFloorsColumnName: 1,
        Quest.numEncountersCurFloorColumnName: 1,
        Quest.curFloorColumnName: 1,
        Quest.curEncounterNumColumnName: 1,
        Quest.createdAtColumnName: DateTime(2027).millisecondsSinceEpoch,
        if (finished)
          Quest.completedAtColumnName: DateTime(2027).millisecondsSinceEpoch,
      });

  setUp(() async {
    db = await freshDb();
    repo = AchievementRepository(db: db);
    service = MasteryTokenService(db: db, zones: zones);
    await addCharacter(db, 'a', level: 40);
  });
  tearDown(() => db.close());

  test('the Add token preview fills in the next step', () {
    final firebolt = skills.firstWhere((s) => s.name == 'Firebolt');
    expect(masteryEffectText(firebolt, 0), contains('50%'));
    expect(masteryEffectText(firebolt, 1), contains('67%'));
    expect(masteryEffectText(firebolt, 3), contains('100%'));
  });

  test('the move price is 1 Q of the current tier', () {
    expect(service.movePrice(40),
        ForgeService.questGold(ShopService.currentTier(40, zones), zones));
    expect(service.movePrice(40), greaterThan(service.movePrice(1)));
  });

  group('Add token', () {
    test('moves a banked token onto a Mastered skill', () async {
      await skill('s1');
      await repo.addBankedTokens('a', 2);
      expect(await service.addToken('a', 's1'), isTrue);
      expect(await tokensOn('s1'), 1);
      expect(await service.bankedTokens('a'), 1);
    });

    test('needs a banked token, a Mastered skill and room', () async {
      await skill('s1', mastered: false);
      await skill('s2', tokens: SkillMastery.maxTokens);
      await skill('s3');
      expect(await service.addToken('a', 's3'), isFalse, reason: 'none banked');
      await repo.addBankedTokens('a', 1);
      expect(await service.addToken('a', 's1'), isFalse);
      expect(await service.addToken('a', 's2'), isFalse);
      expect(await service.bankedTokens('a'), 1);
    });

    test('works during a quest', () async {
      await skill('s1');
      await repo.addBankedTokens('a', 1);
      await startQuest();
      expect(await service.addToken('a', 's1'), isTrue);
    });
  });

  group('Move token', () {
    setUp(() async {
      await skill('from', tokens: 2);
      await skill('to', tokens: 1);
    });

    test('moves one token and takes 1 Q', () async {
      final price = service.movePrice(40);
      await setGold(price + 5);
      expect(await service.moveToken('a', 'from', 'to'), isTrue);
      expect(await tokensOn('from'), 1);
      expect(await tokensOn('to'), 2);
      expect(await gold(), 5);
    });

    test('not during a quest; a finished one waiting on its summary is fine',
        () async {
      await setGold(1 << 30);
      await startQuest();
      expect(await service.moveToken('a', 'from', 'to'), isFalse);
      expect(await tokensOn('from'), 2);
      await db.delete(Quest.questTableName);
      await startQuest(finished: true);
      expect(await service.moveToken('a', 'from', 'to'), isTrue);
    });

    test('not without the gold, to a full or unmastered skill, or to itself',
        () async {
      await skill('full', tokens: SkillMastery.maxTokens);
      await skill('raw', mastered: false);
      await setGold(service.movePrice(40) - 1);
      expect(await service.moveToken('a', 'from', 'to'), isFalse);
      await setGold(1 << 30);
      expect(await service.moveToken('a', 'from', 'full'), isFalse);
      expect(await service.moveToken('a', 'from', 'raw'), isFalse);
      expect(await service.moveToken('a', 'from', 'from'), isFalse);
      expect(await tokensOn('from'), 2);
      expect(await gold(), 1 << 30);
    });
  });

  group('dev kit', () {
    late AchievementService achievements;

    setUp(() {
      achievements = AchievementService(
          repository: repo, catalogue: catalogue, zones: zones, skills: skills);
    });

    test('earn everything pays all 24 tokens and queues the earns', () async {
      final earns = await achievements.earnEverything('a');
      expect(earns, isNotEmpty);
      expect(await achievements.bankedTokens('a'), 24);
      expect(await achievements.pendingAnnouncements('a'), isNotEmpty);
      expect(await achievements.earnEverything('a'), isEmpty);
    });

    test('class ladders follow the class', () async {
      await addCharacter(db, 'w', characterClass: CharacterClass.warrior);
      await achievements.earnEverything('w');
      final ids = [
        for (final c in await achievements.cards('w'))
          if (c.isComplete) c.achievement.id
      ];
      expect(ids, contains('warrior_rage'));
      expect(ids, isNot(contains('mage_motes')));
    });

    test('reset clears progress and the bank; the backfill runs again',
        () async {
      await achievements.earnEverything('a');
      await achievements.resetAll('a');
      expect(await achievements.bankedTokens('a'), 0);
      expect(await achievements.badgeCount('a'), 0);
      expect(await achievements.ensureBackfilled('a'), isNotNull);
    });

    test('grant banks tokens', () async {
      await achievements.grantTokens('a', 3);
      expect(await achievements.bankedTokens('a'), 3);
    });
  });
}
