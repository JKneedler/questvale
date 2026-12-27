import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/skills/quick_strike.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_resource_resolver.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/widgets/qv_shadow_bar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The Rogue's Shadow (vault: Rogue skill tree, "Shadow — the Rogue's
// resource").

final _t0 = DateTime(2026, 12, 27, 8);

RogueShadow _bar(double shadow, {DateTime? lastAttackAt, DateTime? asOf}) =>
    RogueShadow(
        characterId: 'r',
        shadow: shadow,
        asOf: asOf ?? _t0,
        lastAttackAt: lastAttackAt);

SkillData _skill(SkillCategory category,
        {ShadowCost shadowCost = ShadowCost.none, bool? attack}) =>
    SkillData(
      id: 'rogue-x',
      characterClass: CharacterClass.rogue,
      tier: 1,
      name: 'X',
      description: 'x%',
      iconPath: '',
      type: SkillType.active,
      buttonColor: SkillButtonColor.weaponType,
      apCost: 1,
      cooldown: 0,
      targetingType: SkillTargetingType.singleEnemy,
      effects: const [
        SkillEffectComponent(
            kind: SkillEffectKind.damage,
            baseValue: 1,
            damageType: SkillDamageType.physical)
      ],
      category: category,
      declaredAttack: attack,
      shadowCost: shadowCost,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('refill', () {
    test('empty to full in 6h when nothing pauses it', () {
      final empty = _bar(0);
      expect(
          ShadowService.settle(empty, _t0.add(const Duration(hours: 3))).value,
          50);
      final full =
          ShadowService.settle(empty, _t0.add(const Duration(hours: 6)));
      expect(full.value, 100);
      expect(full.isFull, isTrue);
      expect(full.fullSince, _t0.add(const Duration(hours: 6)));
      // Past full it stays at the cap, and full-since doesn't move.
      final later =
          ShadowService.settle(full, _t0.add(const Duration(hours: 9)));
      expect(later.value, 100);
      expect(later.fullSince, _t0.add(const Duration(hours: 6)));
    });

    test('an attack holds the refill for the 1h lurk delay', () {
      final lurking = _bar(10, lastAttackAt: _t0);
      expect(
          ShadowService.settle(lurking, _t0.add(const Duration(minutes: 59)))
              .shadow,
          10);
      // 30 min after the lurk ends: +8.33.
      expect(
          ShadowService.settle(lurking, _t0.add(const Duration(minutes: 90)))
              .value,
          18);
      expect(
          ShadowService.lurkLeft(lurking, _t0.add(const Duration(minutes: 18))),
          const Duration(minutes: 42));
      expect(ShadowService.lurkLeft(lurking, _t0.add(const Duration(hours: 2))),
          isNull);
    });

    test('settling in steps gives the same bar as settling once', () {
      var stepped = _bar(0, lastAttackAt: _t0);
      for (var m = 10; m <= 300; m += 10) {
        stepped = ShadowService.settle(stepped, _t0.add(Duration(minutes: m)));
      }
      final once = ShadowService.settle(
          _bar(0, lastAttackAt: _t0), _t0.add(const Duration(minutes: 300)));
      expect(stepped.shadow, closeTo(once.shadow, 1e-6));
    });

    test('time to full counts the lurk still to run', () {
      expect(ShadowService.timeToFull(_bar(50, lastAttackAt: _t0), _t0),
          const Duration(hours: 4));
      expect(ShadowService.timeToFull(_bar(100), _t0), Duration.zero);
    });

    test('a full bar shows no lurk, even right after an attack', () {
      final full = _bar(100, lastAttackAt: _t0);
      expect(ShadowService.lurkLeft(full, _t0), isNull);
      expect(QvShadowBar.label(full, _t0), '100 Shadow');
      expect(
          QvShadowBar.label(_bar(20, lastAttackAt: _t0), _t0), 'Lurking… 1h');
      expect(
          QvShadowBar.label(_bar(20, lastAttackAt: _t0),
              _t0.add(const Duration(minutes: 18))),
          'Lurking… 42m');
    });
  });

  group('casts', () {
    test('ordinary and ambush skills are attacks; the rest are not', () {
      expect(_skill(SkillCategory.ordinary).isAttack, isTrue);
      expect(_skill(SkillCategory.ambush).isAttack, isTrue);
      expect(_skill(SkillCategory.trick).isAttack, isFalse);
      expect(_skill(SkillCategory.selfBuff).isAttack, isFalse);
      expect(_skill(SkillCategory.basic).isAttack, isFalse);
      // Dormant Toxin and Spring: ordinary, but they deal no damage.
      expect(_skill(SkillCategory.ordinary, attack: false).isAttack, isFalse);
    });

    test('an attack restarts the lurk; a trick or the basic attack does not',
        () {
      final bar = _bar(40, lastAttackAt: _t0);
      final later = _t0.add(const Duration(hours: 2));
      final hit =
          ShadowService.afterCast(bar, _skill(SkillCategory.ordinary), later);
      expect(hit.lurkRestarted, isTrue);
      expect(hit.shadow!.lastAttackAt, later);
      expect(hit.spent, 0);
      final trick =
          ShadowService.afterCast(bar, _skill(SkillCategory.trick), later);
      expect(trick.lurkRestarted, isFalse);
      expect(trick.shadow!.lastAttackAt, _t0);
      final basic =
          ShadowService.afterCast(bar, _skill(SkillCategory.basic), later);
      expect(basic.lurkRestarted, isFalse);
    });

    test('an ambush spends the whole settled bar', () {
      final bar = _bar(40);
      final at = _t0.add(const Duration(hours: 1));
      final ambush = ShadowService.afterCast(
          bar,
          _skill(SkillCategory.ambush,
              shadowCost: const ShadowCost(minimum: 40)),
          at);
      expect(ambush.spent, 56);
      expect(ambush.shadow!.shadow, closeTo(0.67, 0.01));
      expect(ambush.shadow!.lastAttackAt, at);
      expect(ambush.shadow!.fullSince, isNull);
    });

    test('ambush minimum and full-bar prices', () {
      expect(ShadowService.canPay(const ShadowCost(minimum: 40), 39), isFalse);
      expect(ShadowService.canPay(const ShadowCost(minimum: 40), 40), isTrue);
      expect(ShadowService.canPay(ShadowCost.none, 0), isTrue);
      expect(ShadowService.costLabel(const ShadowCost(minimum: 40)),
          'All Shadow (40+)');
      expect(ShadowService.costLabel(const ShadowCost(minimum: 100)),
          'Full Shadow');
      expect(ShadowService.costLabel(ShadowCost.none), isNull);
    });

    test('an ambush scales with what it spent', () {
      // Ambush at Lv1: 100% + up to 200%.
      expect(
          ShadowService.ambushMultiplier(base: 1, bonusAtFull: 2, spent: 100),
          3);
      expect(ShadowService.ambushMultiplier(base: 1, bonusAtFull: 2, spent: 40),
          closeTo(1.8, 1e-9));
    });

    test('skills.json reads the category, attack flag and Shadow price', () {
      final data = SkillData.fromJson({
        'id': 'x',
        'class': 1,
        'tier': 1,
        'name': 'X',
        'description': '',
        'iconPath': '',
        'buttonColor': 0,
        'type': 0,
        'category': 1,
        'shadow': {'min': 40},
      });
      expect(data.category, SkillCategory.ambush);
      expect(data.shadowCost.minimum, 40);
      expect(data.isAmbush, isTrue);
      final dormant = SkillData.fromJson({
        'id': 'y',
        'class': 1,
        'tier': 2,
        'name': 'Y',
        'description': '',
        'iconPath': '',
        'buttonColor': 0,
        'type': 0,
        'attack': false,
      });
      expect(dormant.category, SkillCategory.ordinary);
      expect(dormant.isAttack, isFalse);
    });
  });

  group('gains', () {
    test('a sprung trick refills +25, capped; the rest is overflow', () {
      final gain = ShadowService.add(_bar(90), ShadowService.trickRefill, _t0);
      expect(gain.gained, 10);
      expect(gain.overflow, 15);
      expect(gain.shadow.isFull, isTrue);
      expect(gain.shadow.fullSince, _t0);
      // It never ends the lurk delay.
      final lurking = ShadowService.add(_bar(10, lastAttackAt: _t0), 25, _t0);
      expect(lurking.shadow.value, 35);
      expect(lurking.shadow.lastAttackAt, _t0);
    });
  });

  group('in the database', () {
    late Database db;
    late CharacterRepository characters;
    late Character rogue;
    late GameData gameData;

    setUpAll(() async => gameData = await GameData.load());

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characters = CharacterRepository(db: db);
      rogue = await CharacterCreationService(db: db)
          .create(name: 'Vex', characterClass: CharacterClass.rogue);
    });

    tearDown(() => db.close());

    PlayerCombatStats stats(Character c) => PlayerCombatStats(
        playerLevel: c.level,
        characterClass: c.characterClass,
        equipments: c.equippedEquipmentList);

    test('a new Rogue starts with Quick Strike, daggers and a full bar',
        () async {
      expect(rogue.skills.map((s) => s.skillId), ['rogue-1-quick_strike']);
      expect(rogue.equippedWeapon?.type.name, 'daggers');
      final shadow = await ShadowService(characterRepository: characters)
          .shadowOf(rogue.id);
      expect(shadow.value, 100);
      expect(await db.query(RogueShadow.tableName), hasLength(1));
    });

    test('deleting the Rogue removes its Shadow row', () async {
      await characters.deleteCharacter(rogue.id);
      expect(await db.query(RogueShadow.tableName), isEmpty);
    });

    test('Quick Strike never touches the bar', () async {
      final service = ShadowService(characterRepository: characters);
      await service.set(rogue.id, 30);
      final current =
          await characters.updateCharacter(rogue.copyWith(actionPoints: 3));
      final skill = QuickStrike(
          data: gameData.getSkillDataById(QuickStrike.skillId), level: 1);
      final result = await CombatService(db: db).castSkill(
          skill: skill,
          character: current,
          playerCombatStats: stats(current),
          targets: const [],
          encounterId: 'enc');
      expect(result.wasCast, isTrue);
      final after = await characters.getRogueShadow(rogue.id);
      expect(after.lastAttackAt, isNull);
      expect(after.value, greaterThanOrEqualTo(30));
    });

    test('an ambush below its minimum is refused before AP; then spends all',
        () async {
      final service = ShadowService(characterRepository: characters);
      final ambush = QuickStrike(
          data: _skill(SkillCategory.ambush,
              shadowCost: const ShadowCost(minimum: 40)),
          level: 1);
      final combat = CombatService(db: db);
      var current =
          await characters.updateCharacter(rogue.copyWith(actionPoints: 5));
      await service.set(rogue.id, 30);
      final refused = await combat.castSkill(
          skill: ambush,
          character: current,
          playerCombatStats: stats(current),
          targets: const [],
          encounterId: 'enc');
      expect(refused.blockReason, SkillCastBlockReason.noShadow);
      current = await characters.getCharacterById(rogue.id);
      expect(current.actionPoints, 5);

      await service.set(rogue.id, 70);
      final cast = await combat.castSkill(
          skill: ambush,
          character: current,
          playerCombatStats: stats(current),
          targets: const [],
          encounterId: 'enc');
      expect(cast.wasCast, isTrue);
      final after = await characters.getRogueShadow(rogue.id);
      expect(after.value, 0);
      expect(after.lastAttackAt, isNotNull);
      expect((await characters.getCharacterById(rogue.id)).actionPoints, 4);
    });

    test('the resolver reports what an ambush spent', () async {
      await ShadowService(characterRepository: characters).set(rogue.id, 64);
      final resolver = ClassResourceResolver.forCharacterClass(
          CharacterClass.rogue, characters);
      final result = await resolver.resolve(
          _skill(SkillCategory.ambush,
              shadowCost: const ShadowCost(minimum: 40)),
          rogue);
      final spend = (result as ShadowClassResourceResult).shadowSpend;
      expect(spend.spent, 64);
      expect(spend.lurkRestarted, isTrue);
    });

    test('the bar refills on the game clock (time skip)', () async {
      final service = ShadowService(characterRepository: characters);
      await service.set(rogue.id, 0);
      Clock.setOffset(const Duration(hours: 3));
      addTearDown(() => Clock.setOffset(Duration.zero));
      expect(
          (await service.shadowOf(rogue.id)).value, inInclusiveRange(49, 50));
    });

    test('quest start and end refill the bar and end the lurk', () async {
      final service = ShadowService(characterRepository: characters);
      await service.spendFor(
          _skill(SkillCategory.ambush,
              shadowCost: const ShadowCost(minimum: 40)),
          rogue);
      expect((await service.shadowOf(rogue.id)).value, 0);
      await service.fill(rogue.id);
      final full = await characters.getRogueShadow(rogue.id);
      expect(full.value, 100);
      expect(full.lastAttackAt, isNull);
    });

    test('the v32 migration adds the table and is safe twice', () async {
      await db.execute('DROP TABLE ${RogueShadow.tableName}');
      await QuestvaleDB.migrateRogueShadow(db);
      await QuestvaleDB.migrateRogueShadow(db);
      expect((await characters.getRogueShadow(rogue.id)).value, 100);
    });
  });
}
