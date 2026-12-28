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
import 'package:questvale/data/skills/eviscerate.dart';
import 'package:questvale/data/skills/spring.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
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

// Rogue Tier 3 and its Masteries (vault: Rogue skill tree, "Tier 3 —
// Nightblade", Tier 3 Masteries).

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

  group('Tier 3 data', () {
    test('5 actives and 3 passives at Tier 3', () {
      final tier3 = gameData.skills
          .where((s) => s.characterClass == CharacterClass.rogue)
          .where((s) => s.tier == 3)
          .toList();
      expect(tier3.where((s) => s.type == SkillType.active), hasLength(5));
      expect(tier3.where((s) => s.type == SkillType.passive), hasLength(3));
      for (final s in tier3.where((s) => s.type == SkillType.active)) {
        expect(s.masteryName, isNotNull, reason: s.id);
        expect(s.masteryDescription, isNotNull, reason: s.id);
      }
    });

    test('kinds, gates and attacks', () {
      expect(data(Eviscerate.skillId).category, SkillCategory.ambush);
      expect(data(Eviscerate.skillId).shadowCost.minimum, 40);
      expect(data(Eviscerate.skillId).gate, SkillGate.exposedTarget);
      expect(data('rogue-3-fester').gate, SkillGate.fivePoisonTarget);
      expect(data('rogue-3-backfire').category, SkillCategory.trick);
      expect(data(Spring.skillId).gate, SkillGate.riggedTarget);
      // Spring isn't an attack: it doesn't pause the refill.
      expect(data(Spring.skillId).isAttack, isFalse);
      expect(data('rogue-3-corrode').isAttack, isTrue);
    });

    test('appended enum values', () {
      expect(SkillGate.exposedTarget.index, 5);
      expect(SkillGate.fivePoisonTarget.index, 6);
      expect(SkillGate.riggedTarget.index, 7);
      expect(CombatMarkerType.festering.index, 17);
      expect(CombatMarkerType.sprung.index, 18);
      expect(StatModifierType.unseen.index, 58);
      expect(StatModifierType.exposedDurationBonus.index, 59);
      expect(StatModifierType.dirtyFighting.index, 60);
      expect(RogueTrick.backfire.code, 4);
    });

    test('a Rigged marker carries its trick and an extra', () {
      final stacks = RogueTrick.mirror.stacksWith(extra: 75);
      expect(RogueTrick.fromStacks(stacks), RogueTrick.mirror);
      expect(RogueTrick.extraOf(stacks), 75);
      expect(RogueTrick.extraOf(RogueTrick.tripwire.code), 0);
      expect(stacks <= CombatMarkerType.rigged.maxStacks, isTrue);
    });

    test('Lethality: +25% crit damage and +2h Exposed at Lv5', () {
      final base = PlayerCombatStats(
          playerLevel: 40,
          characterClass: CharacterClass.rogue,
          equipments: const []);
      final lethal = PlayerCombatStats(
          playerLevel: 40,
          characterClass: CharacterClass.rogue,
          equipments: const [],
          passiveModifiers: skills
              .getPassiveSkillById('rogue-3-lethality', level: 5)
              .statModifiers());
      expect(lethal.critDamage - base.critDamage, closeTo(0.25, 1e-9));
      expect(lethal.exposedDurationBonus, const Duration(hours: 2));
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

    Future<SkillCastResult> castOn(String id, Character who, Enemy target) =>
        cast(id, who, targets: [target]);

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
            applicationDuration: const Duration(hours: 1));

    group('Eviscerate', () {
      test('needs an Exposed target, refused before AP is spent', () async {
        final who = owning([Eviscerate.skillId]);
        expect(await castOn(Eviscerate.skillId, who, a), SkillCastResult.gated);
        expect((await current(who)).actionPoints, 30);
      });

      test('always crits and ignores 50% of Armor', () async {
        const armored = Enemy(
            id: 'arm',
            enemyDataId: 'armored-dummy',
            encounterId: 'enc',
            currentHealth: 1000000,
            position: 2);
        await enemies.insertEnemy(armored);
        final who = owning([Eviscerate.skillId]);
        await expose(a);
        await expose(armored);
        await castOn(Eviscerate.skillId, who, a);
        final plain = await lost(a);
        expect(plain, closeTo(attack() * 4.0 * BASE_CRIT_DAMAGE_MULTIPLIER, 1));
        expect((await shadow()).value, 0);
        await setShadow(100);
        await cooldownsOff();
        await castOn(Eviscerate.skillId, who, armored);
        // 120 Armor at K 40: 75% mitigation; halved, 60 / 100 = 60%.
        expect(await lost(armored), closeTo(plain * 0.4, 2));
      });

      test('Shadow Pierce: a kill passes half the overkill on', () async {
        final who =
            owning([Eviscerate.skillId], mastered: {Eviscerate.skillId});
        await expose(a);
        await setHealth(a, 1);
        await castOn(Eviscerate.skillId, who, a);
        final hit = (attack() * 4.0 * BASE_CRIT_DAMAGE_MULTIPLIER).round();
        expect(await lost(b), closeTo((hit - 1) * 0.5, 1));
      });

      test('no Shadow Pierce without the Mastery', () async {
        final who = owning([Eviscerate.skillId]);
        await expose(a);
        await setHealth(a, 1);
        await castOn(Eviscerate.skillId, who, a);
        expect(await lost(b), 0);
      });
    });

    group('Fester', () {
      test('needs 5 Poison stacks', () async {
        final who = owning(['rogue-3-fester']);
        await poisonWith(a, 4);
        expect(await castOn('rogue-3-fester', who, a), SkillCastResult.gated);
      });

      test('doubles the Poison weakening for its full duration', () async {
        final who = owning(['rogue-3-fester']);
        await poisonWith(a, 5);
        final before = await combat.statusEffectService
            .damageReductionSources(attackerId: a.id, defenderId: rogue.id);
        expect(before.single, closeTo(0.1, 1e-9));
        expect((await castOn('rogue-3-fester', who, a)).wasCast, isTrue);
        expect(await lost(a), greaterThan(0));
        final after = await combat.statusEffectService
            .damageReductionSources(attackerId: a.id, defenderId: rogue.id);
        expect(after.single, closeTo(0.2, 1e-9));
        final marker = await combat.statusEffectService
            .getMarker(a.id, CombatMarkerType.festering);
        expect(marker!.stacks, 6);
        // It ends with the Poison's full duration.
        expect(
            await combat.statusEffectService.isFestering(a.id,
                now: Clock.now().add(const Duration(hours: 7))),
            isFalse);
        expect(
            await combat.statusEffectService.statusEffectRepository
                .getInstance(a.id, StatusEffectType.weaknessPhysical),
            isNull);
      });

      test('Wither: 2% Armor per Poison stack while Festering', () async {
        final who = owning(['rogue-3-fester'], mastered: {'rogue-3-fester'});
        await poisonWith(a, 5);
        await castOn('rogue-3-fester', who, a);
        final wither = await combat.statusEffectService.statusEffectRepository
            .getInstance(a.id, StatusEffectType.weaknessPhysical);
        expect(wither!.magnitude, closeTo(0.1, 1e-9));
      });
    });

    group('Corrode', () {
      test('2 Poison stacks and 40% Poison Weakness at Lv5', () async {
        final who = owning(['rogue-3-corrode']);
        expect((await castOn('rogue-3-corrode', who, a)).wasCast, isTrue);
        expect(await poison(a), 2);
        final weakness = await combat.statusEffectService.statusEffectRepository
            .getInstance(a.id, StatusEffectType.weaknessPoison);
        expect(weakness!.magnitude, closeTo(0.4, 1e-9));
        expect(
            await combat.statusEffectService.statusEffectRepository
                .getInstance(b.id, StatusEffectType.weaknessPoison),
            isNull);
      });

      test('Eat Through: the Weakness spreads to every Poisoned enemy',
          () async {
        final who = owning(['rogue-3-corrode'], mastered: {'rogue-3-corrode'});
        await poisonWith(b, 1);
        await castOn('rogue-3-corrode', who, a);
        final weakness = await combat.statusEffectService.statusEffectRepository
            .getInstance(b.id, StatusEffectType.weaknessPoison);
        expect(weakness!.magnitude, closeTo(0.4, 1e-9));
      });
    });

    group('Backfire', () {
      test('the attack hits the attacker itself, +25 Shadow', () async {
        final who = owning(['rogue-3-backfire']);
        expect((await castOn('rogue-3-backfire', who, a)).wasCast, isTrue);
        // Rigging isn't an attack.
        expect((await shadow()).lastAttackAt, isNull);
        await setShadow(50);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(a), 10);
        expect(await lost(b), 0);
        expect((await shadow()).value, 75);
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
      });

      test('works on a lone enemy', () async {
        final who = owning(['rogue-3-backfire']);
        await setHealth(b, 0);
        await castOn('rogue-3-backfire', who, a);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(a), 10);
      });

      test('Double Cross: left rigged with a free Tripwire', () async {
        final who = owning(['rogue-3-backfire', Tripwire.skillId],
            mastered: {'rogue-3-backfire'});
        await castOn('rogue-3-backfire', who, a);
        await attackBy(who, a);
        expect(await combat.statusEffectService.riggedTrick(a.id),
            RogueTrick.tripwire);
        // No tokens: no bonus yet.
        final marker = await combat.statusEffectService
            .getMarker(a.id, CombatMarkerType.rigged);
        expect(RogueTrick.extraOf(marker!.stacks), 0);
      });
    });

    group('Spring', () {
      test('needs a Rigged target', () async {
        final who = owning([Spring.skillId]);
        expect(await castOn(Spring.skillId, who, a), SkillCastResult.gated);
      });

      test('sets a Tripwire off now at 75%, +25 Shadow, no lurk', () async {
        final who = owning([Spring.skillId, Tripwire.skillId]);
        await castOn(Tripwire.skillId, who, a);
        await setShadow(50);
        expect((await castOn(Spring.skillId, who, a)).wasCast, isTrue);
        final hooks = hooksFor(await current(who)) as RogueCombatHooks;
        expect(await lost(a),
            closeTo(hooks.springDamage(RogueTrick.tripwire) * 0.75, 1));
        expect(await combat.statusEffectService.riggedTrick(a.id), isNull);
        final bar = await shadow();
        expect(bar.value, 75);
        expect(bar.lastAttackAt, isNull);
      });

      test('a Mirror lashes out at 75% of its size', () async {
        final who = owning([Spring.skillId, 'rogue-2-mirror']);
        await castOn('rogue-2-mirror', who, a);
        await castOn(Spring.skillId, who, a);
        final marker = await combat.statusEffectService
            .getMarker(a.id, CombatMarkerType.rigged);
        expect(RogueTrick.fromStacks(marker!.stacks), RogueTrick.mirror);
        expect(RogueTrick.extraOf(marker.stacks), 75);
        await setShadow(50);
        expect(await attackBy(who, a), EnemyAttackOutcome.redirected);
        expect(await lost(b), closeTo(7.5, 0.5));
        expect((await shadow()).value, 75);
      });

      test('Hair Trigger: every Rigged enemy at once', () async {
        final who = owning([Spring.skillId, Tripwire.skillId, 'rogue-2-snare'],
            mastered: {Spring.skillId});
        await castOn(Tripwire.skillId, who, a);
        await castOn('rogue-2-snare', who, b);
        await setShadow(0);
        await castOn(Spring.skillId, who, a);
        expect(await lost(a), greaterThan(0));
        expect(await exposed(b), isTrue);
        expect((await shadow()).value, 50);
      });
    });

    group('passives', () {
      test('Unseen: hitting a just-sprung enemy keeps the lurk', () async {
        final who = owning([
          Spring.skillId,
          Tripwire.skillId,
          'rogue-1-precise_strike',
          'rogue-3-unseen'
        ]);
        await castOn(Tripwire.skillId, who, a);
        await castOn(Spring.skillId, who, a);
        await castOn('rogue-1-precise_strike', who, a);
        expect((await shadow()).lastAttackAt, isNull);
        // b's trick never sprang: hitting it restarts the lurk.
        await cooldownsOff();
        await castOn('rogue-1-precise_strike', who, b);
        expect((await shadow()).lastAttackAt, isNotNull);
      });

      test('without Unseen the hit restarts the lurk', () async {
        final who = owning(
            [Spring.skillId, Tripwire.skillId, 'rogue-1-precise_strike']);
        await castOn(Tripwire.skillId, who, a);
        await castOn(Spring.skillId, who, a);
        await castOn('rogue-1-precise_strike', who, a);
        expect((await shadow()).lastAttackAt, isNotNull);
      });

      test('Unseen\'s window is 2h', () async {
        await RogueCombatHooks.markSprung(combat.statusEffectService, a.id,
            now: Clock.now().subtract(const Duration(hours: 2, minutes: 1)));
        expect(
            await RogueCombatHooks.recentlySprung(
                combat.statusEffectService, a.id),
            isFalse);
      });

      test('Dirty Fighting: +2 stacks on an Exposed or Rigged enemy', () async {
        final who = owning(['rogue-1-envenom', 'rogue-3-dirty_fighting']);
        await castOn('rogue-1-envenom', who, a);
        expect(await poison(a), 4);
        await expose(b);
        await cooldownsOff();
        await castOn('rogue-1-envenom', who, b);
        expect(await poison(b), 6);
      });

      test('Lethality: the Rogue\'s Exposed lasts 2h longer', () async {
        final who = owning(['rogue-2-snare', 'rogue-3-lethality']);
        await castOn('rogue-2-snare', who, a);
        await hitBy(who, a);
        expect(await exposed(a), isTrue);
        final timer = await combat.statusEffectService.scheduledTimerRepository
            .getTimerForOwner(
                StatusEffectService.timerOwnerId(
                    a.id, StatusEffectType.exposed),
                ScheduledTimerKind.statusEffectExpiry);
        // Snare's 8h + Lethality's 2h.
        expect(timer!.nextTriggerAt.difference(Clock.now()).inMinutes,
            closeTo(600, 2));
      });
    });
  });
}
