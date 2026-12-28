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
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/skills/assassinate.dart';
import 'package:questvale/data/skills/dormant_toxin.dart';
import 'package:questvale/data/skills/envenom.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Rogue Tier 2 and the Tier 1 and 2 Masteries (vault: Rogue skill tree,
// "Tier 2 — Prowler", Tier 1 and 2 Masteries).

// Never crits, never blocks.
class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

// Always crits.
class _AllCrits implements Random {
  @override
  double nextDouble() => 0.0;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => true;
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

  group('Tier 2 data', () {
    test('6 actives and 2 passives at Tier 2', () {
      final tier2 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.rogue)
          .where((s) => s.tier == 2)
          .toList();
      expect(tier2.where((s) => s.type == SkillType.active), hasLength(6));
      expect(tier2.where((s) => s.type == SkillType.passive), hasLength(2));
    });

    test('kinds, prices and attacks', () {
      expect(data('rogue-2-assassinate').category, SkillCategory.ambush);
      expect(data('rogue-2-assassinate').shadowCost.minimum, 40);
      expect(data('rogue-2-vanish').category, SkillCategory.selfBuff);
      expect(data('rogue-2-mirror').category, SkillCategory.trick);
      expect(data('rogue-2-snare').category, SkillCategory.trick);
      expect(data('rogue-2-toxic_cloud').targetingType,
          SkillTargetingType.allEnemies);
      // Dormant Toxin deals no damage, so it doesn't pause the refill.
      expect(data('rogue-2-dormant_toxin').isAttack, isFalse);
      expect(data('rogue-2-toxic_cloud').isAttack, isTrue);
    });

    test('every Tier 1 and 2 active has its Mastery written', () {
      final actives = gameData.skills.where((s) =>
          s.characterClass == CharacterClass.rogue &&
          s.tier <= 2 &&
          s.type == SkillType.active);
      expect(actives, hasLength(12));
      for (final s in actives) {
        expect(s.masteryName, isNotNull, reason: s.id);
        expect(s.masteryDescription, isNotNull, reason: s.id);
      }
    });

    test('appended enum values', () {
      expect(StatusEffectType.vanish.index, 26);
      expect(StatusEffectType.miasma.index, 27);
      expect(StatusEffectType.vanish.isSelfBuff, isTrue);
      expect(CombatMarkerType.turncoat.index, 15);
      expect(CombatMarkerType.deadfall.index, 16);
      expect(CombatMarkerType.turncoat.clearedByOwnAttack, isTrue);
      expect(StatModifierType.opportunistDamage.index, 55);
      expect(StatModifierType.poisonDurationBonus.index, 56);
      expect(StatModifierType.poisonWeakeningPerStack.index, 57);
      expect(RogueTrick.mirror.code, 2);
      expect(RogueTrick.snare.code, 3);
      expect(RogueTrick.snare.damageReduction, 0.25);
    });

    test('Assassinate: tenths missing and the execute multiplier', () {
      expect(Assassinate.tenthsMissing(100, 100), 0);
      expect(Assassinate.tenthsMissing(81, 100), 1);
      expect(Assassinate.tenthsMissing(20, 100), 8);
      expect(Assassinate.tenthsMissing(0, 100), 10);
      final lv5 =
          skills.getSkillById(Assassinate.skillId, level: 5) as Assassinate;
      expect(lv5.perTenthMissing, closeTo(0.15, 1e-9));
      // 100% + 300% at a full bar, then ×(1 + 0.15 × 8).
      expect(lv5.multiplierFor(100, 8), closeTo(4.0 * 2.2, 1e-9));
    });

    test('Dormant Toxin ripens +1 per hour up to 8', () {
      final at = DateTime(2026, 1, 1, 12);
      final dose = CombatMarker(
          ownerId: 'e',
          markerType: CombatMarkerType.dormantToxin,
          stacks: 1,
          setAt: at);
      expect(DormantToxin.ripened(dose, at), 1);
      expect(
          DormantToxin.ripened(dose, at.add(const Duration(minutes: 59))), 1);
      expect(DormantToxin.ripened(dose, at.add(const Duration(hours: 3))), 4);
      expect(DormantToxin.ripened(dose, at.add(const Duration(hours: 30))), 8);
      expect(
          DormantToxin.isRipe(dose, at.add(const Duration(hours: 3))), isFalse);
      expect(
          DormantToxin.isRipe(dose, at.add(const Duration(hours: 4))), isTrue);
    });

    test('Venomcraft: +1% weakening per stack, +4h Poison at Lv5', () {
      final venomcraft = PlayerCombatStats(
          playerLevel: 20,
          characterClass: CharacterClass.rogue,
          equipments: const [],
          passiveModifiers: skills
              .getPassiveSkillById('rogue-2-venomcraft', level: 5)
              .statModifiers());
      expect(venomcraft.venomPotency, closeTo(0.5, 1e-9));
      expect(venomcraft.poisonDurationBonus, const Duration(hours: 4));
      expect(Envenom.contagionStacks(4, 0.5), 2);
      expect(Envenom.contagionStacks(1, 0.5), 1);
    });
  });

  test('v33 adds setAt and refId to markers, and is safe to run twice',
      () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await db.execute('CREATE TABLE ${CombatMarker.tableName} ('
        'ownerId VARCHAR NOT NULL, markerType INTEGER NOT NULL, '
        'stacks INTEGER NOT NULL DEFAULT 1, '
        'PRIMARY KEY (ownerId, markerType))');
    await db.insert(
        CombatMarker.tableName, {'ownerId': 'e', 'markerType': 0, 'stacks': 2});
    await QuestvaleDB.migrateMarkerTimes(db);
    await QuestvaleDB.migrateMarkerTimes(db);
    final row = (await db.query(CombatMarker.tableName)).single;
    final marker = CombatMarker.fromMap(row);
    expect(marker.stacks, 2);
    expect(marker.setAt, isNull);
    expect(marker.refId, isNull);
    await db.close();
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

    Future<void> setShadow(double value, {DateTime? lastAttackAt}) =>
        characters.updateRogueShadow(RogueShadow(
            characterId: rogue.id,
            shadow: value,
            asOf: Clock.now(),
            lastAttackAt: lastAttackAt));

    Future<int> poison(Enemy e) =>
        combat.statusEffectService.poisonStacks(e.id);

    Future<bool> exposed(Enemy e) async =>
        await combat.statusEffectService.statusEffectRepository
            .getInstance(e.id, StatusEffectType.exposed) !=
        null;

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

    group('Tier 2 skills', () {
      test('Assassinate executes: ×(1 + 15% per tenth missing)', () async {
        final who = owning([Assassinate.skillId]);
        await setHealth(a, 200000);
        expect((await cast(Assassinate.skillId, who)).wasCast, isTrue);
        expect(await lost(a.copyWith(currentHealth: 200000)),
            (attack() * 4.0 * 2.2).round());
        expect((await shadow()).value, 0);
      });

      test('Panic: an Assassinate kill Exposes every other enemy', () async {
        final who =
            owning([Assassinate.skillId], mastered: {Assassinate.skillId});
        await setHealth(a, 1);
        await cast(Assassinate.skillId, who);
        expect(await exposed(b), isTrue);
      });

      test('Vanish ends the lurk and softens the next attack', () async {
        final who = owning(['rogue-2-vanish']);
        await setShadow(50, lastAttackAt: Clock.now());
        expect((await cast('rogue-2-vanish', who, targets: const [])).wasCast,
            isTrue);
        final bar = await shadow();
        expect(bar.lastAttackAt, isNull);
        final hooks = hooksFor(await current(who));
        final sources = await hooks
            .playerDamageReductionSources(combat.statusEffectService);
        expect(sources.single, closeTo(0.4, 1e-9));
        expect(await attackBy(who, a), EnemyAttackOutcome.hit);
        await hitBy(who, a);
        expect(
            await hooks
                .playerDamageReductionSources(combat.statusEffectService),
            isEmpty);
      });

      test('Smoke and Mirrors: the next attack misses, attacker Exposed',
          () async {
        final who = owning(['rogue-2-vanish'], mastered: {'rogue-2-vanish'});
        await cast('rogue-2-vanish', who, targets: const []);
        final hooks = hooksFor(await current(who));
        expect(
            await hooks
                .playerDamageReductionSources(combat.statusEffectService),
            isEmpty);
        expect(await attackBy(who, a), EnemyAttackOutcome.missed);
        expect(await exposed(a), isTrue);
        // Once only.
        expect(await attackBy(who, a), EnemyAttackOutcome.hit);
      });

      test('Dormant Toxin ripens and bursts on the next hit', () async {
        final who = owning(['rogue-2-dormant_toxin']);
        expect((await cast('rogue-2-dormant_toxin', who)).wasCast, isTrue);
        expect((await shadow()).lastAttackAt, isNull);
        expect(await lost(a), 0);
        // Planted 5h ago: 6 stacks.
        await combat.statusEffectService.setMarker(
            a.id, CombatMarkerType.dormantToxin,
            stacks: 1, setAt: Clock.now().subtract(const Duration(hours: 5)));
        await cast('rogue-1-quick_strike', who);
        expect(await poison(a), 6);
        expect(
            await combat.statusEffectService
                .hasMarker(a.id, CombatMarkerType.dormantToxin),
            isFalse);
        expect(
            await combat.statusEffectService.statusEffectRepository
                .getInstance(a.id, StatusEffectType.weaknessPoison),
            isNull);
      });

      test('Ripe Venom: a dose ripened 4h+ also adds Poison Weakness',
          () async {
        final who = owning(['rogue-2-dormant_toxin'],
            mastered: {'rogue-2-dormant_toxin'});
        await combat.statusEffectService.setMarker(
            a.id, CombatMarkerType.dormantToxin,
            stacks: 1, setAt: Clock.now().subtract(const Duration(hours: 4)));
        await cast('rogue-1-quick_strike', who);
        final weakness = await combat.statusEffectService.statusEffectRepository
            .getInstance(a.id, StatusEffectType.weaknessPoison);
        expect(weakness!.magnitude, closeTo(0.2, 1e-9));
      });

      test('Toxic Cloud: Poison damage and 2 stacks on every enemy', () async {
        final who = owning(['rogue-2-toxic_cloud']);
        expect(
            (await cast('rogue-2-toxic_cloud', who, targets: const [a, b]))
                .wasCast,
            isTrue);
        final hit =
            (0.8 * stats(rogue).attackPowerFor(SkillDamageType.poison)).round();
        expect(await lost(a), hit);
        expect(await lost(b), hit);
        expect(await poison(a), 2);
        expect(await poison(b), 2);
      });

      test('Miasma: each attack in the cloud Poisons the attacker', () async {
        final who =
            owning(['rogue-2-toxic_cloud'], mastered: {'rogue-2-toxic_cloud'});
        await cast('rogue-2-toxic_cloud', who, targets: const [a, b]);
        expect(await attackBy(who, a), EnemyAttackOutcome.hit);
        expect(await poison(a), 3);
      });

      test('Mirror turns the attack onto the other enemy, +25 Shadow',
          () async {
        final who = owning(['rogue-2-mirror']);
        await cast('rogue-2-mirror', who);
        await setShadow(50);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(b), 10);
        expect(await lost(a), 0);
        expect((await shadow()).value, 75);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
      });

      test('Mirror fizzles with no other enemy alive: no Shadow', () async {
        final who = owning(['rogue-2-mirror']);
        await cast('rogue-2-mirror', who);
        await setHealth(b, 0);
        await setShadow(50);
        expect(await attackBy(who, a), EnemyAttackOutcome.hit);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
        // The hit that lands springs nothing more.
        await hitBy(who, a);
        expect((await shadow()).value, 50);
      });

      test('Turncoat: the hit enemy attacks the Mirrored one at 50%', () async {
        final who = owning(['rogue-2-mirror'], mastered: {'rogue-2-mirror'});
        await cast('rogue-2-mirror', who);
        await attackBy(who, a);
        final marker = await combat.statusEffectService
            .getMarker(b.id, CombatMarkerType.turncoat);
        expect(marker!.refId, a.id);
        expect(marker.stacks, 50);
        await setShadow(50);
        expect(await attackBy(who, b), EnemyAttackOutcome.redirected);
        expect(await lost(a), 5);
        // Not a sprung trick: no Shadow.
        expect((await shadow()).value, 50);
      });

      test('Snare: 75% attack, Exposed for 8h, +25 Shadow', () async {
        final who = owning(['rogue-2-snare']);
        await cast('rogue-2-snare', who);
        expect(
            await combat.statusEffectService
                .damageReductionSources(attackerId: a.id, defenderId: rogue.id),
            [0.25]);
        await setShadow(50);
        await hitBy(who, a);
        expect(await exposed(a), isTrue);
        expect((await shadow()).value, 75);
        expect(
            await combat.statusEffectService
                .hasMarker(a.id, CombatMarkerType.deadfall),
            isFalse);
      });

      test('Deadfall: Snared low, the next ambush costs only 40', () async {
        final who = owning(['rogue-2-snare', 'rogue-1-ambush'],
            mastered: {'rogue-2-snare'});
        await cast('rogue-2-snare', who);
        await setHealth(a, 200000);
        await hitBy(who, a);
        expect(
            await combat.statusEffectService
                .hasMarker(a.id, CombatMarkerType.deadfall),
            isTrue);
        await setShadow(100);
        await cast('rogue-1-ambush', who);
        // Hit as a full bar (100% + 400%), a crit on the Snared (Exposed)
        // target, but only 40 spent.
        expect(await lost(a.copyWith(currentHealth: 200000)),
            closeTo(attack() * 5.0 * BASE_CRIT_DAMAGE_MULTIPLIER, 1));
        expect((await shadow()).value, 60);
        expect(
            await combat.statusEffectService
                .hasMarker(a.id, CombatMarkerType.deadfall),
            isFalse);
      });

      test('Opportunist: +25% on a target carrying a Rogue effect', () async {
        final who = owning(['rogue-2-opportunist']);
        await cast('rogue-1-quick_strike', who);
        expect(await lost(a), attack().round());
        await combat.statusEffectService.rig(a.id, RogueTrick.tripwire);
        await setHealth(a, 1000000);
        await cast('rogue-1-quick_strike', who);
        expect(
            await lost(a),
            stats(who).attackPowerWith(DamageType.physical,
                extraLines: [0.25]).round());
      });

      test('a real reconcile turns a Mirrored attack', () async {
        final sparring =
            grounds.enemies.firstWhere((e) => e.id == 'sparring-dummy');
        const s1 = Enemy(
            id: 's1',
            enemyDataId: 'sparring-dummy',
            encounterId: 'enc2',
            currentHealth: 1000000,
            position: 0);
        const s2 = Enemy(
            id: 's2',
            enemyDataId: 'sparring-dummy',
            encounterId: 'enc2',
            currentHealth: 1000000,
            position: 1);
        await enemies.insertEnemy(s1);
        await enemies.insertEnemy(s2);
        final who = owning(['rogue-2-mirror']);
        await combat.statusEffectService.rig(s1.id, RogueTrick.mirror);
        final engine = EnemyAttackSchedulingService(db: db);
        final encounter = Encounter(
            id: 'enc2',
            encounterType: EncounterType.genericCombat,
            questId: 'q',
            createdAt: Clock.now(),
            enemies: [s1, s2]);
        await engine.scheduleNextMove(
            enemy: s1, enemyData: sparring, encounter: encounter);
        await engine.scheduleNextMove(
            enemy: s2,
            enemyData: sparring,
            encounter: encounter,
            from: Clock.now().add(const Duration(hours: 5)));
        await engine.forceAttackNow(s1.id);
        final now = await current(who);
        await engine.reconcile(
            encounter: encounter,
            character: now,
            playerCombatStats: stats(now),
            enemyDataFor: (e) => sparring,
            hooks: hooksFor(now));
        expect((await current(who)).currentHealth, now.currentHealth);
        expect(await lost(s2), sparring.attacks.first.damage);
      });
    });

    group('Tier 1 Masteries', () {
      test('Lingering Strike adds a stack only to a Poisoned target', () async {
        final who = owning([], mastered: {'rogue-1-quick_strike'});
        await cast('rogue-1-quick_strike', who);
        expect(await poison(a), 0);
        await combat.statusEffectService.applyPoison(
            targetId: a.id,
            encounterId: 'enc',
            tickDamage: 1,
            applicationDuration: const Duration(hours: 6),
            stacks: 2);
        await cast('rogue-1-quick_strike', who);
        expect(await poison(a), 3);
      });

      test('Flurry strikes again at 50% on a crit', () async {
        final crits =
            CombatService(db: db, questZone: grounds, random: _AllCrits());
        final who = owning(['rogue-1-precise_strike'],
            mastered: {'rogue-1-precise_strike'});
        await cast('rogue-1-precise_strike', who, using: crits);
        final crit = BASE_CRIT_DAMAGE_MULTIPLIER;
        expect(await lost(a),
            closeTo(attack() * 3.0 * crit + attack() * 1.5 * crit, 2));
      });

      test('Vanishing Strike: an Ambush kill refunds 30% of the Shadow',
          () async {
        final who = owning(['rogue-1-ambush'], mastered: {'rogue-1-ambush'});
        await setHealth(a, 1);
        await cast('rogue-1-ambush', who);
        expect((await shadow()).value, 30);
      });

      test('Contagion: half of Envenom\'s stacks on a second enemy', () async {
        final who = owning(['rogue-1-envenom'], mastered: {'rogue-1-envenom'});
        await cast('rogue-1-envenom', who);
        expect(await poison(a), 4);
        expect(await poison(b), 2);
      });

      test('Caltrops: a sprung Tripwire also Poisons for 3', () async {
        final who =
            owning(['rogue-1-tripwire'], mastered: {'rogue-1-tripwire'});
        await cast('rogue-1-tripwire', who);
        await hitBy(who, a);
        expect(await poison(a), 3);
      });

      test('Fade: Shadowstep softening a hit gives 20 Shadow', () async {
        final who =
            owning(['rogue-1-shadowstep'], mastered: {'rogue-1-shadowstep'});
        await cast('rogue-1-shadowstep', who, targets: const []);
        await setShadow(50);
        await hitBy(who, a);
        expect((await shadow()).value, 70);
      });
    });
  });
}
