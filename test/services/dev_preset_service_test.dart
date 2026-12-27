import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/dev_preset_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Developer presets (vault: Account Page, "Presets").

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late GameData gameData;
  setUpAll(() async => gameData = await GameData.load());

  test('a full set is one item per slot and two rings', () {
    final set = DevPresetPlan.gearSet(CharacterClass.mage);
    expect(set, hasLength(EquipmentSlot.values.length + 1));
    expect(set.where((t) => t.slot == EquipmentSlot.ring), hasLength(2));
    expect(set.first.slot, EquipmentSlot.weapon);
  });

  test('the skill bar takes the highest tiers\' active skills', () {
    final mage =
        gameData.skills.where((s) => s.characterClass == CharacterClass.mage);
    final bar = DevPresetPlan.skillBar(mage);
    expect(bar, hasLength(5));
    final tiers = [for (final id in bar) gameData.getSkillDataById(id).tier];
    expect(tiers, orderedEquals([...tiers]..sort((a, b) => b - a)));
    expect(
        bar.every((id) => gameData.getSkillDataById(id).type.name == 'active'),
        isTrue);
  });

  group('apply', () {
    late Database db;
    late DevPresetService presets;
    late CharacterCreationService creation;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      creation = CharacterCreationService(db: db);
      presets = DevPresetService(db: db, gameData: gameData);
    });

    tearDown(() => db.close());

    Future<String> testMage() async => (await creation.create(
            name: 'Lab', characterClass: CharacterClass.mage, isTest: true))
        .id;

    test('Endgame: level 80, everything Mastered, Legendary set', () async {
      final id = await testMage();
      final character = (await presets.apply(id, DevPreset.endgame))!;

      expect(character.level, 80);
      final mageSkills = gameData.skills
          .where((s) => s.characterClass == CharacterClass.mage)
          .toList();
      expect(character.skills, hasLength(mageSkills.length));
      for (final skill in character.skills) {
        final mastery = SkillMastery.of(skill);
        expect(skill.level, 5);
        expect(mastery.isMastered, isTrue);
        expect(skill.masteryTokens, 3);
      }
      final worn = character.equippedEquipmentList;
      expect(worn, hasLength(8));
      expect(worn.every((e) => e.tier == 6 && e.rarity == Rarity.legendary),
          isTrue);
      expect(character.activeSkillSlot5, isNotNull);
      expect(character.actionPoints, gameData.balance.apHoldingHardCap);
      expect(character.currentHealth, greaterThan(70));
      expect((await DevRepository(db: db).getFlags(id)).freeCasting, isTrue);
    });

    test('Mid stops at Tier 3', () async {
      final id = await testMage();
      final character = (await presets.apply(id, DevPreset.mid))!;
      expect(character.level, 40);
      final tiers = {
        for (final skill in character.skills)
          gameData.getSkillDataById(skill.skillId).tier
      };
      expect(tiers, {1, 2, 3});
      expect(character.equippedEquipmentList.every((e) => e.tier == 3), isTrue);
      expect((await DevRepository(db: db).getFlags(id)).freeCasting, isFalse);
    });

    test('Fresh after Endgame goes back to the starter kit', () async {
      final id = await testMage();
      await presets.apply(id, DevPreset.endgame);
      final character = (await presets.apply(id, DevPreset.fresh))!;

      expect(character.level, 1);
      expect(character.skills.map((s) => s.skillId),
          [CharacterClass.mage.starterSkillId]);
      expect(character.skills.single.level, 1);
      expect(character.activeSkillSlot1?.skillId,
          CharacterClass.mage.starterSkillId);
      expect(character.activeSkillSlot2, isNull);
      expect(character.equippedEquipmentList, hasLength(1));
      expect(await EquipmentRepository(db: db).getEquipmentByCharacterId(id),
          hasLength(1));
      expect((await DevRepository(db: db).getFlags(id)).freeCasting, isFalse);
    });

    test('a real character is never touched', () async {
      final home = await creation.create(
          name: 'Home', characterClass: CharacterClass.mage);
      expect(await presets.apply(home.id, DevPreset.endgame), isNull);
      final after = await CharacterRepository(db: db).getCharacterById(home.id);
      expect(after.level, 1);
      expect(after.skills, hasLength(1));
    });
  });
}
