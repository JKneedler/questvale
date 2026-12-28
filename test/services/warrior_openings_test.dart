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
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/skills/battle_sense.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Warrior Openings, the counter bonus, Low-Health Damage % and the
// retaliation framework (vault: Warrior skill tree, "Openings").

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

  test('Battle Sense: Tier 2 passive, counter bonus +30% → +50%', () {
    final data = gameData.getSkillDataById(BattleSense.skillId);
    expect(data.characterClass, CharacterClass.warrior);
    expect(data.tier, 2);
    expect(data.type, SkillType.passive);
    final effect = data.statModifierEffects.single;
    expect(effect.statModifierType, StatModifierType.counterDamage);
    expect(effect.valueAtLevel(1), closeTo(0.3, 1e-9));
    expect(effect.valueAtLevel(5), closeTo(0.5, 1e-9));
  });

  test('Low-Health Damage % applies below half HP only', () {
    PlayerStatModifierStats withLowHealth(double v) =>
        PlayerStatModifierStats.fromStatModifiers(const [], passiveModifiers: [
          PassiveStatModifier(type: StatModifierType.lowHealthDamage, value: v)
        ]);
    final stats = withLowHealth(0.2);
    expect(CombatService.lowHealthLine(49, 100, stats), 0.2);
    expect(CombatService.lowHealthLine(50, 100, stats), 0);
    expect(CombatService.lowHealthLine(10, 100, withLowHealth(0)), 0);
  });

  group('in a fight', () {
    late Database db;
    late CharacterRepository characters;
    late EnemyRepository enemies;
    late ScheduledTimerRepository timers;
    late CombatService combat;
    late Character warrior;
    const dummy = Enemy(
        id: 'd1',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 0);
    const armored = Enemy(
        id: 'd2',
        enemyDataId: 'armored-dummy',
        encounterId: 'enc',
        currentHealth: 1000000,
        position: 1);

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
      warrior =
          await characters.updateCharacter(warrior.copyWith(actionPoints: 30));
      await enemies.insertEnemy(dummy);
      await enemies.insertEnemy(armored);
    });

    tearDown(() => db.close());

    List<CharacterSkill> withBattleSense(Character c) => [
          ...c.skills,
          CharacterSkill(
              id: 'bs',
              characterId: c.id,
              skillId: BattleSense.skillId,
              level: 5),
        ];

    PlayerCombatStats stats(Character c,
            {List<PassiveStatModifier> extra = const []}) =>
        PlayerCombatStats(
            playerLevel: c.level,
            characterClass: c.characterClass,
            equipments: c.equippedEquipmentList,
            passiveModifiers: [...skills.passiveModifiersFor(c), ...extra]);

    Future<Character> current() => characters.getCharacterById(warrior.id);

    Future<SkillCastResult> cast(String id, Character who,
        {List<Enemy> targets = const [dummy],
        List<PassiveStatModifier> extra = const []}) async {
      final now = await current();
      final caster = now.copyWith(skills: who.skills);
      final s = stats(caster, extra: extra);
      await timers.deleteSkillCooldownsForCharacter(warrior.id);
      return combat.castSkill(
          skill: skills.getSkillById(id, level: 5),
          character: caster,
          playerCombatStats: s,
          targets: targets,
          encounterId: 'enc',
          hooks: skills.combatHooksFor(caster, s));
    }

    Future<int> lost(Enemy e) async =>
        e.currentHealth - (await enemies.getEnemyById(e.id)).currentHealth;

    Future<bool> isOpen(Enemy e) async =>
        await combat.statusEffectService
            .getMarker(e.id, CombatMarkerType.open) !=
        null;

    Future<void> hit(Character who, Enemy attacker) async {
      await skills.combatHooksFor(who, stats(who)).onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: attacker,
              character: who,
              encounterId: 'enc',
              rawDamage: 5,
              damageTaken: 5));
    }

    test('without Battle Sense a hit leaves no Opening', () async {
      await hit(warrior, dummy);
      expect(await isOpen(dummy), isFalse);
    });

    test('a hit leaves the attacker Open; the next cast hit spends it',
        () async {
      final sense = warrior.copyWith(skills: withBattleSense(warrior));
      await hit(sense, dummy);
      expect(await isOpen(dummy), isTrue);

      final attack = stats(sense).attackPowerFor(SkillDamageType.physical);
      await cast('warrior-1-heavy_blow', sense);
      // Heavy Blow Lv5 300%, × 1.5 for Battle Sense Lv5.
      expect(await lost(dummy), (attack * 3.0 * 1.5).round());
      expect(await isOpen(dummy), isFalse);

      // Spent: the next hit is plain.
      final before = await lost(dummy);
      await cast('warrior-1-heavy_blow', sense);
      expect(await lost(dummy) - before, (attack * 3.0).round());
    });

    test('Slash, the basic attack, never spends an Opening', () async {
      final sense = warrior.copyWith(skills: withBattleSense(warrior));
      await hit(sense, dummy);
      final attack = stats(sense).attackPowerFor(SkillDamageType.physical);
      await cast('warrior-1-slash', sense);
      expect(await lost(dummy), attack.round());
      expect(await isOpen(dummy), isTrue);
    });

    test('gear Counter Damage % adds to the counter bonus', () async {
      final sense = warrior.copyWith(skills: withBattleSense(warrior));
      await hit(sense, dummy);
      const counter =
          PassiveStatModifier(type: StatModifierType.counterDamage, value: 0.2);
      final attack = stats(sense, extra: const [counter])
          .attackPowerFor(SkillDamageType.physical);
      await cast('warrior-1-heavy_blow', sense, extra: const [counter]);
      expect(await lost(dummy), (attack * 3.0 * 1.7).round());
    });

    test('an Opening survives casts on other enemies', () async {
      final sense = warrior.copyWith(skills: withBattleSense(warrior));
      await hit(sense, dummy);
      await cast('warrior-1-heavy_blow', sense, targets: const [armored]);
      expect(await isOpen(dummy), isTrue);
    });

    test('Low-Health Damage % joins the +% pool below half HP', () async {
      const low = PassiveStatModifier(
          type: StatModifierType.lowHealthDamage, value: 0.2);
      final s = stats(warrior, extra: const [low]);
      await characters.updateCharacter(
          (await current()).copyWith(currentHealth: s.maxHealth ~/ 2 - 1));
      await cast('warrior-1-heavy_blow', warrior, extra: const [low]);
      expect(
          await lost(dummy),
          (s.attackPowerWith(DamageType.physical, extraLines: [0.2]) * 3.0)
              .round());
    });

    test('strikeBack: Physical, ignores Armor, gets the pool, never counters',
        () async {
      final sense = warrior.copyWith(skills: withBattleSense(warrior));
      await hit(sense, armored);
      final hooks =
          skills.combatHooksFor(sense, stats(sense)) as WarriorCombatHooks;
      final result = await hooks.strikeBack(combat,
          targetId: armored.id, raw: 40, currentHealth: sense.currentHealth);
      // 120 Armor would cut a cast hit; a strike-back takes it whole.
      expect(result.damageDone, 40);
      expect(result.isCrit, isFalse);
      expect(result.countered, isFalse);
      // Self-firing damage never spends Openings.
      expect(await isOpen(armored), isTrue);
    });

    group('Open lasts until the enemy attacks again', () {
      const jab = EnemyAttackData(
          name: 'Jab',
          damage: 5,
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

      Future<void> attackNow(
          EnemyAttackSchedulingService engine, Character who) async {
        final encounter = Encounter(
            id: 'enc',
            encounterType: EncounterType.genericCombat,
            questId: 'q',
            createdAt: Clock.now(),
            enemies: [await enemies.getEnemyById(dummy.id)]);
        await engine.scheduleNextMove(
            enemy: dummy, enemyData: sparring, encounter: encounter);
        await engine.forceAttackNow(dummy.id);
        final s = stats(who);
        await engine.reconcile(
            encounter: encounter,
            character: await current(),
            playerCombatStats: s,
            enemyDataFor: (_) => sparring,
            hooks: skills.combatHooksFor(who, s));
      }

      test('a hit replaces the old Opening with a new one', () async {
        final sense = warrior.copyWith(skills: withBattleSense(warrior));
        final engine = EnemyAttackSchedulingService(db: db);
        await attackNow(engine, sense);
        expect(await isOpen(dummy), isTrue);
        // A second attack: still exactly one Opening.
        await attackNow(engine, sense);
        final marker = await combat.statusEffectService
            .getMarker(dummy.id, CombatMarkerType.open);
        expect(marker!.stacks, 1);
      });

      test('a miss clears the Opening and leaves none', () async {
        final sense = warrior.copyWith(skills: withBattleSense(warrior));
        await combat.statusEffectService
            .setMarker(dummy.id, CombatMarkerType.open);
        final engine = EnemyAttackSchedulingService(
            db: db, decideAttack: (_, __) async => EnemyAttackOutcome.missed);
        await attackNow(engine, sense);
        expect(await isOpen(dummy), isFalse);
      });
    });
  });
}
