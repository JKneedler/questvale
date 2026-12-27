import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/skills/slash.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/class_resource_resolver.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The Warrior's Rage (vault: Warrior skill tree, "Core Resource: Rage").

Character _warrior({int level = 1}) => Character(
      id: 'w',
      name: 'Test',
      characterClass: CharacterClass.warrior,
      level: level,
      gold: 0,
      currentExp: 0,
      currentHealth: 100,
      actionPoints: 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('Rage per hit', () {
    test('base max HP is class + level, not gear', () {
      expect(RageService.baseMaxHealthFor(_warrior()), 100);
      expect(RageService.baseMaxHealthFor(_warrior(level: 20)), 195);
    });

    test('raw hit ÷ base max HP × 250, the vault examples', () {
      // Field Rat (~6) → 15; Wild Wolf (~12) → 30, at level 1 (100 HP).
      expect(RageService.rageFromHit(6, 100), 15);
      expect(RageService.rageFromHit(12, 100), 30);
    });

    test('floor 10 and ceiling 50 per hit', () {
      expect(RageService.rageFromHit(1, 100), 10);
      expect(RageService.rageFromHit(3, 1000), 10);
      expect(RageService.rageFromHit(500, 100), 50);
      expect(RageService.rageFromHit(0, 100), 0);
    });

    test('Rage multipliers apply after the clamp', () {
      // The worked combo: the wolf on Brace, 30 × 1.25 ≈ 37.
      expect(RageService.rageFromHit(12, 100, multiplier: 1.25), 38);
      expect(RageService.rageFromHit(500, 100, multiplier: 2), 100);
    });

    test('DoT ticks use the same formula with no floor', () {
      // A tick of ~2% of base max HP gives about 5 (vault: ~2 for a
      // smaller one) — never the 10 floor.
      expect(RageService.rageFromTick(2, 100), 5);
      expect(RageService.rageFromTick(1, 250), 1);
      expect(RageService.rageFromTick(500, 100), 50);
      expect(RageService.rageFromTick(0, 100), 0);
    });
  });

  group('the bar', () {
    const empty = WarriorRage(characterId: 'w');

    test('caps at 100; the rest is overflow', () {
      final some = RageService.add(empty, 30);
      expect([some.rage.rage, some.gained, some.overflow], [30, 30, 0]);
      final over =
          RageService.add(const WarriorRage(characterId: 'w', rage: 95), 30);
      expect([over.rage.rage, over.gained, over.overflow], [100, 5, 25]);
    });

    test('fixed prices and spend-all minimums', () {
      const fixed = RageCost(amount: 30);
      const all = RageCost(amount: 50, spendAll: true);
      expect(RageService.canPay(fixed, 29), isFalse);
      expect(RageService.canPay(fixed, 30), isTrue);
      expect(RageService.amountSpent(fixed, 80), 30);
      expect(RageService.canPay(all, 49), isFalse);
      expect(RageService.amountSpent(all, 80), 80);
      expect(RageService.amountSpent(RageCost.none, 80), 0);
      expect(RageService.costLabel(fixed), '30 Rage');
      expect(RageService.costLabel(all), 'All Rage (50+)');
      expect(RageService.costLabel(RageCost.none), isNull);
    });

    test('skills.json reads both price shapes', () {
      expect(RageCost.fromJson({'cost': 30}).amount, 30);
      final all = RageCost.fromJson({'all': true, 'min': 50});
      expect([all.amount, all.spendAll], [50, true]);
    });
  });

  group('with a database', () {
    late GameData gameData;
    late Database db;
    late CharacterRepository characters;
    late Character warrior;

    setUpAll(() async => gameData = await GameData.load());

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characters = CharacterRepository(db: db);
      warrior = await CharacterCreationService(db: db)
          .create(name: 'Grim', characterClass: CharacterClass.warrior);
    });

    tearDown(() => db.close());

    PlayerCombatStats stats(Character c) => PlayerCombatStats(
        playerLevel: c.level,
        characterClass: c.characterClass,
        equipments: c.equippedEquipmentList);

    ClassCombatHooks hooksFor(Character c) =>
        SkillService(gameData: gameData).combatHooksFor(c, stats(c));

    test('a new Warrior starts with Slash, a sword and an empty bar', () async {
      expect(warrior.skills.map((s) => s.skillId), ['warrior-1-slash']);
      expect(warrior.equippedWeapon, isNotNull);
      expect((await characters.getWarriorRage(warrior.id)).rage, 0);
      final row = await db.query(WarriorRage.tableName);
      expect(row, hasLength(1));
    });

    test('deleting the Warrior removes its Rage row', () async {
      await characters.deleteCharacter(warrior.id);
      expect(await db.query(WarriorRage.tableName), isEmpty);
    });

    test('an enemy hit fills the bar from its raw size', () async {
      final hooks = hooksFor(warrior);
      expect(hooks, isA<WarriorCombatHooks>());
      final combat = CombatService(db: db);
      const rat = Enemy(
          id: 'rat',
          enemyDataId: 'field-rat',
          encounterId: 'enc',
          currentHealth: 10,
          position: 0);
      // Fully shielded or blocked: no damage taken, full Rage.
      await hooks.onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: rat,
              character: warrior,
              encounterId: 'enc',
              damageTaken: 0,
              rawDamage: 12));
      expect((await characters.getWarriorRage(warrior.id)).rage, 30);
      // A big hit is capped per hit, then the bar caps at 100.
      for (var i = 0; i < 3; i++) {
        await hooks.onPlayerHit(
            combat,
            PlayerHitEvent(
                attacker: rat,
                character: warrior,
                encounterId: 'enc',
                rawDamage: 400));
      }
      expect((await characters.getWarriorRage(warrior.id)).rage, 100);
    });

    test('DoT ticks give Rage with no floor', () async {
      final hooks = hooksFor(warrior);
      await hooks.onPlayerDotTick(
          CombatService(db: db).statusEffectService, warrior.id, 2);
      expect((await characters.getWarriorRage(warrior.id)).rage, 5);
    });

    test('the nameplate preview matches what the hit gives', () async {
      final hooks = hooksFor(warrior);
      final statuses = CombatService(db: db).statusEffectService;
      expect(
          await hooks.resourcePreviewForAttack(statuses, warrior.id, 12), 30);
      expect(await hooks.resourcePreviewForAttack(statuses, warrior.id, 1), 10);
      expect(
          await ClassCombatHooks.none
              .resourcePreviewForAttack(statuses, warrior.id, 12),
          isNull);
    });

    test('a Rage price refuses the cast before AP is spent, then spends',
        () async {
      // Slash is Rage-free; give it a price to test the gate.
      final slash = gameData.getSkillDataById('warrior-1-slash');
      final priced = SkillData(
        id: slash.id,
        characterClass: slash.characterClass,
        tier: slash.tier,
        name: slash.name,
        description: slash.description,
        iconPath: slash.iconPath,
        type: slash.type,
        buttonColor: slash.buttonColor,
        apCost: 1,
        cooldown: 0,
        targetingType: slash.targetingType,
        effects: slash.effects,
        rageCost: const RageCost(amount: 30),
      );
      final skill = Slash(data: priced, level: 1);
      final combat = CombatService(db: db);
      var current =
          await characters.updateCharacter(warrior.copyWith(actionPoints: 5));
      await characters
          .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: 20));
      final refused = await combat.castSkill(
          skill: skill,
          character: current,
          playerCombatStats: stats(current),
          targets: const [],
          encounterId: 'enc');
      expect(refused.blockReason, SkillCastBlockReason.noRage);
      current = await characters.getCharacterById(warrior.id);
      expect(current.actionPoints, 5);

      await characters
          .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: 45));
      final cast = await combat.castSkill(
          skill: skill,
          character: current,
          playerCombatStats: stats(current),
          targets: const [],
          encounterId: 'enc');
      expect(cast.wasCast, isTrue);
      expect((await characters.getWarriorRage(warrior.id)).rage, 15);
      expect((await characters.getCharacterById(warrior.id)).actionPoints, 4);
    });

    test('the resolver reports what a cast spent', () async {
      await characters
          .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: 70));
      final resolver = ClassResourceResolver.forCharacterClass(
          CharacterClass.warrior, characters);
      const finisher = SkillData(
        id: 'x',
        characterClass: CharacterClass.warrior,
        tier: 3,
        name: 'X',
        description: '',
        iconPath: '',
        type: SkillType.active,
        buttonColor: SkillButtonColor.weaponType,
        rageCost: RageCost(amount: 50, spendAll: true),
      );
      final result = await resolver.resolve(finisher, warrior);
      expect((result as RageClassResourceResult).rageSpend.spent, 70);
      expect((await characters.getWarriorRage(warrior.id)).rage, 0);
    });

    test('quest end empties the bar', () async {
      final rage = RageService(characterRepository: characters);
      await rage.gain(warrior.id, 60);
      await rage.empty(warrior.id);
      expect((await rage.rageOf(warrior.id)).rage, 0);
    });

    test('the v30 migration adds the table and is safe twice', () async {
      await db.execute('DROP TABLE ${WarriorRage.tableName}');
      await QuestvaleDB.migrateWarriorRage(db);
      await QuestvaleDB.migrateWarriorRage(db);
      expect((await characters.getWarriorRage(warrior.id)).rage, 0);
    });
  });
}
