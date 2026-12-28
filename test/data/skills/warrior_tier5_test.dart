import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/deathblow.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Warrior Tier 5 and its Masteries (vault: Warrior skill tree, "Tier 5 —
// Warmaster", "Tier 5 Masteries").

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

  group('data', () {
    test('Tier 5: 3 actives and 3 passives, every active Mastered', () {
      final tier5 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.warrior)
          .where((s) => s.tier == 5)
          .toList();
      expect(tier5.where((s) => s.type == SkillType.active), hasLength(3));
      expect(tier5.where((s) => s.type == SkillType.passive), hasLength(3));
      for (final s in tier5.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
      }
      expect(data('warrior-5-deathblow').gate, SkillGate.belowHalfHealth);
      expect(data('warrior-5-deathblow').rageCost.spendAll, isTrue);
      expect(data('warrior-5-deathblow').rageCost.minimum, 80);
      expect(data('warrior-5-unbreakable').rageCost.amount, 60);
      expect(data('warrior-5-call_to_arms').rageCost.amount, 30);
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.unbreakable.index, 23);
      expect(StatusEffectType.rallyingBanner.index, 24);
      expect(CombatMarkerType.undyingSpent.index, 12);
      expect(CombatMarkerType.payback.index, 13);
      expect(CombatMarkerType.rallied.index, 14);
      expect(StatModifierType.shieldCapBonus.index, 50);
      expect(StatModifierType.undyingRage.index, 51);
      expect(StatModifierType.masterOfTheField.index, 52);
    });
  });

  group('pure rules', () {
    test('retaliation share: Unbreakable sends the whole hit', () {
      expect(WarriorCombatHooks.retaliationShare(retaliate: 0.6), 0.6);
      expect(WarriorCombatHooks.retaliationShare(unbreakable: true), 1);
      expect(
          WarriorCombatHooks.retaliationShare(
              retaliate: 0.6, unbreakable: true),
          1);
    });

    test('Rallied doubles Rage; Openings cap at 2 or 3', () {
      expect(WarriorCombatHooks.hitMultiplier(rallied: true), 2);
      expect(
          WarriorCombatHooks.hitMultiplier(rallied: true, frenzied: true), 4);
      expect(WarriorCombatHooks.openingCap(), 2);
      expect(WarriorCombatHooks.openingCap(ironclad: true), 3);
    });

    test('Deathblow: missing HP and Death\'s Door', () {
      expect(Deathblow.missingHealthLine(25, 100), closeTo(0.75, 1e-9));
      expect(Deathblow.missingHealthLine(100, 100), 0);
      expect(Deathblow.atDeathsDoor(10, 100, 0.1), isTrue);
      expect(Deathblow.atDeathsDoor(11, 100, 0.1), isFalse);
      expect(Deathblow.atDeathsDoor(1, 100, 0), isFalse);
    });
  });

  group('in a fight', () {
    late Database db;
    late CharacterRepository characters;
    late EnemyRepository enemies;
    late ScheduledTimerRepository timers;
    late CombatService combat;
    late Character warrior;
    const a = Enemy(
        id: 'a',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 0);
    const b = Enemy(
        id: 'b',
        enemyDataId: 'armored-dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 1);
    const c = Enemy(
        id: 'c',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 2);

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characters = CharacterRepository(db: db);
      enemies = EnemyRepository(db: db);
      timers = ScheduledTimerRepository(db: db);
      combat = CombatService(db: db, questZone: grounds, random: _NoRolls());
      warrior = await CharacterCreationService(db: db)
          .create(name: 'Grim', characterClass: CharacterClass.warrior);
      warrior = await characters
          .updateCharacter(warrior.copyWith(actionPoints: 30, level: 40));
      for (final e in [a, b, c]) {
        await enemies.insertEnemy(e);
      }
    });

    tearDown(() => db.close());

    // [warrior] owning [ids] at Lv5; [mastered] ones Mastered with
    // [tokens].
    Character owning(List<String> ids,
            {Set<String> mastered = const {}, int tokens = 0}) =>
        warrior.copyWith(skills: [
          for (final id in ids)
            CharacterSkill(
                id: id,
                characterId: warrior.id,
                skillId: id,
                level: 5,
                masteryAp: mastered.contains(id) ? SkillMastery.thresholdAp : 0,
                masteryTokens: mastered.contains(id) ? tokens : 0),
        ]);

    PlayerCombatStats stats(Character who) => PlayerCombatStats(
        playerLevel: who.level,
        characterClass: who.characterClass,
        equipments: who.equippedEquipmentList,
        passiveModifiers: skills.passiveModifiersFor(who));

    Future<Character> current(Character who) async =>
        (await characters.getCharacterById(warrior.id))
            .copyWith(skills: who.skills);

    Future<SkillCastResult> cast(String id, Character who,
        {List<Enemy> targets = const [a]}) async {
      final caster = await current(who);
      final s = stats(caster);
      await timers.deleteSkillCooldownsForCharacter(warrior.id);
      final row = who.skills.firstWhere((r) => r.skillId == id,
          orElse: () => CharacterSkill(
              id: id, characterId: warrior.id, skillId: id, level: 5));
      return combat.castSkill(
          skill: skills.ownedSkill(row),
          character: caster,
          playerCombatStats: s,
          targets: [for (final t in targets) await enemies.getEnemyById(t.id)],
          encounterId: 'enc',
          hooks: skills.combatHooksFor(caster, s));
    }

    Future<void> setRage(int rage) => characters
        .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: rage));

    Future<int> rage() async =>
        (await characters.getWarriorRage(warrior.id)).rage;

    Future<int> lost(Enemy e) async =>
        e.currentHealth - (await enemies.getEnemyById(e.id)).currentHealth;

    Future<void> armTimer(Enemy e, Duration inTime) async {
      final now = Clock.now();
      await timers.insertTimer(ScheduledTimer(
        id: 'move-${e.id}',
        ownerId: e.id,
        encounterId: 'enc',
        kind: ScheduledTimerKind.enemyMove,
        payload: 'Jab',
        remainingWorkMs: inTime.inMilliseconds,
        segmentStartedAt: now,
        currentRate: 1,
        nextTriggerAt: now.add(inTime),
      ));
    }

    Future<Duration> untilAttack(Enemy e) async =>
        (await timers.getTimerForOwner(e.id, ScheduledTimerKind.enemyMove))!
            .nextTriggerAt
            .difference(Clock.now());

    Future<PlayerHitOutcome> hit(Character who, Enemy attacker,
        {int raw = 10, int absorbed = 0}) async {
      final now = await current(who);
      return skills.combatHooksFor(now, stats(now)).onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: attacker,
              character: now,
              encounterId: 'enc',
              rawDamage: raw,
              damageTaken: raw - absorbed,
              shieldAbsorbed: absorbed));
    }

    Future<void> setHealth(Character who, int hp) async => characters
        .updateCharacter((await current(who)).copyWith(currentHealth: hp));

    Future<int> frenzy() =>
        WarriorCombatHooks.frenzyStacks(combat.statusEffectService, warrior.id);

    Future<double> shield() async =>
        (await combat.statusEffectService.statusEffectRepository
                .getInstance(warrior.id, StatusEffectType.shield))
            ?.magnitude ??
        0;

    Future<int> openOn(Enemy e) async =>
        (await combat.statusEffectService
                .getMarker(e.id, CombatMarkerType.open))
            ?.stacks ??
        0;

    Encounter encounterOf(List<Enemy> list) => Encounter(
        id: 'enc',
        encounterType: EncounterType.genericCombat,
        questId: 'q',
        createdAt: Clock.now(),
        enemies: list);

    test('Living Fortress raises the Shield cap to 150% of max HP', () async {
      final plain = owning(['warrior-1-brace']);
      final fort = owning(['warrior-1-brace', 'warrior-5-living_fortress']);
      expect(stats(plain).shieldCap, stats(plain).maxHealth);
      expect(stats(fort).shieldCap, (stats(fort).maxHealth * 1.5).round());
    });

    test('Unbreakable: full retaliation, and the Shield regrows hourly',
        () async {
      final who = owning(['warrior-5-unbreakable']);
      final s = stats(who);
      await setRage(60);
      expect(
          (await cast('warrior-5-unbreakable', who, targets: const [])).wasCast,
          isTrue);
      final perHour = BaseActiveSkill.shieldAmount(0.1, s);
      final buff = await combat.statusEffectService.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.unbreakable);
      expect(buff!.magnitude, perHour);
      await combat.statusEffectService.regrowShields(warrior.id,
          maxShield: s.shieldCap,
          now: Clock.now().add(const Duration(hours: 3, minutes: 1)));
      expect(await shield(), (perHour * 3).clamp(0, s.shieldCap));
      await hit(who, b, raw: 100);
      // The whole raw hit back, ignoring the armored dummy's Armor.
      expect(await lost(b), 100);
    });

    test('Payback: the stance ending returns a share of what it absorbed',
        () async {
      final who = owning(['warrior-5-unbreakable'],
          mastered: {'warrior-5-unbreakable'}, tokens: 3);
      await setRage(60);
      await cast('warrior-5-unbreakable', who, targets: const []);
      await hit(who, b, raw: 100, absorbed: 80);
      expect(
          (await combat.statusEffectService
                  .getMarker(warrior.id, CombatMarkerType.payback))!
              .stacks,
          80);
      final afterStrike = (await enemies.getEnemyById(a.id)).currentHealth;
      final s = stats(who);
      await combat.statusEffectService.reconcile(
          encounter: encounterOf([
            for (final e in [a, b, c]) await enemies.getEnemyById(e.id)
          ]),
          characterId: warrior.id,
          playerCombatStats: s,
          hooks: skills.combatHooksFor(who, s),
          now: Clock.now().add(const Duration(hours: 13)));
      // 50% of 80, ignoring Armor, on every enemy.
      expect(
          afterStrike - (await enemies.getEnemyById(a.id)).currentHealth, 40);
      expect(await lost(c), 40);
      expect(
          await combat.statusEffectService
              .hasMarker(warrior.id, CombatMarkerType.payback),
          isFalse);
    });

    test('Undying Rage: Unyielding once per fight, not once per quest',
        () async {
      final who = owning(['warrior-2-unyielding', 'warrior-5-undying_rage']);
      final hooks = skills.combatHooksFor(who, stats(who));
      final statuses = combat.statusEffectService;
      final downed = (await current(who)).copyWith(currentHealth: 0);
      expect(await hooks.saveFromDeath(statuses, downed), isNotNull);
      expect(await hooks.saveFromDeath(statuses, downed), isNull);
      expect((await characters.getWarriorRage(warrior.id)).unyieldingUsed,
          isFalse);
      // A new fight clears the fight's markers.
      await statuses.clearEncounterEffects(encounterOf(const []), warrior.id);
      expect(await hooks.saveFromDeath(statuses, downed), isNotNull);
    });

    test('Master of the Field: Openings stack, attacks don\'t clear them',
        () async {
      final who =
          owning(['warrior-2-battle_sense', 'warrior-5-master_of_the_field']);
      expect(skills.combatHooksFor(who, stats(who)).clearsOpeningsOnAttack,
          isFalse);
      await hit(who, a);
      await hit(who, a);
      await hit(who, a);
      expect(await openOn(a), 2);
      final iron = owning([
        'warrior-2-battle_sense',
        'warrior-4-ironclad_opening',
        'warrior-5-master_of_the_field'
      ]);
      await hit(iron, c, raw: 10, absorbed: 10);
      await hit(iron, c, raw: 10, absorbed: 10);
      expect(await openOn(c), 3);

      // An enemy's own attack keeps its Opening and adds one.
      const d = Enemy(
          id: 'd',
          enemyDataId: 'sparring-dummy',
          encounterId: 'enc',
          currentHealth: 1000000,
          position: 3);
      await enemies.insertEnemy(d);
      final sparring =
          grounds.enemies.firstWhere((e) => e.id == 'sparring-dummy');
      final engine = EnemyAttackSchedulingService(db: db);
      final encounter = encounterOf([d]);
      await combat.statusEffectService.setMarker(d.id, CombatMarkerType.open);
      await engine.scheduleNextMove(
          enemy: d, enemyData: sparring, encounter: encounter);
      await engine.forceAttackNow(d.id);
      final s = stats(who);
      await engine.reconcile(
          encounter: encounter,
          character: await current(who),
          playerCombatStats: s,
          enemyDataFor: (_) => sparring,
          hooks: skills.combatHooksFor(who, s));
      expect(await openOn(d), 2);
    });

    test('Call to Arms pulls every attack in; Rallied hits pay double',
        () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-5-call_to_arms']);
      await armTimer(a, const Duration(hours: 3));
      await armTimer(c, const Duration(hours: 5));
      await setRage(30);
      expect(
          (await cast('warrior-5-call_to_arms', who, targets: const [a, c]))
              .wasCast,
          isTrue);
      expect((await untilAttack(a)).inMinutes, inInclusiveRange(4, 5));
      expect((await untilAttack(c)).inMinutes, inInclusiveRange(4, 5));
      expect(
          await combat.statusEffectService
              .hasMarker(c.id, CombatMarkerType.rallied),
          isTrue);
      await hit(who, a, raw: 1);
      expect(await rage(),
          RageService.rageFromHit(1, RageService.baseMaxHealthFor(who)) * 2);
      expect(await openOn(a), 2);
    });

    test('Rallying Banner: every hit leaves two Openings', () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-5-call_to_arms'],
          mastered: {'warrior-5-call_to_arms'});
      await setRage(30);
      await cast('warrior-5-call_to_arms', who, targets: const []);
      expect(
          await combat.statusEffectService.statusEffectRepository
              .getInstance(warrior.id, StatusEffectType.rallyingBanner),
          isNotNull);
      await hit(who, b);
      expect(await openOn(b), 2);
    });

    test('Deathblow spends all Rage and Frenzy, and heals what it deals',
        () async {
      final who = owning(['warrior-5-deathblow']);
      final s = stats(who);
      await setRage(100);
      await setHealth(who, s.maxHealth);
      expect((await cast('warrior-5-deathblow', who)).blockReason,
          SkillCastBlockReason.gate);
      final hp = s.maxHealth ~/ 4;
      await setHealth(who, hp);
      await WarriorCombatHooks.addFrenzy(combat.statusEffectService,
          characterId: warrior.id, encounterId: 'enc', add: 2, perStack: 0);
      expect((await cast('warrior-5-deathblow', who)).wasCast, isTrue);
      final dealt = await lost(a);
      final missing = Deathblow.missingHealthLine(hp, s.maxHealth);
      expect(
          dealt,
          (s.attackPowerWith(DamageType.physical, extraLines: [0.2, missing]) *
                  0.1 *
                  100)
              .round());
      expect(await rage(), 0);
      expect(await frenzy(), 0);
      expect((await current(who)).currentHealth,
          (hp + dealt).clamp(0, s.maxHealth));
    });

    test('Death\'s Door doubles Deathblow at low HP', () async {
      final who = owning(['warrior-5-deathblow'],
          mastered: {'warrior-5-deathblow'}, tokens: 3);
      final s = stats(who);
      final hp = (s.maxHealth * 0.2).floor();
      await setHealth(who, hp);
      await setRage(80);
      await cast('warrior-5-deathblow', who);
      final missing = Deathblow.missingHealthLine(hp, s.maxHealth);
      expect(
          await lost(a),
          (s.attackPowerWith(DamageType.physical, extraLines: [missing]) *
                  0.1 *
                  80 *
                  2)
              .round());
    });
  });
}
