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
import 'package:questvale/data/skills/shield_slam.dart';
import 'package:questvale/data/skills/sundering_strike.dart';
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

// Warrior Tier 3 and its Masteries (vault: Warrior skill tree, "Tier 3 —
// Champion", "Tier 3 Masteries").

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
    test('Tier 3: 5 actives and 3 passives', () {
      final tier3 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.warrior)
          .where((s) => s.tier == 3)
          .toList();
      expect(tier3.where((s) => s.type == SkillType.active), hasLength(5));
      expect(tier3.where((s) => s.type == SkillType.passive), hasLength(3));
      for (final s in tier3.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
      }
    });

    test('gates, prices and numbers follow the vault table', () {
      expect(data('warrior-3-sundering_strike').gate, SkillGate.openTarget);
      expect(data('warrior-3-shield_slam').gate, SkillGate.shield);
      expect(data('warrior-3-rampage').gate, SkillGate.belowHalfHealth);
      expect(data('warrior-3-second_wind').gate, SkillGate.none);
      expect(data('warrior-3-rampage').rageCost.spendAll, isTrue);
      expect(data('warrior-3-rampage').rageCost.minimum, 50);
      expect(data('warrior-3-sundering_strike').rageCost.amount, 40);
      expect(data('warrior-3-hold_the_line').rageCost.amount, 30);
      expect(data('warrior-3-sundering_strike').damageEffect!.valueAtLevel(5),
          closeTo(4.0, 1e-9));
      expect(
          data('warrior-3-sundering_strike')
              .statusMagnitude(StatusEffectType.weaknessPhysical)!
              .valueAtLevel(5),
          closeTo(0.5, 1e-9));
      expect(data('warrior-3-rampage').damageEffect!.valueAtLevel(5),
          closeTo(0.05, 1e-9));
      expect(data('warrior-3-second_wind').healEffect!.valueAtLevel(5),
          closeTo(0.4, 1e-9));
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.momentum.index, 18);
      expect(StatusEffectType.frenziedRampage.index, 19);
      expect(StatusEffectType.battleTrance.index, 20);
      expect(CombatMarkerType.deadline.index, 11);
      expect(StatModifierType.momentumPerStack.index, 42);
      expect(StatModifierType.fortressArmor.index, 43);
      expect(StatModifierType.fortressRetaliation.index, 44);
      expect(StatModifierType.bloodthirstLifesteal.index, 45);
      expect(SkillEffectKind.heal.index, 5);
      expect(SkillGate.belowHalfHealth.index, 3);
    });
  });

  group('pure rules', () {
    test('gates', () {
      expect(SkillGate.openTarget.met(targetOpen: true), isTrue);
      expect(SkillGate.openTarget.met(), isFalse);
      expect(SkillGate.shield.met(hasShield: true), isTrue);
      expect(SkillGate.belowHalfHealth.met(currentHealth: 49, maxHealth: 100),
          isTrue);
      expect(SkillGate.belowHalfHealth.met(currentHealth: 50, maxHealth: 100),
          isFalse);
    });

    test('Executioner: +1% per 1% missing, capped', () {
      expect(SunderingStrike.executionerLine(100, 100, 1), 0);
      expect(SunderingStrike.executionerLine(70, 100, 1), closeTo(0.3, 1e-9));
      expect(SunderingStrike.executionerLine(10, 100, 0.5), 0.5);
    });

    test('Shield Slam adds its shield share to attack', () {
      expect(
          ShieldSlam.multiplierFor(shield: 100, share: 1, baseAttack: 50), 3);
      expect(ShieldSlam.multiplierFor(shield: 0, share: 1, baseAttack: 50), 1);
    });

    test('Frenzied Rampage doubles the summed Rage bonuses', () {
      expect(
          WarriorCombatHooks.hitMultiplier(
              onBracedShield: true, deadline: 0.5, frenzied: true),
          closeTo(3.5, 1e-9));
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

    test('gates refuse the cast before any AP or Rage is spent', () async {
      final who = owning([
        'warrior-3-sundering_strike',
        'warrior-3-shield_slam',
        'warrior-3-rampage'
      ]);
      await setRage(100);
      await setHealth(who, stats(who).maxHealth);
      for (final id in [
        'warrior-3-sundering_strike',
        'warrior-3-shield_slam',
        'warrior-3-rampage'
      ]) {
        final result = await cast(id, who);
        expect(result.blockReason, SkillCastBlockReason.gate, reason: id);
      }
      expect(await rage(), 100);
      expect((await current(who)).actionPoints, 30);
    });

    test('Sundering Strike counters, then Sunders the target', () async {
      final who =
          owning(['warrior-2-battle_sense', 'warrior-3-sundering_strike']);
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await setRage(40);
      final attack = stats(who).attackPowerFor(SkillDamageType.physical);
      expect((await cast('warrior-3-sundering_strike', who)).wasCast, isTrue);
      expect(await lost(a), (attack * 4.0 * 1.5).round());
      expect(
          await combat.statusEffectService
              .weaknessAmount(a.id, DamageType.physical),
          closeTo(0.5, 1e-9));
    });

    test('Executioner adds damage for the target\'s missing HP', () async {
      final who = owning(
          ['warrior-2-battle_sense', 'warrior-3-sundering_strike'],
          mastered: {'warrior-3-sundering_strike'}, tokens: 3);
      // The dummy has 1,000,000 max HP; at 600,000 it's missing 40%.
      await enemies.updateEnemy(a.copyWith(currentHealth: 600000));
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await setRage(40);
      final s = stats(who);
      await cast('warrior-3-sundering_strike', who);
      final dealt = 600000 - (await enemies.getEnemyById(a.id)).currentHealth;
      expect(
          dealt,
          (s.attackPowerWith(DamageType.physical, extraLines: [0.4]) *
                  4.0 *
                  1.5)
              .round());
    });

    test('Momentum stacks per Opening spent, up to 5', () async {
      final who = owning([
        'warrior-2-battle_sense',
        'warrior-3-momentum',
        'warrior-1-heavy_blow'
      ]);
      for (var i = 0; i < 6; i++) {
        await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
        await cast('warrior-1-heavy_blow', who);
      }
      final buff = await combat.statusEffectService.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.momentum);
      expect(buff!.stacks, 5);
      expect(buff.magnitude, closeTo(0.4, 1e-9));
    });

    test('Shield Slam hits through Armor and keeps the shield', () async {
      final who = owning(['warrior-3-shield_slam'],
          mastered: {'warrior-3-shield_slam'}, tokens: 3);
      final s = stats(who);
      await combat.statusEffectService.applyShield(
          targetId: warrior.id,
          encounterId: 'enc',
          magnitude: 40,
          duration: const Duration(hours: 12),
          maxMagnitude: s.maxHealth);
      await setRage(30);
      expect(
          (await cast('warrior-3-shield_slam', who, targets: const [b]))
              .wasCast,
          isTrue);
      final expected = (s.attackPowerFor(SkillDamageType.physical) *
              ShieldSlam.multiplierFor(
                  shield: 40, share: 1.0, baseAttack: s.baseAttackPower))
          .round();
      // 120 Armor ignored.
      expect(await lost(b), expected);
      final shield = await combat.statusEffectService.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.shield);
      // Unbroken Wall (3 tokens) refills half the damage.
      expect(shield!.magnitude,
          (40 + (expected * 0.5).round()).clamp(0, s.maxHealth));
    });

    test('Rampage spends all Rage below half HP, heals, and Frenzies',
        () async {
      final who =
          owning(['warrior-3-rampage'], mastered: {'warrior-3-rampage'});
      final s = stats(who);
      await setHealth(who, s.maxHealth ~/ 4);
      await setRage(90);
      final attack = s.attackPowerFor(SkillDamageType.physical);
      expect((await cast('warrior-3-rampage', who)).wasCast, isTrue);
      final dealt = await lost(a);
      expect(dealt, (attack * 0.05 * 90).round());
      expect(await rage(), 0);
      expect((await current(who)).currentHealth,
          s.maxHealth ~/ 4 + (dealt * 0.25).round());
      // Frenzied Rampage: the next hit gives double Rage.
      await hit(who, a, raw: 1);
      expect(await rage(),
          RageService.rageFromHit(1, RageService.baseMaxHealthFor(who)) * 2);
    });

    test('Fortress: more Armor, and retaliation +40% while shielded', () async {
      final plain = owning(['warrior-2-retaliate']);
      final fort = owning(['warrior-2-retaliate', 'warrior-3-fortress']);
      expect(stats(fort).armor, closeTo(stats(plain).armor * 1.25, 1e-9));
      await combat.statusEffectService.applyShield(
          targetId: warrior.id,
          encounterId: 'enc',
          magnitude: 50,
          duration: const Duration(hours: 12),
          maxMagnitude: 1000);
      final hooks =
          skills.combatHooksFor(fort, stats(fort)) as WarriorCombatHooks;
      final result = await hooks.strikeBack(combat,
          targetId: a.id, raw: 100, currentHealth: fort.currentHealth);
      expect(result.damageDone, 140);
    });

    test('Bloodthirst adds lifesteal below half HP only', () async {
      final who = owning(['warrior-3-bloodthirst']);
      final s = stats(who);
      expect(await combat.lifeStealFor(warrior.id, s.maxHealth, s),
          closeTo(s.lifeSteal, 1e-9));
      expect(await combat.lifeStealFor(warrior.id, s.maxHealth ~/ 4, s),
          closeTo(s.lifeSteal + 0.15, 1e-9));
    });

    test('Second Wind heals; Battle Trance cleanses and blocks DoTs', () async {
      final who = owning(['warrior-3-second_wind'],
          mastered: {'warrior-3-second_wind'});
      final s = stats(who);
      await setHealth(who, 10);
      final statuses = combat.statusEffectService;
      await statuses.applyPoison(
          targetId: warrior.id,
          encounterId: 'enc',
          tickDamage: 2,
          applicationDuration: const Duration(hours: 6),
          targetIsPlayer: true);
      await setRage(40);
      expect(
          (await cast('warrior-3-second_wind', who, targets: const [])).wasCast,
          isTrue);
      expect(
          (await current(who)).currentHealth, 10 + (s.maxHealth * 0.4).round());
      expect(
          await statuses.statusEffectRepository
              .getInstance(warrior.id, StatusEffectType.poison),
          isNull);
      expect(
          await statuses.applyPoison(
              targetId: warrior.id,
              encounterId: 'enc',
              tickDamage: 2,
              applicationDuration: const Duration(hours: 6),
              targetIsPlayer: true),
          isFalse);
    });

    test('Hold the Line pushes every attack back 3h, once per attack',
        () async {
      final who = owning(['warrior-3-hold_the_line']);
      await armTimer(a, const Duration(hours: 1));
      await armTimer(b, const Duration(hours: 2));
      await combat.statusEffectService
          .setMarker(b.id, CombatMarkerType.staggered);
      await setRage(30);
      await cast('warrior-3-hold_the_line', who, targets: const [a, b]);
      expect((await untilAttack(a)).inMinutes, inInclusiveRange(239, 240));
      expect((await untilAttack(b)).inMinutes, inInclusiveRange(119, 120));
    });

    test('Deadline lines the pushed attacks up and boosts their Rage',
        () async {
      final who = owning(['warrior-3-hold_the_line'],
          mastered: {'warrior-3-hold_the_line'}, tokens: 3);
      await armTimer(a, const Duration(hours: 1));
      await armTimer(c, const Duration(hours: 4));
      await setRage(30);
      await cast('warrior-3-hold_the_line', who, targets: const [a, c]);
      expect((await untilAttack(a)).inMinutes, inInclusiveRange(419, 420));
      expect((await untilAttack(c)).inMinutes, inInclusiveRange(419, 420));
      expect(
          (await combat.statusEffectService
                  .getMarker(a.id, CombatMarkerType.deadline))!
              .stacks,
          50);
      await hit(who, a, raw: 1);
      expect(
          await rage(),
          (RageService.rageFromHit(1, RageService.baseMaxHealthFor(who)) * 1.5)
              .round());
    });
  });
}
