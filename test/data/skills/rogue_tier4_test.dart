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
import 'package:questvale/data/skills/massacre.dart';
import 'package:questvale/data/skills/smoke_bomb.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/data/skills/venom_storm.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';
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

// Rogue Tier 4 and its Masteries (vault: Rogue skill tree, "Tier 4 —
// Shadowmaster", Tier 4 Masteries).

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

  group('Tier 4 data', () {
    test('3 actives and 3 passives at Tier 4', () {
      final tier4 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.rogue)
          .where((s) => s.tier == 4)
          .toList();
      expect(tier4.where((s) => s.type == SkillType.active), hasLength(3));
      expect(tier4.where((s) => s.type == SkillType.passive), hasLength(3));
      for (final s in tier4.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
        expect(s.masteryDescription, isNotNull, reason: s.id);
        expect(s.targetingType, SkillTargetingType.allEnemies, reason: s.id);
      }
    });

    test('kinds and attacks', () {
      expect(data(Massacre.skillId).category, SkillCategory.ambush);
      expect(data(Massacre.skillId).shadowCost.minimum, 40);
      expect(data(SmokeBomb.skillId).category, SkillCategory.trick);
      // Venom Storm deals no damage: no lurk pause.
      expect(data(VenomStorm.skillId).isAttack, isFalse);
    });

    test('appended enum values', () {
      expect(StatModifierType.deepShadows.index, 61);
      expect(StatModifierType.creepingVenom.index, 62);
      expect(StatModifierType.overflow.index, 63);
      expect(StatusEffectType.vanishingAct.index, 28);
      expect(StatusEffectType.vanishingAct.isSelfBuff, isTrue);
      expect(CombatMarkerType.creeping.index, 19);
      expect(CombatMarkerType.rearmed.index, 20);
      expect(CombatMarkerType.neurotoxin.index, 21);
      expect(CombatMarkerType.neurotoxin.clearedByOwnAttack, isTrue);
      expect(RogueTrick.smokeBomb.code, 5);
      expect(RogueTrick.smokeBomb.damageReduction, 0.5);
      expect(RogueTrick.smokeBomb.sprungOnHit, isTrue);
    });

    test('Deep Shadows: +10% per whole hour full, capped', () {
      final now = DateTime(2026, 1, 1, 12);
      double deep(int minutes, double cap) => ShadowService.deepShadows(
          now.subtract(Duration(minutes: minutes)), now,
          cap: cap);
      expect(deep(59, 0.5), 0);
      expect(deep(150, 0.5), closeTo(0.2, 1e-9));
      expect(deep(600, 0.5), 0.5);
      expect(deep(600, 0.3), 0.3);
      expect(ShadowService.deepShadows(null, now, cap: 0.5), 0);
      expect(deep(600, 0), 0);
      // The bonus part grows, not the base.
      expect(
          ShadowService.ambushMultiplier(
              base: 1, bonusAtFull: 4, spent: 100, depth: 0.3),
          closeTo(6.2, 1e-9));
    });

    test('Creeping Venom counts only lurking time', () {
      final t = DateTime(2026, 1, 1, 0);
      const every = Duration(hours: 3);
      var step = RogueCombatHooks.creep(
          lastAt: t,
          carriedMinutes: 0,
          lurkEnd: null,
          now: t.add(const Duration(hours: 7)),
          interval: every);
      expect([step.stacks, step.carriedMinutes], [2, 60]);
      // The lurk held the first 2h.
      step = RogueCombatHooks.creep(
          lastAt: t,
          carriedMinutes: 100,
          lurkEnd: t.add(const Duration(hours: 2)),
          now: t.add(const Duration(hours: 7)),
          interval: every);
      expect([step.stacks, step.carriedMinutes], [2, 40]);
      step = RogueCombatHooks.creep(
          lastAt: t,
          carriedMinutes: 30,
          lurkEnd: t.add(const Duration(hours: 9)),
          now: t.add(const Duration(hours: 7)),
          interval: every);
      expect([step.stacks, step.carriedMinutes], [0, 30]);
    });

    test('Creeping Venom: 4h at Lv1, 3h at Lv5', () {
      PlayerCombatStats at(int level) => PlayerCombatStats(
          playerLevel: 60,
          characterClass: CharacterClass.rogue,
          equipments: const [],
          passiveModifiers: skills
              .getPassiveSkillById('rogue-4-creeping_venom', level: level)
              .statModifiers());
      expect(at(1).statModifierStats.creepingVenom, 4);
      expect(at(5).statModifierStats.creepingVenom, 3);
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

    Future<void> cooldownsOff() =>
        combat.statusEffectService.scheduledTimerRepository
            .deleteSkillCooldownsForCharacter(rogue.id);

    Future<void> expose(Enemy e) => combat.statusEffectService.applyExposed(
        targetId: e.id, encounterId: 'enc', duration: const Duration(hours: 8));

    Future<void> poisonWith(Enemy e, int stacks) =>
        combat.statusEffectService.applyPoison(
            targetId: e.id,
            encounterId: 'enc',
            stacks: stacks,
            tickDamage: 1,
            applicationDuration: const Duration(hours: 6));

    Future<CombatMarker?> marker(Enemy e, CombatMarkerType type) =>
        combat.statusEffectService.getMarker(e.id, type);

    group('Deep Shadows', () {
      test('a bar full for 3h makes the next Ambush 30% bigger', () async {
        final who = owning(['rogue-1-ambush', 'rogue-4-deep_shadows']);
        await setShadow(100,
            fullSince: Clock.now().subtract(const Duration(hours: 3)));
        await cast('rogue-1-ambush', who);
        expect(await lost(a), closeTo(attack() * (1 + 4.0 * 1.3), 1));
        // Spent: the next ambush starts from scratch.
        expect((await shadow()).fullSince, isNull);
      });

      test('without it a full bar is just a full bar', () async {
        final who = owning(['rogue-1-ambush']);
        await setShadow(100,
            fullSince: Clock.now().subtract(const Duration(hours: 3)));
        await cast('rogue-1-ambush', who);
        expect(await lost(a), closeTo(attack() * 5.0, 1));
      });
    });

    group('Massacre', () {
      test('an ambush on every enemy; Exposed ones crit', () async {
        final who = owning([Massacre.skillId]);
        await expose(b);
        expect(
            (await cast(Massacre.skillId, who, targets: const [a, b])).wasCast,
            isTrue);
        expect(await lost(a), closeTo(attack() * 3.0, 1));
        expect(await lost(b),
            closeTo(attack() * 3.0 * BASE_CRIT_DAMAGE_MULTIPLIER, 1));
        expect((await shadow()).value, 0);
      });

      test('Red Harvest: Exposed enemies lose half their Armor', () async {
        const armored = Enemy(
            id: 'arm',
            enemyDataId: 'armored-dummy',
            encounterId: 'enc',
            currentHealth: 1000000,
            position: 2);
        await enemies.insertEnemy(armored);
        await expose(armored);
        final plain = owning([Massacre.skillId]);
        await cast(Massacre.skillId, plain, targets: const [armored]);
        final unpierced = await lost(armored);
        await setHealth(armored, 1000000);
        await setShadow(100);
        await cooldownsOff();
        final who = owning([Massacre.skillId], mastered: {Massacre.skillId});
        await cast(Massacre.skillId, who, targets: const [armored]);
        // 75% mitigation without it, 60% with half the Armor ignored.
        expect(await lost(armored), closeTo(unpierced * 1.6, 2));
      });
    });

    group('Venom Storm', () {
      test('bursts every Dormant Toxin and adds 5 stacks at Lv5', () async {
        final who = owning([VenomStorm.skillId]);
        await combat.statusEffectService.setMarker(
            a.id, CombatMarkerType.dormantToxin,
            stacks: 1, setAt: Clock.now().subtract(const Duration(hours: 3)));
        expect(
            (await cast(VenomStorm.skillId, who, targets: const [a, b]))
                .wasCast,
            isTrue);
        expect(await poison(a), 9);
        expect(await poison(b), 5);
        expect(await marker(a, CombatMarkerType.dormantToxin), isNull);
        expect(await lost(a), 0);
        expect((await shadow()).lastAttackAt, isNull);
      });

      test('Neurotoxin: max Poison weakens the next attack by 50%', () async {
        final who =
            owning([VenomStorm.skillId], mastered: {VenomStorm.skillId});
        await poisonWith(a, 8);
        await cast(VenomStorm.skillId, who, targets: const [a, b]);
        expect((await marker(a, CombatMarkerType.neurotoxin))!.stacks, 50);
        expect(await marker(b, CombatMarkerType.neurotoxin), isNull);
        final sources = await combat.statusEffectService
            .damageReductionSources(attackerId: a.id, defenderId: rogue.id);
        expect(sources, contains(0.5));
      });
    });

    group('Smoke Bomb', () {
      test('rigs every enemy not already rigged, half damage', () async {
        final who = owning([SmokeBomb.skillId, 'rogue-2-mirror']);
        await cast('rogue-2-mirror', who, targets: const [b]);
        expect(
            (await cast(SmokeBomb.skillId, who, targets: const [a, b])).wasCast,
            isTrue);
        expect(await combat.statusEffectService.riggedTrick(a.id),
            RogueTrick.smokeBomb);
        expect(await combat.statusEffectService.riggedTrick(b.id),
            RogueTrick.mirror);
        expect(
            await combat.statusEffectService
                .damageReductionSources(attackerId: a.id, defenderId: rogue.id),
            [0.5]);
        await setShadow(50);
        await hitBy(who, a);
        expect((await shadow()).value, 75);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
      });

      test('Vanishing Act: no hit pauses the refill for 2h', () async {
        final who = owning([SmokeBomb.skillId, 'rogue-1-precise_strike'],
            mastered: {SmokeBomb.skillId});
        await cast(SmokeBomb.skillId, who, targets: const [a, b]);
        await cast('rogue-1-precise_strike', who, targets: const [a]);
        expect((await shadow()).lastAttackAt, isNull);
      });
    });

    group('Overflow', () {
      test('a trick sprung at a full bar re-arms once', () async {
        final who = owning([Tripwire.skillId, 'rogue-4-overflow']);
        await cast(Tripwire.skillId, who);
        await setShadow(100);
        await hitBy(who, a);
        expect(await lost(a), greaterThan(0));
        expect(await combat.statusEffectService.riggedTrick(a.id),
            RogueTrick.tripwire);
        expect(await marker(a, CombatMarkerType.rearmed), isNotNull);
        // The re-armed trick springs for good.
        await hitBy(who, a);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
        expect(await marker(a, CombatMarkerType.rearmed), isNull);
      });

      test('below full it springs as usual', () async {
        final who = owning([Tripwire.skillId, 'rogue-4-overflow']);
        await cast(Tripwire.skillId, who);
        await setShadow(90);
        await hitBy(who, a);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
        expect((await shadow()).value, 100);
      });

      test('a Mirror re-arms too', () async {
        final who = owning(['rogue-2-mirror', 'rogue-4-overflow']);
        await cast('rogue-2-mirror', who);
        await setShadow(100);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(b), 10);
        expect(await combat.statusEffectService.riggedTrick(a.id),
            RogueTrick.mirror);
      });

      test('no re-arm without the passive', () async {
        final who = owning([Tripwire.skillId]);
        await cast(Tripwire.skillId, who);
        await setShadow(100);
        await hitBy(who, a);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
      });
    });

    group('Creeping Venom', () {
      test('grows Poison while lurking, every 3h at Lv5', () async {
        final who = owning(['rogue-4-creeping_venom']);
        await poisonWith(a, 2);
        await combat.statusEffectService.setMarker(
            a.id, CombatMarkerType.creeping,
            setAt: Clock.now().subtract(const Duration(hours: 7)));
        await setShadow(50);
        await hooksFor(who).catchUp(combat, 'enc');
        expect(await poison(a), 4);
        expect((await marker(a, CombatMarkerType.creeping))!.stacks,
            closeTo(61, 1));
        // b has no Poison: nothing creeps.
        expect(await poison(b), 0);
      });

      test('nothing grows while the lurk holds the refill', () async {
        final who = owning(['rogue-4-creeping_venom']);
        await poisonWith(a, 2);
        await combat.statusEffectService.setMarker(
            a.id, CombatMarkerType.creeping,
            setAt: Clock.now().subtract(const Duration(hours: 7)));
        await setShadow(50,
            lastAttackAt: Clock.now().subtract(const Duration(minutes: 30)));
        await hooksFor(who).catchUp(combat, 'enc');
        expect(await poison(a), 2);
      });

      test('stops at the Poison cap', () async {
        final who = owning(['rogue-4-creeping_venom']);
        await poisonWith(a, 9);
        await combat.statusEffectService.setMarker(
            a.id, CombatMarkerType.creeping,
            setAt: Clock.now().subtract(const Duration(hours: 12)));
        await hooksFor(who).catchUp(combat, 'enc');
        expect(await poison(a), 10);
      });

      test('the Rogue\'s own Poison starts the clock', () async {
        final who = owning(['rogue-1-envenom', 'rogue-4-creeping_venom']);
        await cast('rogue-1-envenom', who);
        expect(await marker(a, CombatMarkerType.creeping), isNotNull);
      });
    });
  });
}
