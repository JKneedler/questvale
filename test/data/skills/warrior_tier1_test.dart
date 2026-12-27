import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/battle_hardened.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Warrior Tier 1 (vault: Warrior skill tree, "Tier 1 — Recruit").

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

  late GameData gameData;
  late SkillService skills;
  setUpAll(() async {
    gameData = await GameData.load();
    skills = SkillService(gameData: gameData);
  });

  SkillData data(String id) => gameData.getSkillDataById(id);

  group('Tier 1 data', () {
    test('Slash plus 5 actives and 2 passives, all at Tier 1', () {
      final tier1 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.warrior)
          .where((s) => s.tier == 1)
          .toList();
      expect(tier1.where((s) => s.type == SkillType.active), hasLength(6));
      expect(tier1.where((s) => s.type == SkillType.passive), hasLength(2));
    });

    test('costs, cooldowns and Rage prices follow the vault table', () {
      expect([
        data('warrior-1-provoke').apCost,
        data('warrior-1-provoke').cooldown
      ], [
        1,
        2
      ]);
      expect(data('warrior-1-provoke').rageCost.isNone, isTrue);
      expect(data('warrior-1-heavy_blow').rageCost.isNone, isTrue);
      expect(data('warrior-1-brace').rageCost.isNone, isTrue);
      expect(data('warrior-1-reckless_swing').rageCost.amount, 30);
      expect(data('warrior-1-war_cry').rageCost.amount, 10);
      expect([
        data('warrior-1-war_cry').apCost,
        data('warrior-1-war_cry').cooldown
      ], [
        1,
        12
      ]);
    });

    test('Lv1 → Lv5 numbers', () {
      double dmg(String id, int level) =>
          data(id).damageEffect!.valueAtLevel(level);
      expect([dmg('warrior-1-heavy_blow', 1), dmg('warrior-1-heavy_blow', 5)],
          [1.5, 3.0]);
      expect([
        dmg('warrior-1-reckless_swing', 1),
        dmg('warrior-1-reckless_swing', 5)
      ], [
        2.0,
        3.5
      ]);
      final shield = data('warrior-1-brace').shieldEffect!;
      expect(shield.valueAtLevel(1), closeTo(0.15, 1e-9));
      expect(shield.valueAtLevel(5), closeTo(0.35, 1e-9));
      final cry =
          data('warrior-1-war_cry').statusMagnitude(StatusEffectType.warCry)!;
      expect(cry.valueAtLevel(1), closeTo(0.2, 1e-9));
      expect(cry.valueAtLevel(5), closeTo(0.4, 1e-9));
      final hot = data('warrior-1-hot_blooded').statModifierEffects.single;
      expect(hot.statModifierType, StatModifierType.rageGain);
      expect(hot.valueAtLevel(5), closeTo(0.3, 1e-9));
    });

    test('Battle-Hardened grows Shield strength and lifesteal', () {
      final passive = skills.getPassiveSkillById('warrior-1-battle_hardened',
          level: 5) as BattleHardened;
      final mods = {for (final m in passive.statModifiers()) m.type: m.value};
      expect(mods[StatModifierType.shieldStrength], closeTo(0.25, 1e-9));
      expect(mods[StatModifierType.lifeSteal], closeTo(0.05, 1e-9));
      expect(passive.description, contains('25%'));
      expect(passive.description, contains('5%'));
    });

    test('new enum values are appended (saved by index)', () {
      expect(StatusEffectType.warCry.index, 13);
      expect(StatusEffectType.braced.index, 14);
      expect(StatusEffectType.warCry.isSelfBuff, isTrue);
      expect(StatusEffectType.braced.isSelfBuff, isTrue);
      expect(StatModifierType.rageGain.index, 39);
      expect(StatModifierType.rageGain.equipmentTierValue(3), 0);
    });

    test('Rage multipliers add up: Hot-Blooded and Brace', () {
      expect(WarriorCombatHooks.hitMultiplier(), 1);
      expect(WarriorCombatHooks.hitMultiplier(onBracedShield: true), 1.25);
      expect(
          WarriorCombatHooks.hitMultiplier(
              hotBlooded: 0.3, onBracedShield: true),
          closeTo(1.55, 1e-9));
    });
  });

  group('casting', () {
    late Database db;
    late CharacterRepository characters;
    late EnemyRepository enemies;
    late ScheduledTimerRepository timers;
    late CombatService combat;
    late Character warrior;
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
      timers = ScheduledTimerRepository(db: db);
      combat = CombatService(db: db, random: _NoRolls());
      warrior = await CharacterCreationService(db: db)
          .create(name: 'Grim', characterClass: CharacterClass.warrior);
      warrior =
          await characters.updateCharacter(warrior.copyWith(actionPoints: 30));
      await enemies.insertEnemy(dummy);
    });

    tearDown(() => db.close());

    PlayerCombatStats stats(Character c, {List<CharacterSkill>? owned}) =>
        PlayerCombatStats(
            playerLevel: c.level,
            characterClass: c.characterClass,
            equipments: c.equippedEquipmentList,
            passiveModifiers: skills
                .passiveModifiersFor(c.copyWith(skills: owned ?? c.skills)));

    Future<SkillCastResult> cast(String id,
        {List<Enemy> targets = const [dummy], int level = 5}) async {
      final current = await characters.getCharacterById(warrior.id);
      return combat.castSkill(
          skill: skills.getSkillById(id, level: level),
          character: current,
          playerCombatStats: stats(current),
          targets: targets,
          encounterId: 'enc');
    }

    Future<int> dummyLost() async =>
        dummy.currentHealth -
        (await enemies.getEnemyById(dummy.id)).currentHealth;

    test('Provoke pulls the next attack to about 5 minutes', () async {
      final now = Clock.now();
      await timers.insertTimer(ScheduledTimer(
        id: 'move',
        ownerId: dummy.id,
        encounterId: 'enc',
        kind: ScheduledTimerKind.enemyMove,
        payload: 'Jab',
        remainingWorkMs: const Duration(hours: 5).inMilliseconds,
        segmentStartedAt: now,
        currentRate: 1,
        nextTriggerAt: now.add(const Duration(hours: 5)),
      ));
      expect((await cast('warrior-1-provoke')).wasCast, isTrue);
      final timer =
          await timers.getTimerForOwner(dummy.id, ScheduledTimerKind.enemyMove);
      final left = timer!.nextTriggerAt.difference(Clock.now());
      expect(left.inMinutes, inInclusiveRange(4, 5));
      expect(await dummyLost(), 0);
    });

    test('Heavy Blow hits for 300% at Lv5', () async {
      final attack = stats(warrior).attackPowerFor(SkillDamageType.physical);
      await cast('warrior-1-heavy_blow');
      expect(await dummyLost(), (attack * 3.0).round());
    });

    test('War Cry adds its +% to every hit for 12h', () async {
      final attack = stats(warrior).attackPowerFor(SkillDamageType.physical);
      await characters
          .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: 10));
      expect(
          (await cast('warrior-1-war_cry', targets: const [])).wasCast, isTrue);
      expect((await characters.getWarriorRage(warrior.id)).rage, 0);
      final buff = await combat.statusEffectService.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.warCry);
      expect(buff!.magnitude, closeTo(0.4, 1e-9));
      await cast('warrior-1-heavy_blow');
      expect(await dummyLost(), (attack * 1.4 * 3.0).round());
    });

    test('Reckless Swing spends 30 Rage and heals 25% of its damage', () async {
      await characters
          .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: 40));
      await characters.updateCharacter(
          (await characters.getCharacterById(warrior.id))
              .copyWith(currentHealth: 10));
      expect((await cast('warrior-1-reckless_swing')).wasCast, isTrue);
      final dealt = await dummyLost();
      expect((await characters.getWarriorRage(warrior.id)).rage, 10);
      expect((await characters.getCharacterById(warrior.id)).currentHealth,
          10 + (dealt * 0.25).round());
    });

    test('Brace shields and marks the shield; hits on it give +25% Rage',
        () async {
      expect(
          (await cast('warrior-1-brace', targets: const [])).wasCast, isTrue);
      final statuses = combat.statusEffectService;
      final shield = await statuses.statusEffectRepository
          .getInstance(warrior.id, StatusEffectType.shield);
      expect(shield!.magnitude,
          BaseActiveSkill.shieldAmount(0.35, stats(warrior)));
      expect(
          await statuses.statusEffectRepository
              .getInstance(warrior.id, StatusEffectType.braced),
          isNotNull);

      final hooks = skills.combatHooksFor(warrior, stats(warrior));
      // The preview counts the shield too.
      expect(
          await hooks.resourcePreviewForAttack(statuses, warrior.id, 12), 38);
      // A hit that lands on the shield: 30 × 1.25.
      await hooks.onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: dummy,
              character: warrior,
              encounterId: 'enc',
              rawDamage: 12,
              shieldAbsorbed: 12));
      expect((await characters.getWarriorRage(warrior.id)).rage, 38);
      // The shield breaks: Braced ends with it.
      await hooks.onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: dummy,
              character: warrior,
              encounterId: 'enc',
              rawDamage: 12,
              shieldAbsorbed: 5,
              shieldBroke: true));
      expect(
          await statuses.statusEffectRepository
              .getInstance(warrior.id, StatusEffectType.braced),
          isNull);
      // Unshielded hits give the plain amount.
      // The second hit still landed on the shield before it broke: 38.
      expect((await characters.getWarriorRage(warrior.id)).rage, 76);
      await characters
          .updateWarriorRage(WarriorRage(characterId: warrior.id, rage: 0));
      const before = 0;
      await hooks.onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: dummy,
              character: warrior,
              encounterId: 'enc',
              rawDamage: 12,
              damageTaken: 12));
      expect((await characters.getWarriorRage(warrior.id)).rage, before + 30);
    });

    test('Hot-Blooded gives more Rage from hits and ticks', () async {
      final owned = [
        ...warrior.skills,
        CharacterSkill(
            id: 'hb',
            characterId: warrior.id,
            skillId: 'warrior-1-hot_blooded',
            level: 5),
      ];
      final hot = warrior.copyWith(skills: owned);
      final ClassCombatHooks hooks =
          skills.combatHooksFor(hot, stats(hot, owned: owned));
      await hooks.onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: dummy,
              character: hot,
              encounterId: 'enc',
              rawDamage: 12));
      expect((await characters.getWarriorRage(warrior.id)).rage, 39);
      await hooks.onPlayerDotTick(combat.statusEffectService, warrior.id, 4);
      // 10 × 1.3.
      expect((await characters.getWarriorRage(warrior.id)).rage, 52);
    });
  });
}
