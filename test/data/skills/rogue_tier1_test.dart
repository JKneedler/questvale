import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/skills/ambush.dart';
import 'package:questvale/data/skills/cunning.dart';
import 'package:questvale/data/skills/keen_eye.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Rogue Tier 1 and the tricks engine (vault: Rogue skill tree, "Tier 1 —
// Cutpurse", Tricks).

// Never crits, never blocks.
class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // reconcile cancels attack warnings through the notifications plugin.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  late GameData gameData;
  late SkillService skills;
  setUpAll(() async {
    gameData = await GameData.load();
    skills = SkillService(gameData: gameData);
  });

  SkillData data(String id) => gameData.getSkillDataById(id);

  group('Tier 1 data', () {
    test('Quick Strike plus 5 actives and 2 passives, all at Tier 1', () {
      final tier1 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.rogue)
          .where((s) => s.tier == 1)
          .toList();
      expect(tier1.where((s) => s.type == SkillType.active), hasLength(6));
      expect(tier1.where((s) => s.type == SkillType.passive), hasLength(2));
    });

    test('costs, cooldowns and categories follow the vault table', () {
      List<Object?> row(String id) =>
          [data(id).apCost, data(id).cooldown, data(id).category];
      expect(row('rogue-1-precise_strike'), [1, 0.5, SkillCategory.ordinary]);
      expect(row('rogue-1-ambush'), [2, 2.0, SkillCategory.ambush]);
      expect(row('rogue-1-envenom'), [1, 1.0, SkillCategory.ordinary]);
      expect(row('rogue-1-tripwire'), [2, 6.0, SkillCategory.trick]);
      expect(row('rogue-1-shadowstep'), [1, 8.0, SkillCategory.selfBuff]);
      expect(data('rogue-1-ambush').shadowCost.minimum, 40);
      // Rigging and self-buffs aren't attacks; strikes are.
      expect(data('rogue-1-precise_strike').isAttack, isTrue);
      expect(data('rogue-1-envenom').isAttack, isTrue);
      expect(data('rogue-1-ambush').isAttack, isTrue);
      expect(data('rogue-1-tripwire').isAttack, isFalse);
      expect(data('rogue-1-shadowstep').isAttack, isFalse);
      expect(data('rogue-1-quick_strike').isAttack, isFalse);
    });

    test('Lv1 → Lv5 numbers', () {
      double dmg(String id, int level) =>
          data(id).damageEffect!.valueAtLevel(level);
      expect(
          [dmg('rogue-1-precise_strike', 1), dmg('rogue-1-precise_strike', 5)],
          [1.5, 3.0]);
      expect([dmg('rogue-1-ambush', 1), dmg('rogue-1-ambush', 5)], [2.0, 4.0]);
      expect(
          [dmg('rogue-1-tripwire', 1), dmg('rogue-1-tripwire', 5)], [1.5, 3.0]);
      final poison =
          data('rogue-1-envenom').statusMagnitude(StatusEffectType.poison)!;
      expect([poison.valueAtLevel(1), poison.valueAtLevel(5)], [2, 4]);
    });

    test('Keen Eye: crit chance and extra trick refill', () {
      final passive =
          skills.getPassiveSkillById(KeenEye.skillId, level: 5) as KeenEye;
      final mods = {for (final m in passive.statModifiers()) m.type: m.value};
      expect(mods[StatModifierType.critChance], closeTo(0.1, 1e-9));
      expect(mods[StatModifierType.trickRefill], closeTo(15, 1e-9));
      expect(passive.description, contains('10%'));
      expect(passive.description, contains('15 extra Shadow'));
    });

    test('Cunning: Poison damage and trick damage', () {
      final passive =
          skills.getPassiveSkillById(Cunning.skillId, level: 5) as Cunning;
      final mods = {for (final m in passive.statModifiers()) m.type: m.value};
      expect(mods[StatModifierType.poisonDamage], closeTo(0.25, 1e-9));
      expect(mods[StatModifierType.trickDamage], closeTo(0.25, 1e-9));
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.shadowstep.index, 25);
      expect(StatusEffectType.shadowstep.isSelfBuff, isTrue);
      expect(StatModifierType.trickDamage.index, 53);
      expect(StatModifierType.trickRefill.index, 54);
      expect(StatModifierType.trickRefill.equipmentTierValue(3), 0);
      expect(SkillButtonColor.poisonGreen.index, 4);
    });

    test('a Rigged marker stores its trick', () {
      expect(
          RogueTrick.fromStacks(RogueTrick.tripwire.code), RogueTrick.tripwire);
      expect(RogueTrick.fromStacks(99), isNull);
      expect(RogueTrick.tripwire.damageReduction, 0.5);
    });
  });

  group('casting', () {
    late Database db;
    late CharacterRepository characters;
    late EnemyRepository enemies;
    late CombatService combat;
    late Character rogue;
    const dummy = Enemy(
        id: 'dummy',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 100000,
        position: 0);

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characters = CharacterRepository(db: db);
      enemies = EnemyRepository(db: db);
      combat = CombatService(db: db, random: _NoRolls());
      rogue = await CharacterCreationService(db: db)
          .create(name: 'Vex', characterClass: CharacterClass.rogue);
      rogue =
          await characters.updateCharacter(rogue.copyWith(actionPoints: 30));
      await enemies.insertEnemy(dummy);
    });

    tearDown(() => db.close());

    List<CharacterSkill> owning(List<String> ids) => [
          ...rogue.skills,
          for (final id in ids)
            CharacterSkill(
                id: id, characterId: rogue.id, skillId: id, level: 5),
        ];

    PlayerCombatStats stats(Character c) => PlayerCombatStats(
        playerLevel: c.level,
        characterClass: c.characterClass,
        equipments: c.equippedEquipmentList,
        passiveModifiers: skills.passiveModifiersFor(c));

    Future<Character> current({List<CharacterSkill>? owned}) async =>
        (await characters.getCharacterById(rogue.id))
            .copyWith(skills: owned ?? rogue.skills);

    Future<SkillCastResult> cast(String id,
        {List<Enemy> targets = const [dummy],
        List<CharacterSkill>? owned}) async {
      final who = await current(owned: owned);
      final s = stats(who);
      return combat.castSkill(
          skill: skills.getSkillById(id, level: 5),
          character: who,
          playerCombatStats: s,
          targets: targets,
          encounterId: 'enc',
          hooks: skills.combatHooksFor(who, s));
    }

    Future<int> dummyLost() async =>
        dummy.currentHealth -
        (await enemies.getEnemyById(dummy.id)).currentHealth;

    Future<RogueShadow> shadow() => characters.getRogueShadow(rogue.id);

    Future<void> setShadow(double value) => characters.updateRogueShadow(
        RogueShadow(characterId: rogue.id, shadow: value, asOf: Clock.now()));

    double attack() => stats(rogue).attackPowerFor(SkillDamageType.physical);

    test('a Rogue gets RogueCombatHooks', () {
      expect(
          skills.combatHooksFor(rogue, stats(rogue)), isA<RogueCombatHooks>());
    });

    test('Precise Strike hits for 300% at Lv5 and restarts the lurk', () async {
      expect((await cast('rogue-1-precise_strike')).wasCast, isTrue);
      expect(await dummyLost(), (attack() * 3.0).round());
      expect((await shadow()).lastAttackAt, isNotNull);
    });

    test('Quick Strike never touches Shadow', () async {
      await cast('rogue-1-quick_strike');
      final bar = await shadow();
      expect(bar.lastAttackAt, isNull);
      expect(bar.value, 100);
    });

    test('Ambush on a full bar: 100% + 400%, and the bar is spent', () async {
      expect((await cast('rogue-1-ambush')).wasCast, isTrue);
      expect(await dummyLost(), (attack() * 5.0).round());
      expect((await shadow()).value, 0);
    });

    test('Ambush scales to the Shadow spent', () async {
      await setShadow(60);
      await cast('rogue-1-ambush');
      expect(await dummyLost(), (attack() * (1 + 4.0 * 0.6)).round());
      final ambush = skills.getSkillById(Ambush.skillId, level: 1) as Ambush;
      expect(ambush.multiplierFor(100), 3.0);
      expect(ambush.multiplierFor(40), closeTo(1.8, 1e-9));
    });

    test('Ambush below 40 Shadow is refused before AP is spent', () async {
      await setShadow(30);
      final result = await cast('rogue-1-ambush');
      expect(result.wasCast, isFalse);
      expect(result, SkillCastResult.noShadow);
      expect((await current()).actionPoints, 30);
    });

    test('Ambush always crits an Exposed target', () async {
      await combat.statusEffectService.applyExposed(
          targetId: dummy.id,
          encounterId: 'enc',
          duration: const Duration(hours: 6));
      await cast('rogue-1-ambush');
      expect(await dummyLost(),
          closeTo(attack() * 5.0 * BASE_CRIT_DAMAGE_MULTIPLIER, 1));
    });

    test('Envenom: 80% Physical and 4 Poison stacks at Lv5', () async {
      await cast('rogue-1-envenom');
      expect(await dummyLost(), (attack() * 0.8).round());
      final poison = await combat.statusEffectService.statusEffectRepository
          .getInstance(dummy.id, StatusEffectType.poison);
      expect(poison!.stacks, 4);
      // Each stack weakens the dummy's attacks by 2%.
      final sources = await combat.statusEffectService
          .damageReductionSources(attackerId: dummy.id, defenderId: rogue.id);
      expect(sources.single, closeTo(0.08, 1e-9));
    });

    group('Tripwire', () {
      Future<PlayerHitOutcome> hitBy(Enemy attacker,
          {List<CharacterSkill>? owned}) async {
        final who = await current(owned: owned ?? owning(['rogue-1-tripwire']));
        return skills.combatHooksFor(who, stats(who)).onPlayerHit(
            combat,
            PlayerHitEvent(
                attacker: await enemies.getEnemyById(attacker.id),
                character: who,
                encounterId: 'enc',
                rawDamage: 10,
                damageTaken: 5));
      }

      test('rigs the target without restarting the lurk', () async {
        expect((await cast('rogue-1-tripwire')).wasCast, isTrue);
        expect(await combat.statusEffectService.riggedTrick(dummy.id),
            RogueTrick.tripwire);
        expect(await dummyLost(), 0);
        expect((await shadow()).lastAttackAt, isNull);
        // The rigged enemy's attack lands at half damage.
        expect(
            await combat.statusEffectService.damageReductionSources(
                attackerId: dummy.id, defenderId: rogue.id),
            [0.5]);
      });

      test('springs on the enemy hit: damage, +25 Shadow, marker cleared',
          () async {
        await cast('rogue-1-tripwire');
        await setShadow(50);
        final hooks = skills.combatHooksFor(rogue, stats(rogue));
        expect(
            await hooks.resourcePreviewForAttack(
                combat.statusEffectService, rogue.id, 10,
                attackerId: dummy.id),
            25);
        final outcome = await hitBy(dummy);
        expect(outcome.enemiesChanged, isTrue);
        expect(
            await dummyLost(),
            (stats(rogue).attackPowerWith(DamageType.physical,
                        source: DamageSource.selfFiring) *
                    3.0)
                .round());
        expect((await shadow()).value, 75);
        expect(await combat.statusEffectService.riggedTrick(dummy.id), isNull);
        expect(
            await hooks.resourcePreviewForAttack(
                combat.statusEffectService, rogue.id, 10,
                attackerId: dummy.id),
            isNull);
        // A second hit springs nothing.
        await hitBy(dummy);
        expect((await shadow()).value, 75);
      });

      test('Keen Eye adds 15 Shadow, Cunning +25% trick damage', () async {
        final owned =
            owning(['rogue-1-tripwire', KeenEye.skillId, Cunning.skillId]);
        await cast('rogue-1-tripwire', owned: owned);
        await setShadow(10);
        await hitBy(dummy, owned: owned);
        expect((await shadow()).value, 10 + 25 + 15);
        final who = await current(owned: owned);
        expect(
            await dummyLost(),
            (stats(who).attackPowerWith(DamageType.physical,
                        source: DamageSource.selfFiring, extraLines: [0.25]) *
                    3.0)
                .round());
      });

      test('a real enemy attack springs it in reconcile', () async {
        const jab = EnemyAttackData(
            name: 'Jab',
            damage: 10,
            damageType: DamageType.physical,
            cooldown: 1,
            weight: 1);
        const sparring = EnemyData(
            id: 'dummy',
            name: 'Dummy',
            rarity: Rarity.common,
            enemyType: EnemyType.monster,
            experience: 0,
            health: 1000000,
            minGold: 0,
            maxGold: 0,
            spawnRate: 1,
            attacks: [jab],
            drops: []);
        await cast('rogue-1-tripwire');
        await setShadow(50);
        final engine = EnemyAttackSchedulingService(db: db);
        final encounter = Encounter(
            id: 'enc',
            encounterType: EncounterType.genericCombat,
            questId: 'q',
            createdAt: Clock.now(),
            enemies: [await enemies.getEnemyById(dummy.id)]);
        await engine.scheduleNextMove(
            enemy: dummy, enemyData: sparring, encounter: encounter);
        await engine.forceAttackNow(dummy.id);
        final who = await current();
        final healthBefore = who.currentHealth;
        final s = stats(who);
        await engine.reconcile(
            encounter: encounter,
            character: who,
            playerCombatStats: s,
            enemyDataFor: (_) => sparring,
            hooks: skills.combatHooksFor(who, s));
        expect(await combat.statusEffectService.riggedTrick(dummy.id), isNull);
        expect(await dummyLost(), greaterThan(0));
        expect((await shadow()).value, 75);
        // Half of a 10-damage jab (before Armor).
        expect(healthBefore - (await current()).currentHealth,
            lessThanOrEqualTo(5));
      });
    });

    group('Shadowstep', () {
      Future<dynamic> buff() =>
          combat.statusEffectService.statusEffectRepository
              .getInstance(rogue.id, StatusEffectType.shadowstep);

      test('halves the next attack, then the crit part ends it', () async {
        expect((await cast('rogue-1-shadowstep', targets: const [])).wasCast,
            isTrue);
        expect((await shadow()).lastAttackAt, isNull);
        final hooks = skills.combatHooksFor(rogue, stats(rogue));
        final statuses = combat.statusEffectService;
        expect(await hooks.playerDamageReductionSources(statuses), [0.5]);

        // Rigging isn't a hit: it leaves the crit part alone.
        await cast('rogue-1-tripwire');
        expect((await buff()).magnitude, 0.25);

        // The next damaging cast takes the crit part.
        await cast('rogue-1-precise_strike');
        expect((await buff()).magnitude, 0);
        expect(await hooks.playerDamageReductionSources(statuses), [0.5]);

        // The next hit on the Rogue uses the defensive part; both used.
        await hooks.onPlayerHit(
            combat,
            PlayerHitEvent(
                attacker: dummy,
                character: await current(),
                encounterId: 'enc',
                rawDamage: 10));
        expect(await buff(), isNull);
        expect(await hooks.playerDamageReductionSources(statuses), isEmpty);
      });

      test('the crit bonus reaches the cast', () async {
        await cast('rogue-1-shadowstep', targets: const []);
        final hooks = skills.combatHooksFor(rogue, stats(rogue));
        expect(
            await hooks.takeCastCritBonus(combat.statusEffectService, rogue.id,
                data('rogue-1-precise_strike')),
            0.25);
        expect(
            await hooks.takeCastCritBonus(combat.statusEffectService, rogue.id,
                data('rogue-1-precise_strike')),
            0);
      });
    });
  });
}
