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
import 'package:questvale/data/skills/bloodletting.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Warrior Tier 2 and the Tier 1 / Tier 2 Masteries (vault: Warrior skill
// tree, "Tier 2 — Veteran", "Tier 1 Masteries", "Tier 2 Masteries").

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
    test('Tier 2: 5 actives and 3 passives', () {
      final tier2 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.warrior)
          .where((s) => s.tier == 2)
          .toList();
      expect(tier2.where((s) => s.type == SkillType.active), hasLength(5));
      expect(tier2.where((s) => s.type == SkillType.passive), hasLength(3));
    });

    test('costs, cooldowns and Rage prices follow the vault table', () {
      List<Object?> row(String id) => [
            data(id).apCost,
            data(id).cooldown,
            data(id).rageCost.isNone ? null : data(id).rageCost.amount
          ];
      expect(row('warrior-2-punish'), [2, 3, 20]);
      expect(row('warrior-2-challenge'), [2, 6, null]);
      expect(row('warrior-2-cleave'), [3, 6, 30]);
      expect(row('warrior-2-retaliate'), [2, 12, 30]);
      expect(row('warrior-2-bloodletting'), [1, 4, null]);
      double dmg(String id, int l) => data(id).damageEffect!.valueAtLevel(l);
      expect(dmg('warrior-2-punish', 1), closeTo(1.6, 1e-9));
      expect(dmg('warrior-2-punish', 5), closeTo(2.8, 1e-9));
      expect(dmg('warrior-2-cleave', 5), closeTo(2.0, 1e-9));
      expect(
          data('warrior-2-retaliate')
              .statusMagnitude(StatusEffectType.retaliate)!
              .valueAtLevel(5),
          closeTo(0.6, 1e-9));
      expect(
          data('warrior-2-unyielding')
              .statModifierEffects
              .single
              .valueAtLevel(5),
          closeTo(0.2, 1e-9));
    });

    test('every Tier 1 and Tier 2 active has a Mastery', () {
      final actives = gameData.skills.where((s) =>
          s.characterClass == CharacterClass.warrior &&
          s.tier <= 2 &&
          s.type == SkillType.active);
      for (final skill in actives) {
        expect(skill.masteryName, isNotNull, reason: skill.id);
        expect(skill.masteryDescription, isNotNull, reason: skill.id);
      }
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.retaliate.index, 15);
      expect(StatusEffectType.challengersMark.index, 16);
      expect(StatusEffectType.sanguineRush.index, 17);
      expect(CombatMarkerType.goaded.index, 8);
      expect(CombatMarkerType.relentless.index, 9);
      expect(CombatMarkerType.challengerMark.index, 10);
      expect(StatModifierType.bloodlustCap.index, 40);
      expect(StatModifierType.unyieldingHeal.index, 41);
      expect(CombatMarkerType.goaded.clearedByOwnAttack, isTrue);
      expect(CombatMarkerType.challengerMark.clearedByOwnAttack, isTrue);
      expect(CombatMarkerType.relentless.clearedByOwnAttack, isFalse);
    });
  });

  group('pure rules', () {
    test('pulledBy moves an attack sooner, never inside the floor', () {
      final now = DateTime(2026, 12, 27, 12);
      ScheduledTimer inHours(double h) => ScheduledTimer(
            id: 't',
            ownerId: 'e',
            encounterId: 'enc',
            kind: ScheduledTimerKind.enemyMove,
            payload: 'Jab',
            remainingWorkMs: (h * 3600000).round(),
            segmentStartedAt: now,
            currentRate: 1,
            nextTriggerAt: now.add(Duration(minutes: (h * 60).round())),
          );
      final pulled = EnemyAttackSchedulingService.pulledBy(
          inHours(5), now, const Duration(hours: 3))!;
      expect(pulled.nextTriggerAt, now.add(const Duration(hours: 2)));
      final floored = EnemyAttackSchedulingService.pulledBy(
          inHours(2), now, const Duration(hours: 3))!;
      expect(floored.nextTriggerAt, now.add(const Duration(minutes: 5)));
      expect(
          EnemyAttackSchedulingService.pulledBy(
              inHours(0.05), now, const Duration(hours: 3)),
          isNull);
    });

    test('Bloodlust: +1% per 2% missing, capped', () {
      expect(CombatService.bloodlustLine(100, 100, 0.5), 0);
      expect(CombatService.bloodlustLine(60, 100, 0.5), closeTo(0.2, 1e-9));
      expect(CombatService.bloodlustLine(10, 100, 0.3), 0.3);
      expect(CombatService.bloodlustLine(10, 100, 0), 0);
    });

    test('Bloodletting takes 15% and never leaves less than 1 HP', () {
      expect(Bloodletting.hpLost(200), 30);
      expect(Bloodletting.hpLost(5), 1);
      expect(Bloodletting.hpLost(1), 0);
    });

    test('Unyielding leaves 1 HP plus its heal', () {
      expect(WarriorCombatHooks.unyieldingHealth(200, 0.2), 41);
      expect(WarriorCombatHooks.unyieldingHealth(200, 0), 1);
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

    Future<bool> has(Enemy e, CombatMarkerType t) =>
        combat.statusEffectService.hasMarker(e.id, t);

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

    test('Punish Staggers an Open target', () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-2-punish']);
      await armTimer(a, const Duration(hours: 1));
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await setRage(20);
      expect((await cast('warrior-2-punish', who)).wasCast, isTrue);
      expect(await rage(), 0);
      expect(await has(a, CombatMarkerType.open), isFalse);
      expect(await has(a, CombatMarkerType.staggered), isTrue);
      expect((await untilAttack(a)).inMinutes, inInclusiveRange(179, 180));
    });

    test('Punish on a target that isn\'t Open doesn\'t Stagger', () async {
      final who = owning(['warrior-2-punish']);
      await armTimer(a, const Duration(hours: 1));
      await setRage(20);
      await cast('warrior-2-punish', who);
      expect(await has(a, CombatMarkerType.staggered), isFalse);
    });

    test('Exploit: killing an Open target passes its Opening on', () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-2-punish'],
          mastered: {'warrior-2-punish'}, tokens: 3);
      await enemies.updateEnemy(a.copyWith(currentHealth: 1));
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await setRage(20);
      await cast('warrior-2-punish', who);
      expect((await enemies.getEnemyById(a.id)).currentHealth, 0);
      expect(await has(b, CombatMarkerType.open), isTrue);
      expect(await has(c, CombatMarkerType.open), isTrue);
    });

    test('Challenge pulls every enemy 3h; its Mastery Marks one', () async {
      final who = owning(['warrior-2-challenge'],
          mastered: {'warrior-2-challenge'}, tokens: 3);
      for (final e in [a, b]) {
        await armTimer(e, const Duration(hours: 5));
      }
      await cast('warrior-2-challenge', who, targets: const [a, b]);
      expect((await untilAttack(a)).inMinutes, inInclusiveRange(119, 120));
      expect((await untilAttack(b)).inMinutes, inInclusiveRange(119, 120));
      final marks = [
        for (final e in [a, b])
          await combat.statusEffectService
              .getMarker(e.id, CombatMarkerType.challengerMark)
      ].whereType<CombatMarker>().toList();
      expect(marks, hasLength(1));
      expect(marks.single.stacks, 20);
    });

    test('Challenger\'s Mark: the Marked hit gives the damage buff', () async {
      await combat.statusEffectService
          .setMarker(a.id, CombatMarkerType.challengerMark, stacks: 15);
      await hit(warrior, a);
      expect(await combat.statusEffectService.selfBuffDamageBonus(warrior.id),
          closeTo(0.15, 1e-9));
    });

    test('Cleave spends every Opening; Sweeping Punish Staggers them',
        () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-2-cleave'],
          mastered: {'warrior-2-cleave'});
      for (final e in [a, c]) {
        await armTimer(e, const Duration(hours: 1));
        await combat.statusEffectService.setMarker(e.id, CombatMarkerType.open);
      }
      await armTimer(b, const Duration(hours: 1));
      await setRage(30);
      final attack = stats(who).attackPowerFor(SkillDamageType.physical);
      await cast('warrior-2-cleave', who, targets: const [a, b, c]);
      // Lv5 200% × 1.5 (Battle Sense Lv5) on each Open target.
      expect(await lost(a), (attack * 2.0 * 1.5).round());
      expect(await lost(c), (attack * 2.0 * 1.5).round());
      expect(await has(a, CombatMarkerType.open), isFalse);
      expect(await has(a, CombatMarkerType.staggered), isTrue);
      expect(await has(c, CombatMarkerType.staggered), isTrue);
      expect(await has(b, CombatMarkerType.staggered), isFalse);
    });

    test('Retaliate strikes back for a share of the raw hit, through Armor',
        () async {
      final who = owning(['warrior-2-retaliate']);
      await setRage(30);
      expect(
          (await cast('warrior-2-retaliate', who, targets: const [])).wasCast,
          isTrue);
      final outcome = await hit(who, b, raw: 50);
      // Lv5 60% of 50, Armor ignored.
      expect(await lost(b), 30);
      expect(outcome.enemiesChanged, isTrue);
      expect(await lost(a), 0);
    });

    test('Wrath: retaliation also strikes every other enemy', () async {
      final who = owning(['warrior-2-retaliate'],
          mastered: {'warrior-2-retaliate'}, tokens: 3);
      await setRage(30);
      await cast('warrior-2-retaliate', who, targets: const []);
      await hit(who, b, raw: 50);
      expect(await lost(b), 30);
      // 50% of 30 at 0 Armor.
      expect(await lost(a), 15);
      expect(await lost(c), 15);
    });

    test('Bloodletting costs 15% HP for Rage; Sanguine Rush doubles lifesteal',
        () async {
      final who = owning(['warrior-2-bloodletting'],
          mastered: {'warrior-2-bloodletting'});
      final hp = (await current(who)).currentHealth;
      expect(
          (await cast('warrior-2-bloodletting', who, targets: const []))
              .wasCast,
          isTrue);
      final lostHp = Bloodletting.hpLost(hp);
      expect((await current(who)).currentHealth, hp - lostHp);
      expect(await rage(),
          RageService.rageFromHit(lostHp, RageService.baseMaxHealthFor(who)));
      expect(await combat.lifestealMultiplierFor(warrior.id), 2);
    });

    test('Bloodlust joins the +% pool from missing HP', () async {
      final who = owning(['warrior-2-bloodlust', 'warrior-1-heavy_blow']);
      final s = stats(who);
      await characters.updateCharacter(
          (await current(who)).copyWith(currentHealth: s.maxHealth ~/ 2));
      final line = CombatService.bloodlustLine(
          s.maxHealth ~/ 2, s.maxHealth, s.statModifierStats.bloodlustCap);
      await cast('warrior-1-heavy_blow', who);
      expect(
          await lost(a),
          (s.attackPowerWith(DamageType.physical, extraLines: [line]) * 3.0)
              .round());
    });

    test('Unyielding saves once per quest', () async {
      final who = owning(['warrior-2-unyielding']);
      final s = stats(who);
      final hooks = skills.combatHooksFor(who, s);
      final downed = await characters
          .updateCharacter((await current(who)).copyWith(currentHealth: 0));
      final saved =
          await hooks.saveFromDeath(combat.statusEffectService, downed);
      expect(saved!.currentHealth,
          WarriorCombatHooks.unyieldingHealth(s.maxHealth, 0.2));
      expect(await hooks.saveFromDeath(combat.statusEffectService, downed),
          isNull);
      // The quest ends: it's ready again, and the bar is empty.
      await RageService(characterRepository: characters).empty(warrior.id);
      expect((await characters.getWarriorRage(warrior.id)).unyieldingUsed,
          isFalse);
      expect(await hooks.saveFromDeath(combat.statusEffectService, downed),
          isNotNull);
    });

    test('Rage changes keep Unyielding\'s flag', () async {
      final service = RageService(characterRepository: characters);
      await service.markUnyieldingUsed(warrior.id);
      await service.gain(warrior.id, 20);
      await service.set(warrior.id, 50);
      expect(
          (await characters.getWarriorRage(warrior.id)).unyieldingUsed, isTrue);
    });

    test('Goad weakens the pulled attack without touching Rage', () async {
      final who = owning(['warrior-1-provoke'],
          mastered: {'warrior-1-provoke'}, tokens: 3);
      await armTimer(a, const Duration(hours: 5));
      await cast('warrior-1-provoke', who);
      expect(
          await combat.statusEffectService
              .damageReductionSources(attackerId: a.id, defenderId: warrior.id),
          [0.5]);
      // Rage still counts the full 12.
      expect(
          await skills.combatHooksFor(who, stats(who)).resourcePreviewForAttack(
              combat.statusEffectService, warrior.id, 12),
          RageService.rageFromHit(12, RageService.baseMaxHealthFor(who)));
    });

    test('Relentless: a kill resets Heavy Blow; tokens bank a bonus', () async {
      final who = owning(['warrior-1-heavy_blow'],
          mastered: {'warrior-1-heavy_blow'}, tokens: 3);
      await enemies.updateEnemy(a.copyWith(currentHealth: 1));
      final caster = await current(who);
      final s = stats(caster);
      await combat.castSkill(
          skill: skills.ownedSkill(who.skills.single),
          character: caster,
          playerCombatStats: s,
          targets: [await enemies.getEnemyById(a.id)],
          encounterId: 'enc');
      expect(
          await timers.getTimerForOwner(
              CombatService.cooldownOwnerId(warrior.id, 'warrior-1-heavy_blow'),
              ScheduledTimerKind.skillCooldown),
          isNull);
      final bonus = await combat.statusEffectService
          .getMarker(warrior.id, CombatMarkerType.relentless);
      expect(bonus!.stacks, 50);
      // The next Heavy Blow: Lv5 300% × 1.5, and the bonus is spent.
      final attack = s.attackPowerFor(SkillDamageType.physical);
      await cast('warrior-1-heavy_blow', who, targets: const [c]);
      expect(await lost(c), (attack * 3.0 * 1.5).round());
      expect(
          await combat.statusEffectService
              .hasMarker(warrior.id, CombatMarkerType.relentless),
          isFalse);
    });

    test('Spiked Guard strikes back off Brace\'s shield', () async {
      final who =
          owning(['warrior-1-brace'], mastered: {'warrior-1-brace'}, tokens: 3);
      await cast('warrior-1-brace', who, targets: const []);
      await hit(who, a, raw: 20, absorbed: 20);
      // 60% of 20 absorbed.
      expect(await lost(a), 12);
    });

    test('Blood Guard turns overflow healing into a Shield', () async {
      final who = owning(['warrior-1-reckless_swing'],
          mastered: {'warrior-1-reckless_swing'}, tokens: 3);
      await setRage(30);
      await characters.updateCharacter(
          (await current(who)).copyWith(currentHealth: stats(who).maxHealth));
      await cast('warrior-1-reckless_swing', who);
      final dealt = await lost(a);
      final shield = await combat.statusEffectService.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.shield);
      // At full HP, the whole 25% heal overflows.
      expect(shield!.magnitude, (dealt * 0.25).round());
    });

    test('Rising Fury grows War Cry with each attack, up to its cap', () async {
      final who =
          owning(['warrior-1-war_cry'], mastered: {'warrior-1-war_cry'});
      await setRage(10);
      await cast('warrior-1-war_cry', who, targets: const []);
      for (var i = 0; i < 8; i++) {
        await hit(who, a);
      }
      // 40% + the 15% cap (5 attacks of 3%).
      expect(await combat.statusEffectService.selfBuffDamageBonus(warrior.id),
          closeTo(0.55, 1e-9));
    });

    test('Counter Slash spends an Opening for half the counter bonus',
        () async {
      final who = owning(['warrior-1-slash', 'warrior-2-battle_sense'],
          mastered: {'warrior-1-slash'});
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      final attack = stats(who).attackPowerFor(SkillDamageType.physical);
      await cast('warrior-1-slash', who);
      expect(await lost(a), (attack * 1.25).round());
      expect(await has(a, CombatMarkerType.open), isFalse);
    });

    test('the v31 migration is safe to run twice', () async {
      await QuestvaleDB.migrateUnyieldingUsed(db);
      await QuestvaleDB.migrateUnyieldingUsed(db);
      expect((await characters.getWarriorRage(warrior.id)).unyieldingUsed,
          isFalse);
    });
  });
}
