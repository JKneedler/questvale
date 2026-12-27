import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/home/player_state.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/dev_character_service.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _character = Character(
  id: 'c',
  name: 'Lab',
  characterClass: CharacterClass.mage,
  level: 10,
  gold: 0,
  currentExp: 55,
  currentHealth: 40,
  actionPoints: 3,
  skillPoints: 2,
);

CharacterSkill _skill(
        {int level = 3, int masteryAp = 0, int tokens = 0, String id = 's'}) =>
    CharacterSkill(
        id: id,
        characterId: 'c',
        skillId: 'mage-1-firebolt',
        level: level,
        masteryAp: masteryAp,
        masteryTokens: tokens);

CharacterSkill? _plan(CharacterSkill? existing,
        {int level = 3,
        bool mastered = false,
        int tokens = 0,
        bool isStarter = false}) =>
    DevCharacterService.plannedSkill(
      existing: existing,
      characterId: 'c',
      skillId: 'mage-1-firebolt',
      level: level,
      mastered: mastered,
      tokens: tokens,
      isStarter: isStarter,
      newId: () => 'new',
    );

void main() {
  sqfliteFfiInit();

  group('withLevel', () {
    test('raising pays one skill point per level and zeroes exp', () {
      final c = DevCharacterService.withLevel(_character, 80);
      expect(c.level, 80);
      expect(c.currentExp, 0);
      expect(c.skillPoints, 2 + 70);
    });

    test('lowering takes no skill points back', () {
      final c = DevCharacterService.withLevel(_character, 3);
      expect(c.level, 3);
      expect(c.skillPoints, 2);
    });

    test('clamps to 1–120', () {
      expect(DevCharacterService.withLevel(_character, 500).level,
          LevelingService.maxLevel);
      expect(DevCharacterService.withLevel(_character, -4).level, 1);
    });
  });

  group('plannedSkill', () {
    test('level 0 removes the skill, except the starter', () {
      expect(_plan(_skill(), level: 0), isNull);
      expect(_plan(_skill(), level: 0, isStarter: true)!.level, 1);
    });

    test('a new skill gets a row at the chosen level', () {
      final s = _plan(null, level: 4)!;
      expect(s.id, 'new');
      expect(s.level, 4);
      expect(s.masteryAp, 0);
    });

    test('Mastered raises to Lv5 and fills Mastery AP', () {
      final s =
          _plan(_skill(level: 2, masteryAp: 40), level: 2, mastered: true)!;
      expect(s.level, SkillMastery.requiredLevel);
      expect(s.masteryAp, SkillMastery.thresholdAp);
      expect(SkillMastery.of(s).isMastered, isTrue);
    });

    test('turning Mastered off clears full Mastery AP but keeps partial', () {
      expect(_plan(_skill(level: 5, masteryAp: 200), level: 5)!.masteryAp, 0);
      expect(_plan(_skill(level: 5, masteryAp: 60), level: 5)!.masteryAp, 60);
    });

    test('tokens are 0–3 and levels at most 5', () {
      final s = _plan(_skill(), level: 9, tokens: 7)!;
      expect(s.level, 5);
      expect(s.masteryTokens, SkillMastery.maxTokens);
      expect(_plan(_skill(), tokens: -2)!.masteryTokens, 0);
    });
  });

  group('database', () {
    late Database db;
    late DevCharacterService service;
    late Character lab;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      service = DevCharacterService(db: db);
      lab = await CharacterCreationService(db: db).create(
          name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
    });

    test('removing a slotted skill clears its slot', () async {
      var c = await service.setSkill(lab,
          skillId: 'mage-1-firebolt', level: 3, mastered: false, tokens: 0);
      final firebolt =
          c.skills.firstWhere((s) => s.skillId == 'mage-1-firebolt');
      c = await service.characterRepository
          .updateCharacter(c.copyWithActiveSkillSlot(2, firebolt));
      expect(c.activeSkillSlot2?.skillId, 'mage-1-firebolt');

      c = await service.setSkill(c,
          skillId: 'mage-1-firebolt', level: 0, mastered: false, tokens: 0);
      expect(c.skills.any((s) => s.skillId == 'mage-1-firebolt'), isFalse);
      expect(c.activeSkillSlot2, isNull);
      expect(c.activeSkillSlot1?.skillId, 'mage-1-arcane_bolt');
    });

    test('masterAll owns and Masters every skill, keeping tokens', () async {
      var c = await service.setSkill(lab,
          skillId: 'mage-1-firebolt', level: 1, mastered: false, tokens: 2);
      c = await service.masterAll(
          c, ['mage-1-arcane_bolt', 'mage-1-firebolt', 'mage-2-spark']);
      expect(c.skills.length, 3);
      for (final s in c.skills) {
        expect(SkillMastery.of(s).isMastered, isTrue, reason: s.skillId);
      }
      expect(
          c.skills
              .firstWhere((s) => s.skillId == 'mage-1-firebolt')
              .masteryTokens,
          2);
    });
  });

  test('free casting makes every skill cost nothing', () {
    const paying = PlayerState(
        character: null, playerSkills: null, playerCombatStats: null);
    const free = PlayerState(
        character: null,
        playerSkills: null,
        playerCombatStats: null,
        freeCasting: true);
    expect(paying.apCostOf(3), 3);
    expect(free.apCostOf(3), 0);
  });
}
