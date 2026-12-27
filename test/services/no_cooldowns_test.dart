import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Developer No cooldowns (vault: Account Page, "Character setup and free
// casting").

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late GameData gameData;
  setUpAll(() async => gameData = await GameData.load());

  late Database db;
  late CharacterCreationService creation;
  late CombatService combat;
  late DevRepository dev;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: QuestvaleDB.version,
          singleInstance: false,
          onCreate: (db, _) => QuestvaleDB.createTables(db),
        ));
    creation = CharacterCreationService(db: db);
    combat = CombatService(db: db);
    dev = DevRepository(db: db);
  });

  tearDown(() => db.close());

  // Frost Armor (6h cooldown, self-target) twice in a row, with 10 AP.
  Future<List<bool>> castTwice(Character character) async {
    await CharacterRepository(db: db)
        .updateCharacter(character.copyWith(actionPoints: 10));
    final skill =
        SkillService(gameData: gameData).getSkillById('mage-1-frost_armor');
    final results = <bool>[];
    for (var i = 0; i < 2; i++) {
      final current =
          await CharacterRepository(db: db).getCharacterById(character.id);
      final result = await combat.castSkill(
        skill: skill,
        character: current,
        playerCombatStats: PlayerCombatStats(
            playerLevel: 1,
            characterClass: CharacterClass.mage,
            equipments: current.equippedEquipmentList),
        targets: const [],
        encounterId: 'enc',
      );
      results.add(result.wasCast);
    }
    return results;
  }

  Future<ScheduledTimer?> cooldownOf(Character character) =>
      ScheduledTimerRepository(db: db).getTimerForOwner(
          CombatService.cooldownOwnerId(character.id, 'mage-1-frost_armor'),
          ScheduledTimerKind.skillCooldown);

  test('on a test character, casts start no cooldown', () async {
    final lab = await creation.create(
        name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
    await dev.setNoCooldowns(lab.id, true);
    expect((await dev.getFlags(lab.id)).noCooldowns, isTrue);

    expect(await castTwice(lab), [true, true]);
    expect(await cooldownOf(lab), isNull);
    // Only the cooldown is skipped: AP is still spent.
    expect(
        (await CharacterRepository(db: db).getCharacterById(lab.id))
            .actionPoints,
        10 - 4);
  });

  test('off, the second cast waits for the cooldown', () async {
    final lab = await creation.create(
        name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
    expect(await castTwice(lab), [true, false]);
    expect(await cooldownOf(lab), isNotNull);
  });

  test('a real character never skips cooldowns', () async {
    final home = await creation.create(
        name: 'Home', characterClass: CharacterClass.mage);
    await dev.setNoCooldowns(home.id, true);
    expect((await dev.getFlags(home.id)).noCooldowns, isFalse);
    expect(await castTwice(home), [true, false]);
  });

  test('the v29 migration adds the column and can run twice', () async {
    await db.execute('ALTER TABLE ${Character.characterTableName} '
        'DROP COLUMN ${Character.noCooldownsColumnName}');
    await QuestvaleDB.migrateNoCooldowns(db);
    await QuestvaleDB.migrateNoCooldowns(db);
    final columns =
        await db.rawQuery('PRAGMA table_info(${Character.characterTableName})');
    expect(columns.where((c) => c['name'] == Character.noCooldownsColumnName),
        hasLength(1));
  });
}
