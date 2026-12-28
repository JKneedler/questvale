import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/data/skills/death_mark.dart';
import 'package:questvale/data/skills/plague.dart';
import 'package:questvale/data/skills/puppet_master.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Rogue Tier 5 and its Masteries (vault: Rogue skill tree, "Tier 5 —
// Phantom", Tier 5 Masteries).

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
  late QuestZone grounds;
  setUpAll(() async {
    gameData = await GameData.load();
    skills = SkillService(gameData: gameData);
    grounds = gameData.zoneById('training-grounds')!;
  });

  SkillData data(String id) => gameData.getSkillDataById(id);

  group('Tier 5 data', () {
    test('3 actives and 3 passives at Tier 5', () {
      final tier5 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.rogue)
          .where((s) => s.tier == 5)
          .toList();
      expect(tier5.where((s) => s.type == SkillType.active), hasLength(3));
      expect(tier5.where((s) => s.type == SkillType.passive), hasLength(3));
      for (final s in tier5.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
        expect(s.masteryDescription, isNotNull, reason: s.id);
      }
    });

    test('kinds, prices and attacks', () {
      expect(data(DeathMark.skillId).category, SkillCategory.ambush);
      expect(data(DeathMark.skillId).shadowCost.minimum, 100);
      expect(data(Plague.skillId).targetingType, SkillTargetingType.allEnemies);
      expect(data(Plague.skillId).isAttack, isFalse);
      expect(data(PuppetMaster.skillId).category, SkillCategory.selfBuff);
      expect(data(PuppetMaster.skillId).isAttack, isFalse);
    });

    test('appended enum values', () {
      expect(StatModifierType.executioner.index, 64);
      expect(StatModifierType.poisonStackCapBonus.index, 65);
      expect(StatModifierType.masterOfTricks.index, 66);
      expect(StatusEffectType.puppetMaster.index, 29);
      expect(StatusEffectType.puppetMaster.isSelfBuff, isTrue);
      expect(CombatMarkerType.deathMark.index, 22);
      expect(CombatMarkerType.plague.index, 23);
      expect(CombatMarkerType.plagued.index, 24);
    });

    test('Black Death bursts every tick left', () {
      expect(
          Plague.burst(
              stacks: 4,
              tickDamage: 10,
              remaining: const Duration(hours: 2),
              share: 0.5),
          80);
      expect(
          Plague.burst(
              stacks: 4,
              tickDamage: 10,
              remaining: const Duration(minutes: 45),
              share: 1),
          80);
      expect(
          Plague.burst(
              stacks: 4, tickDamage: 10, remaining: Duration.zero, share: 1),
          0);
    });

    test('Pandemic: Poison stacks to 13 at Lv1, 15 at Lv5', () {
      PlayerCombatStats at(int level) => PlayerCombatStats(
          playerLevel: 80,
          characterClass: CharacterClass.rogue,
          equipments: const [],
          passiveModifiers: skills
              .getPassiveSkillById('rogue-5-pandemic', level: level)
              .statModifiers());
      expect(at(1).poisonStackCap, 13);
      expect(at(5).poisonStackCap, 15);
    });

    test('a single-target trick can be aimed at you with Master of Tricks', () {
      CombatState aiming(String id, {bool canRigSelf = true}) => CombatState(
          enemies: const [],
          status: CombatStatus.targetingSkill,
          targetingSkill: skills.getSkillById(id, level: 1),
          canRigSelf: canRigSelf);
      expect(aiming(Tripwire.skillId).canAimAtSelf, isTrue);
      expect(aiming('rogue-2-mirror').canAimAtSelf, isTrue);
      expect(aiming(Tripwire.skillId, canRigSelf: false).canAimAtSelf, isFalse);
      expect(aiming('rogue-1-ambush').canAimAtSelf, isFalse);
      // Smoke Bomb hits every enemy.
      expect(aiming('rogue-4-smoke_bomb').canAimAtSelf, isFalse);
    });
  });

  group('in a fight', () {
    late Database db;
    late CharacterRepository characters;
    late EnemyRepository enemies;
    late CombatService combat;
    late Character rogue;
    const a = Enemy(
        id: 'a',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 0);
    const b = Enemy(
        id: 'b',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 1);
    const jab = EnemyAttackData(
        name: 'Jab',
        damage: 10,
        damageType: DamageType.physical,
        cooldown: 1,
        weight: 1);

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characters = CharacterRepository(db: db);
      enemies = EnemyRepository(db: db);
      combat = CombatService(db: db, questZone: grounds, random: _NoRolls());
      rogue = await CharacterCreationService(db: db)
          .create(name: 'Vex', characterClass: CharacterClass.rogue);
      rogue =
          await characters.updateCharacter(rogue.copyWith(actionPoints: 30));
      await enemies.insertEnemy(a);
      await enemies.insertEnemy(b);
    });

    tearDown(() => db.close());

    // The Rogue owning [ids] at Lv5; [mastered] ones Mastered.
    Character owning(List<String> ids, {Set<String> mastered = const {}}) =>
        rogue.copyWith(skills: [
          for (final id in {...ids, 'rogue-1-quick_strike'})
            CharacterSkill(
                id: id,
                characterId: rogue.id,
                skillId: id,
                level: 5,
                masteryAp:
                    mastered.contains(id) ? SkillMastery.thresholdAp : 0),
        ]);

    PlayerCombatStats stats(Character who) => PlayerCombatStats(
        playerLevel: who.level,
        characterClass: who.characterClass,
        equipments: who.equippedEquipmentList,
        passiveModifiers: skills.passiveModifiersFor(who));

    ClassCombatHooks hooksFor(Character who) =>
        skills.combatHooksFor(who, stats(who));

    Future<Character> current(Character who) async =>
        (await characters.getCharacterById(rogue.id))
            .copyWith(skills: who.skills);

    Future<SkillCastResult> cast(String id, Character who,
        {List<Enemy> targets = const [a], CombatService? using}) async {
      final now = await current(who);
      final engine = using ?? combat;
      final owned = now.skills.firstWhere((s) => s.skillId == id,
          orElse: () => CharacterSkill(
              id: id, characterId: rogue.id, skillId: id, level: 5));
      return engine.castSkill(
          skill: skills.ownedSkill(owned),
          character: now,
          playerCombatStats: stats(now),
          targets: [for (final t in targets) await enemies.getEnemyById(t.id)],
          encounterId: 'enc',
          hooks: hooksFor(now));
    }

    Future<int> lost(Enemy e) async =>
        e.currentHealth - (await enemies.getEnemyById(e.id)).currentHealth;

    Future<void> setHealth(Enemy e, int health) async => enemies.updateEnemy(
        (await enemies.getEnemyById(e.id)).copyWith(currentHealth: health));

    Future<RogueShadow> shadow() => characters.getRogueShadow(rogue.id);

    Future<void> setShadow(double value,
            {DateTime? lastAttackAt, DateTime? fullSince}) =>
        characters.updateRogueShadow(RogueShadow(
            characterId: rogue.id,
            shadow: value,
            asOf: Clock.now(),
            lastAttackAt: lastAttackAt,
            fullSince: fullSince));

    Future<int> poison(Enemy e) =>
        combat.statusEffectService.poisonStacks(e.id);

    double attack() => stats(rogue).attackPowerFor(SkillDamageType.physical);

    Future<EnemyAttackOutcome> attackBy(Character who, Enemy attacker) async =>
        hooksFor(await current(who)).decideAttack(combat,
            attacker: await enemies.getEnemyById(attacker.id),
            attack: jab,
            enemies: [
              for (final e in [a, b]) await enemies.getEnemyById(e.id)
            ],
            encounterId: 'enc');

    Future<PlayerHitOutcome> hitBy(Character who, Enemy attacker) async {
      final now = await current(who);
      return hooksFor(now).onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: await enemies.getEnemyById(attacker.id),
              character: now,
              encounterId: 'enc',
              rawDamage: 10,
              damageTaken: 5));
    }

    Future<CombatMarker?> marker(String ownerId, CombatMarkerType type) =>
        combat.statusEffectService.getMarker(ownerId, type);

    Future<bool> exposed(Enemy e) async =>
        await combat.statusEffectService.statusEffectRepository
            .getInstance(e.id, StatusEffectType.exposed) !=
        null;

    group('Death Mark', () {
      test('needs a full bar', () async {
        final who = owning([DeathMark.skillId]);
        await setShadow(90);
        expect(await cast(DeathMark.skillId, who), SkillCastResult.noShadow);
      });

      test('900% at Lv5 from a full bar', () async {
        final who = owning([DeathMark.skillId]);
        expect((await cast(DeathMark.skillId, who)).wasCast, isTrue);
        expect(await lost(a), closeTo(attack() * 9.0, 1));
        expect((await shadow()).value, 0);
      });

      test('a target left below 20% dies', () async {
        final who = owning([DeathMark.skillId]);
        await setHealth(a, 199000);
        await cast(DeathMark.skillId, who);
        expect((await enemies.getEnemyById(a.id)).currentHealth, 0);
      });

      test('an ordinary ambush doesn\'t execute', () async {
        final who = owning(['rogue-1-ambush']);
        await setHealth(a, 199000);
        await cast('rogue-1-ambush', who);
        expect(
            (await enemies.getEnemyById(a.id)).currentHealth, greaterThan(0));
      });

      test('Marked for Death: the mark jumps, the next ambush hits as one',
          () async {
        final who = owning([DeathMark.skillId, 'rogue-1-ambush'],
            mastered: {DeathMark.skillId});
        await setHealth(a, 1);
        await cast(DeathMark.skillId, who);
        final mark = await marker(b.id, CombatMarkerType.deathMark);
        expect(mark!.stacks, 12);
        await setShadow(40);
        await cast('rogue-1-ambush', who, targets: const [b]);
        expect(await lost(b), closeTo(attack() * 9.0, 1));
        expect(await marker(b.id, CombatMarkerType.deathMark), isNull);
      });

      test('an expired mark does nothing', () async {
        final who = owning([DeathMark.skillId, 'rogue-1-ambush'],
            mastered: {DeathMark.skillId});
        await combat.statusEffectService.setMarker(
            b.id, CombatMarkerType.deathMark,
            stacks: 12, setAt: Clock.now().subtract(const Duration(hours: 13)));
        await setShadow(40);
        await cast('rogue-1-ambush', who, targets: const [b]);
        expect(await lost(b), closeTo(attack() * (1 + 4.0 * 0.4), 1));
      });
    });

    group('Executioner', () {
      test('an ambush that leaves an enemy below 15% kills it', () async {
        final who = owning(['rogue-1-ambush', 'rogue-5-executioner']);
        await setHealth(a, 149000);
        await cast('rogue-1-ambush', who);
        expect((await enemies.getEnemyById(a.id)).currentHealth, 0);
      });

      test('an ordinary hit doesn\'t', () async {
        final who = owning(['rogue-1-precise_strike', 'rogue-5-executioner']);
        await setHealth(a, 149000);
        await cast('rogue-1-precise_strike', who);
        expect(
            (await enemies.getEnemyById(a.id)).currentHealth, greaterThan(0));
      });
    });

    group('Plague', () {
      test('every enemy to max Poison, and a 24h quest plague', () async {
        final who = owning([Plague.skillId]);
        expect((await cast(Plague.skillId, who, targets: const [a, b])).wasCast,
            isTrue);
        expect(await poison(a), 10);
        expect(await poison(b), 10);
        expect((await marker(rogue.id, CombatMarkerType.plague))!.stacks, 24);
        expect((await shadow()).lastAttackAt, isNull);
      });

      test('Pandemic raises the max to 15', () async {
        final who = owning([Plague.skillId, 'rogue-5-pandemic']);
        await cast(Plague.skillId, who, targets: const [a, b]);
        expect(await poison(a), 15);
      });

      test('a later fight enters at max Poison, once', () async {
        final who = owning([Plague.skillId]);
        await cast(Plague.skillId, who, targets: const [a, b]);
        const c = Enemy(
            id: 'c',
            enemyDataId: 'dummy',
            encounterId: 'enc2',
            currentHealth: 1000000,
            position: 0);
        await enemies.insertEnemy(c);
        await hooksFor(who).catchUp(combat, 'enc2');
        expect(await poison(c), 10);
        await combat.statusEffectService
            .removeEffect(c.id, StatusEffectType.poison);
        await hooksFor(who).catchUp(combat, 'enc2');
        expect(await poison(c), 0);
      });

      test('another quest\'s plague does nothing', () async {
        final who = owning([Plague.skillId]);
        await combat.statusEffectService.setMarker(
            rogue.id, CombatMarkerType.plague,
            stacks: 24, setAt: Clock.now(), refId: 'other-quest');
        await hooksFor(who).catchUp(combat, 'enc');
        expect(await poison(a), 0);
      });

      test('Black Death: a Poisoned death bursts on the others', () async {
        final who = owning([Plague.skillId], mastered: {Plague.skillId});
        await cast(Plague.skillId, who, targets: const [a, b]);
        final tick = (await combat.statusEffectService.statusEffectRepository
                .getInstance(a.id, StatusEffectType.poison))!
            .magnitude;
        await setHealth(a, 1);
        await cast('rogue-1-quick_strike', who);
        expect((await enemies.getEnemyById(a.id)).currentHealth, 0);
        // 10 stacks × 12 ticks left × 50%.
        expect(await lost(b), closeTo(10 * tick * 12 * 0.5, 1));
      });

      test('no burst without the Mastery', () async {
        final who = owning([Plague.skillId]);
        await cast(Plague.skillId, who, targets: const [a, b]);
        await setHealth(a, 1);
        await cast('rogue-1-quick_strike', who);
        expect(await lost(b), 0);
      });
    });

    group('Puppet Master', () {
      test('every attack goes at another enemy, no Shadow', () async {
        final who = owning([PuppetMaster.skillId]);
        expect(
            (await cast(PuppetMaster.skillId, who, targets: const [])).wasCast,
            isTrue);
        await setShadow(50);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(b), 10);
        expect((await shadow()).value, 50);
        expect(await exposed(b), isFalse);
      });

      test('a lone enemy hits itself at 50%', () async {
        final who = owning([PuppetMaster.skillId]);
        await cast(PuppetMaster.skillId, who, targets: const []);
        await setHealth(b, 0);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(a), 5);
      });

      test('Strings Attached: the enemy hit is Exposed', () async {
        final who =
            owning([PuppetMaster.skillId], mastered: {PuppetMaster.skillId});
        await cast(PuppetMaster.skillId, who, targets: const []);
        await attackBy(who, a);
        expect(await exposed(b), isTrue);
      });
    });

    group('Master of Tricks', () {
      test('a trick aimed at yourself rigs you', () async {
        final who = owning([Tripwire.skillId, 'rogue-5-master_of_tricks']);
        expect((await cast(Tripwire.skillId, who, targets: const [])).wasCast,
            isTrue);
        expect(await combat.statusEffectService.riggedTrick(rogue.id),
            RogueTrick.tripwire);
        // Whichever enemy attacks first: its attack is halved.
        expect(
            await hooksFor(await current(who))
                .playerDamageReductionSources(combat.statusEffectService),
            [0.5]);
        await setShadow(50);
        await hitBy(who, b);
        expect(await lost(b), greaterThan(0));
        expect(await combat.statusEffectService.riggedTrick(rogue.id), isNull);
        expect((await shadow()).value, 75);
      });

      test('not without the passive', () async {
        final who = owning([Tripwire.skillId]);
        await cast(Tripwire.skillId, who, targets: const []);
        expect(await combat.statusEffectService.riggedTrick(rogue.id), isNull);
      });

      test('a Mirror on you turns the first attack', () async {
        final who = owning(['rogue-2-mirror', 'rogue-5-master_of_tricks']);
        await cast('rogue-2-mirror', who, targets: const []);
        await setShadow(50);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(b), 10);
        expect((await shadow()).value, 75);
        expect(await combat.statusEffectService.riggedTrick(rogue.id), isNull);
      });
    });
  });
}
