import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/skills/earthshaker.dart';
import 'package:questvale/data/skills/onslaught.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Warrior Tier 4 and its Masteries (vault: Warrior skill tree, "Tier 4 —
// Warlord", "Tier 4 Masteries").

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
    test('Tier 4: 3 actives and 4 passives, every active Mastered', () {
      final tier4 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.warrior)
          .where((s) => s.tier == 4)
          .toList();
      expect(tier4.where((s) => s.type == SkillType.active), hasLength(3));
      expect(tier4.where((s) => s.type == SkillType.passive), hasLength(4));
      for (final s in tier4.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
      }
      expect(data('warrior-4-earthshaker').gate, SkillGate.shield);
      expect(data('warrior-4-onslaught').gate, SkillGate.twoOpenEnemies);
      expect(data('warrior-4-bloodstorm').rageCost.amount, 50);
      expect(data('warrior-4-onslaught').rageCost.amount, 40);
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.frenzy.index, 21);
      expect(StatusEffectType.aegisRebound.index, 22);
      expect(StatModifierType.smolderingWrath.index, 46);
      expect(StatModifierType.frenzyPerStack.index, 47);
      expect(StatModifierType.coldFury.index, 48);
      expect(StatModifierType.ironcladOpening.index, 49);
      expect(SkillGate.twoOpenEnemies.index, 4);
    });
  });

  group('pure rules', () {
    test('Frenzy: whole 10s past the cap', () {
      expect(WarriorCombatHooks.frenzyStacksFrom(25), 2);
      expect(WarriorCombatHooks.frenzyStacksFrom(9), 0);
      expect(WarriorCombatHooks.frenzyStacksFrom(0), 0);
    });

    test('held-Rage bonus: +1% per 2 Rage at +50%', () {
      expect(WarriorCombatHooks.heldRageBonus(0.5, 100), 0.5);
      expect(WarriorCombatHooks.heldRageBonus(0.5, 50), 0.25);
      expect(WarriorCombatHooks.heldRageBonus(0, 100), 0);
    });

    test('Ironclad Opening leaves 2 only for a hit that did no harm', () {
      expect(WarriorCombatHooks.openingsLeft(), 1);
      expect(WarriorCombatHooks.openingsLeft(ironclad: true), 1);
      expect(
          WarriorCombatHooks.openingsLeft(ironclad: true, fullyStopped: true),
          2);
    });

    test('Earthshaker consumes half the Shield; Onslaught compounds', () {
      expect(Earthshaker.consumedFrom(41), 21);
      expect(Earthshaker.consumedFrom(1), 1);
      expect(Earthshaker.consumedFrom(0), 0);
      expect(Onslaught.strikeMultiplier(2, 0), 2);
      expect(Onslaught.strikeMultiplier(2, 2), closeTo(2.88, 1e-9));
    });

    test('gates and regrowth hours', () {
      expect(SkillGate.twoOpenEnemies.met(openEnemies: 1), isFalse);
      expect(SkillGate.twoOpenEnemies.met(openEnemies: 2), isTrue);
      final start = DateTime(2026, 1, 1);
      const six = Duration(hours: 6);
      expect(
          StatusEffectService.regrowHoursDue(
              start, start.add(const Duration(minutes: 150)), six),
          2);
      expect(
          StatusEffectService.regrowHoursDue(
              start, start.add(const Duration(hours: 9)), six),
          6);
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

    Future<PlayerHitOutcome> hit(Character who, Enemy attacker,
        {int raw = 10, int absorbed = 0, bool blocked = false}) async {
      final now = await current(who);
      return skills.combatHooksFor(now, stats(now)).onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: attacker,
              character: now,
              encounterId: 'enc',
              rawDamage: raw,
              damageTaken: blocked ? 0 : raw - absorbed,
              shieldAbsorbed: absorbed,
              blocked: blocked));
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

    Future<void> giveShield(int amount) =>
        combat.statusEffectService.applyShield(
            targetId: warrior.id,
            encounterId: 'enc',
            magnitude: amount,
            duration: const Duration(hours: 12),
            maxMagnitude: 100000);

    test('Frenzy: Rage past the cap becomes stacks, max 5', () async {
      final who = owning(['warrior-4-frenzy']);
      await setRage(95);
      // A huge hit gives the 50 ceiling: 45 past the cap = 4 stacks.
      await hit(who, a, raw: 100000);
      expect(await rage(), 100);
      expect(await frenzy(), 4);
      final buff = await combat.statusEffectService.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.frenzy);
      expect(buff!.magnitude, closeTo(0.2, 1e-9));
      expect(await combat.statusEffectService.selfBuffDamageBonus(warrior.id),
          closeTo(0.2, 1e-9));
      await hit(who, a, raw: 100000);
      expect(await frenzy(), 5);
    });

    test('without Frenzy the overflow is wasted', () async {
      final who = owning(['warrior-1-hot_blooded']);
      await setRage(100);
      await hit(who, a, raw: 100000);
      expect(await frenzy(), 0);
    });

    test('Frenzy also takes DoT ticks and Bloodletting', () async {
      final who = owning(['warrior-4-frenzy', 'warrior-2-bloodletting']);
      await setRage(100);
      final hooks = skills.combatHooksFor(who, stats(who));
      await hooks.onPlayerDotTick(
          combat.statusEffectService, warrior.id, 100000,
          encounterId: 'enc');
      expect(await frenzy(), 5);
      await combat.statusEffectService
          .removeEffect(warrior.id, StatusEffectType.frenzy);
      await setHealth(who, stats(who).maxHealth);
      expect(
          (await cast('warrior-2-bloodletting', who, targets: const []))
              .wasCast,
          isTrue);
      expect(await frenzy(), greaterThanOrEqualTo(1));
    });

    test('Smoldering Wrath: retaliation grows with Rage held', () async {
      final who = owning(['warrior-2-retaliate', 'warrior-4-smoldering_wrath']);
      final hooks =
          skills.combatHooksFor(who, stats(who)) as WarriorCombatHooks;
      await setRage(100);
      expect(
          (await hooks.strikeBack(combat,
                  targetId: a.id, raw: 100, currentHealth: 1))
              .damageDone,
          150);
      await setRage(50);
      expect(
          (await hooks.strikeBack(combat,
                  targetId: a.id, raw: 100, currentHealth: 1))
              .damageDone,
          125);
    });

    test('Cold Fury: the counter bonus grows with Rage held', () async {
      final who = owning([
        'warrior-2-battle_sense',
        'warrior-4-cold_fury',
        'warrior-1-heavy_blow'
      ]);
      final attack = stats(who).attackPowerFor(SkillDamageType.physical);
      final hb = data('warrior-1-heavy_blow').damageEffect!.valueAtLevel(5);
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await setRage(0);
      await cast('warrior-1-heavy_blow', who);
      expect(await lost(a), (attack * hb * 1.5).round());
      final before = (await enemies.getEnemyById(a.id)).currentHealth;
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await setRage(100);
      await cast('warrior-1-heavy_blow', who);
      expect(before - (await enemies.getEnemyById(a.id)).currentHealth,
          (attack * hb * 2.0).round());
    });

    test('Ironclad Opening: Blocked or fully shielded hits leave 2', () async {
      final who =
          owning(['warrior-2-battle_sense', 'warrior-4-ironclad_opening']);
      Future<int> openOn(Enemy e) async =>
          (await combat.statusEffectService
                  .getMarker(e.id, CombatMarkerType.open))
              ?.stacks ??
          0;
      await hit(who, a, blocked: true);
      expect(await openOn(a), 2);
      await hit(who, b, raw: 10, absorbed: 10);
      expect(await openOn(b), 2);
      await hit(who, c, raw: 10, absorbed: 4);
      expect(await openOn(c), 1);
      final plain = owning(['warrior-2-battle_sense']);
      await combat.statusEffectService.clearMarker(a.id, CombatMarkerType.open);
      await hit(plain, a, blocked: true);
      expect(await openOn(a), 1);
    });

    test('Earthshaker spends half the Shield on every enemy', () async {
      final who = owning(['warrior-4-earthshaker']);
      await setRage(50);
      expect(
          (await cast('warrior-4-earthshaker', who, targets: const [a, b]))
              .blockReason,
          SkillCastBlockReason.gate);
      await giveShield(100);
      expect(
          (await cast('warrior-4-earthshaker', who, targets: const [a, b]))
              .wasCast,
          isTrue);
      expect(await shield(), 50);
      final s = stats(who);
      final expected = (s.attackPowerFor(SkillDamageType.physical) *
              (50 * 2.0 / s.baseAttackPower))
          .round();
      expect(await lost(a), expected);
      // Armor ignored.
      expect(await lost(b), expected);
      expect(await rage(), 0);
    });

    test('Aegis Rebound regrows the consumed Shield over 6h', () async {
      final who = owning(['warrior-4-earthshaker'],
          mastered: {'warrior-4-earthshaker'}, tokens: 3);
      await setRage(50);
      await giveShield(120);
      await cast('warrior-4-earthshaker', who, targets: const [a]);
      expect(await shield(), 60);
      final now = Clock.now();
      await combat.statusEffectService.regrowShields(warrior.id,
          maxShield: 100000, now: now.add(const Duration(minutes: 30)));
      expect(await shield(), 60);
      await combat.statusEffectService.regrowShields(warrior.id,
          maxShield: 100000,
          now: now.add(const Duration(hours: 3, minutes: 1)));
      expect(await shield(), 90);
      await combat.statusEffectService.regrowShields(warrior.id,
          maxShield: 100000, now: now.add(const Duration(hours: 9)));
      expect(await shield(), 120);
      // Capped at the max.
      await combat.statusEffectService.regrowShields(warrior.id,
          maxShield: 100, now: now.add(const Duration(hours: 10)));
      expect(await shield(), 120);
    });

    test('Bloodstorm hits everyone, heals, and grows with Frenzy', () async {
      final who = owning(['warrior-4-bloodstorm']);
      await WarriorCombatHooks.addFrenzy(combat.statusEffectService,
          characterId: warrior.id, encounterId: 'enc', add: 3, perStack: 0);
      await setRage(50);
      await setHealth(who, 10);
      final s = stats(who);
      expect(
          (await cast('warrior-4-bloodstorm', who, targets: const [a, c]))
              .wasCast,
          isTrue);
      final expected =
          (s.attackPowerWith(DamageType.physical, extraLines: [0.3]) * 2.5)
              .round();
      expect(await lost(a), expected);
      expect(await lost(c), expected);
      expect((await current(who)).currentHealth,
          (10 + 2 * (expected * 0.2).round()).clamp(0, s.maxHealth));
      expect(await frenzy(), 3);
    });

    test('Feeding Frenzy: kills add stacks below the cap', () async {
      final who = owning(['warrior-4-bloodstorm'],
          mastered: {'warrior-4-bloodstorm'}, tokens: 3);
      await enemies.updateEnemy(a.copyWith(currentHealth: 1));
      await setRage(50);
      await cast('warrior-4-bloodstorm', who, targets: const [a, c]);
      expect(await frenzy(), 2);
    });

    test('Onslaught strikes each Open enemy harder than the last', () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-4-onslaught']);
      await setRage(40);
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      expect(
          (await cast('warrior-4-onslaught', who, targets: const [a, b, c]))
              .blockReason,
          SkillCastBlockReason.gate);
      await combat.statusEffectService.setMarker(c.id, CombatMarkerType.open);
      expect(
          (await cast('warrior-4-onslaught', who, targets: const [a, b, c]))
              .wasCast,
          isTrue);
      final attack = stats(who).attackPowerFor(SkillDamageType.physical);
      expect(await lost(a), (attack * 2.0 * 1.5).round());
      expect(await lost(c), (attack * 2.4 * 1.5).round());
      expect(await lost(b), 0);
      expect(
          await combat.statusEffectService
              .hasMarker(a.id, CombatMarkerType.open),
          isFalse);
    });

    test('Pincer also hits enemies that aren\'t Open', () async {
      final who = owning(['warrior-2-battle_sense', 'warrior-4-onslaught'],
          mastered: {'warrior-4-onslaught'}, tokens: 3);
      await setRage(40);
      await combat.statusEffectService.setMarker(a.id, CombatMarkerType.open);
      await combat.statusEffectService.setMarker(b.id, CombatMarkerType.open);
      await cast('warrior-4-onslaught', who, targets: const [a, b, c]);
      final attack = stats(who).attackPowerFor(SkillDamageType.physical);
      expect(await lost(c), (attack * 2.0).round());
    });
  });
}
