import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_event_repository.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Combat events (vault: Combat Feedback, "Combat Events"): the recorder,
// the table's retention, and that each class's fights record what they do.

// Never crits, never blocks.
class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

Future<Database> _openDb() =>
    databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: QuestvaleDB.version,
          singleInstance: false,
          onCreate: (db, _) => QuestvaleDB.createTables(db),
        ));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  tearDown(() {
    CombatEvents.clear();
    CombatEvents.characterId = null;
  });

  group('recorder', () {
    test('drops events with no active character', () {
      CombatEvents.damage(
          cause: CombatEventCause.cast, targetId: 'e', amount: 5);
      expect(CombatEvents.pending, isEmpty);
    });

    test('stamps the character and the reconcile time', () {
      CombatEvents.characterId = 'c';
      final due = DateTime(2026, 1, 1, 3);
      CombatEvents.eventTime = due;
      CombatEvents.damage(
          cause: CombatEventCause.tick,
          targetId: 'e',
          amount: 7,
          crit: true,
          killed: true);
      final event = CombatEvents.pending.single;
      expect(event.characterId, 'c');
      expect(event.at, due);
      expect(event.isCrit, isTrue);
      expect(event.killed, isTrue);
      expect(event.blocked, isFalse);
    });

    test('a zero resource change is not an event', () {
      CombatEvents.characterId = 'c';
      CombatEvents.resource(CombatResource.rage, 0);
      expect(CombatEvents.pending, isEmpty);
    });

    test('off: nothing is recorded', () {
      CombatEvents.characterId = 'c';
      CombatEvents.enabled = false;
      CombatEvents.resource(CombatResource.rage, 5);
      CombatEvents.enabled = true;
      expect(CombatEvents.pending, isEmpty);
    });
  });

  group('table', () {
    late Database db;
    late CombatEventRepository repo;
    setUp(() async {
      db = await _openDb();
      repo = CombatEventRepository(db: db);
      CombatEvents.characterId = 'c';
    });
    tearDown(() => db.close());

    test('flush saves in order with ids, and round-trips', () async {
      CombatEvents.damage(
          cause: CombatEventCause.enemyAttack,
          actorId: 'e',
          targetId: 'c',
          amount: 12,
          absorbed: 3,
          damageType: DamageType.fire,
          blocked: true);
      CombatEvents.resource(CombatResource.shadow, 25);
      final saved = await CombatEvents.flush(db);
      expect(CombatEvents.pending, isEmpty);
      expect(saved.map((e) => e.id), everyElement(isNotNull));
      final read = await repo.eventsFor('c');
      expect(read, saved);
      expect(read.first.damageType, DamageType.fire.index);
      expect(read.first.absorbed, 3);
      expect(read.first.blocked, isTrue);
      expect(read.last.kind, CombatEventKind.resource);
      expect(read.last.detail, CombatResource.shadow.index);
    });

    test('a fight keeps only its newest 300', () async {
      for (var i = 0; i < CombatEventRepository.maxPerFight + 20; i++) {
        CombatEvents.damage(
            cause: CombatEventCause.tick, targetId: 'e', amount: i);
      }
      await CombatEvents.flush(db);
      final read = await repo.eventsFor('c');
      expect(read.length, CombatEventRepository.maxPerFight);
      expect(read.first.amount, 20);
    });

    test('seen, and deleting one character leaves another', () async {
      CombatEvents.damage(
          cause: CombatEventCause.tick, targetId: 'e', amount: 1);
      CombatEvents.characterId = 'other';
      CombatEvents.damage(
          cause: CombatEventCause.tick, targetId: 'e', amount: 1);
      final saved = await CombatEvents.flush(db);
      await repo.markSeen('c', upToId: saved.first.id);
      expect(await repo.eventsFor('c', unseenOnly: true), isEmpty);
      expect((await repo.eventsFor('other', unseenOnly: true)).length, 1);
      await repo.deleteFor('c');
      expect(await repo.eventsFor('c'), isEmpty);
      expect((await repo.eventsFor('other')).length, 1);
    });
  });

  test('v34 adds the CombatEvents table, and is safe to run twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await QuestvaleDB.migrateCombatEvents(db);
    await QuestvaleDB.migrateCombatEvents(db);
    expect(await db.query(CombatEvent.tableName), isEmpty);
    await db.close();
  });

  group('in a fight', () {
    late GameData gameData;
    late SkillService skills;
    late QuestZone grounds;
    setUpAll(() async {
      gameData = await GameData.load();
      skills = SkillService(gameData: gameData);
      grounds = gameData.zoneById('training-grounds')!;
    });

    late Database db;
    late CharacterRepository characters;
    late EnemyRepository enemies;
    late CombatService combat;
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
        damageType: DamageType.fire,
        cooldown: 1,
        weight: 1);

    setUp(() async {
      db = await _openDb();
      characters = CharacterRepository(db: db);
      enemies = EnemyRepository(db: db);
      combat = CombatService(db: db, questZone: grounds, random: _NoRolls());
      await enemies.insertEnemy(a);
      await enemies.insertEnemy(b);
    });
    tearDown(() => db.close());

    Future<Character> make(CharacterClass c, List<String> skillIds) async {
      var made = await CharacterCreationService(db: db)
          .create(name: 'Tester', characterClass: c);
      made = await characters.updateCharacter(made.copyWith(actionPoints: 30));
      CombatEvents.characterId = made.id;
      return made.copyWith(skills: [
        for (final id in skillIds)
          CharacterSkill(id: id, characterId: made.id, skillId: id, level: 5),
      ]);
    }

    PlayerCombatStats stats(Character who) => PlayerCombatStats(
        playerLevel: who.level,
        characterClass: who.characterClass,
        equipments: who.equippedEquipmentList,
        passiveModifiers: skills.passiveModifiersFor(who));

    ClassCombatHooks hooksFor(Character who) =>
        skills.combatHooksFor(who, stats(who));

    Future<Character> current(Character who) async =>
        (await characters.getCharacterById(who.id))
            .copyWith(skills: who.skills);

    Future<void> cast(String id, Character who, {Enemy target = a}) async {
      final now = await current(who);
      await combat.castSkill(
          skill: skills.getSkillById(id, level: 5),
          character: now,
          playerCombatStats: stats(now),
          targets: [await enemies.getEnemyById(target.id)],
          encounterId: 'enc',
          hooks: hooksFor(now));
    }

    Iterable<CombatEvent> ofKind(CombatEventKind kind) =>
        CombatEvents.pending.where((e) => e.kind == kind);

    test('Mage: a Firebolt hit and its mote, then a Burn and its tick',
        () async {
      final mage = await make(CharacterClass.mage, ['mage-1-firebolt']);
      await cast('mage-1-firebolt', mage);
      final hit = ofKind(CombatEventKind.damage).single;
      expect(hit.cause, CombatEventCause.cast);
      expect(hit.skillId, 'mage-1-firebolt');
      expect(hit.damageType, DamageType.fire.index);
      expect(hit.actorId, mage.id);
      expect(hit.targetId, a.id);
      expect(hit.amount,
          a.currentHealth - (await enemies.getEnemyById(a.id)).currentHealth);

      final mote = ofKind(CombatEventKind.resource).single;
      expect(mote.detail, CombatResource.fireMote.index);
      expect(mote.amount, 1);

      // Firebolt's own Burn is a 20% roll; put one on directly.
      CombatEvents.clear();
      await combat.statusEffectService.applyBurn(
          targetId: a.id,
          encounterId: 'enc',
          tickDamage: 4,
          applicationDuration: const Duration(hours: 4),
          stacks: 2);
      final burn = ofKind(CombatEventKind.statusGained).single;
      expect(burn.detail, StatusEffectType.burn.index);
      expect(burn.amount, greaterThanOrEqualTo(2)); // 3 if Firebolt Burned too
      CombatEvents.clear();
      final later = Clock.now().add(const Duration(hours: 1));
      await combat.statusEffectService.reconcile(
          encounter: Encounter(
              id: 'enc',
              encounterType: EncounterType.genericCombat,
              questId: 'q',
              createdAt: Clock.now(),
              enemies: [await enemies.getEnemyById(a.id), b]),
          enemyDataFor: combat.enemyDataFor,
          now: later);
      final tick = ofKind(CombatEventKind.damage).first;
      expect(tick.cause, CombatEventCause.tick);
      expect(tick.detail, StatusEffectType.burn.index);
      expect(tick.at.isAfter(later), isFalse);
      expect(CombatEvents.eventTime, isNull);
    });

    test('Warrior: an enemy hit on the player, its Rage, a strike-back',
        () async {
      final warrior = await make(CharacterClass.warrior, []);
      final now = await current(warrior);
      await combat.applyEnemyAttackDamage(jab, now, stats(now),
          attackerId: b.id);
      final taken = ofKind(CombatEventKind.damage).single;
      expect(taken.cause, CombatEventCause.enemyAttack);
      expect(taken.actorId, b.id);
      expect(taken.targetId, warrior.id);
      expect(taken.damageType, DamageType.fire.index);
      expect(
          taken.amount, now.currentHealth - (await current(now)).currentHealth);

      final hooks = hooksFor(now) as WarriorCombatHooks;
      await WarriorCombatHooks.gainRage(combat.statusEffectService,
          characterId: warrior.id, encounterId: 'enc', amount: 12);
      expect(ofKind(CombatEventKind.resource).single.amount, 12);
      await hooks.strikeBack(combat,
          targetId: a.id, raw: 40, currentHealth: now.currentHealth);
      final back = ofKind(CombatEventKind.damage).last;
      expect(back.cause, CombatEventCause.retaliation);
      expect(back.amount, 40);
      expect(back.damageType, DamageType.physical.index);
    });

    test('Rogue: a Mirror turns an attack, and fizzles alone', () async {
      final rogue = await make(CharacterClass.rogue, ['rogue-2-mirror']);
      // A full bar (every quest starts full) has no room for the refill.
      await characters.updateRogueShadow(
          RogueShadow(characterId: rogue.id, shadow: 10, asOf: Clock.now()));
      await combat.statusEffectService.rig(a.id, RogueTrick.mirror);
      final now = await current(rogue);
      await hooksFor(now).decideAttack(combat,
          attacker: a, attack: jab, enemies: [a, b], encounterId: 'enc');
      final sprung = ofKind(CombatEventKind.trickSprung).single;
      expect(sprung.actorId, a.id);
      expect(sprung.detail, RogueTrick.mirror.code);
      final redirected = ofKind(CombatEventKind.damage).single;
      expect(redirected.cause, CombatEventCause.redirect);
      expect(redirected.actorId, a.id);
      expect(redirected.targetId, b.id);
      expect(ofKind(CombatEventKind.resource).single.detail,
          CombatResource.shadow.index);
      expect(
          ofKind(CombatEventKind.markerEnded)
              .map((e) => e.detail)
              .contains(CombatMarkerType.rigged.index),
          isTrue);

      CombatEvents.clear();
      await enemies.updateEnemy(b.copyWith(currentHealth: 0));
      await combat.statusEffectService.rig(a.id, RogueTrick.mirror);
      await hooksFor(now).decideAttack(combat,
          attacker: a,
          attack: jab,
          enemies: [a, await enemies.getEnemyById(b.id)],
          encounterId: 'enc');
      expect(ofKind(CombatEventKind.fizzled).single.actorId, a.id);
      expect(ofKind(CombatEventKind.damage), isEmpty);
    });

    test('Rogue: a sprung Tripwire hits as a trick', () async {
      final rogue = await make(CharacterClass.rogue, ['rogue-1-tripwire']);
      await combat.statusEffectService.rig(a.id, RogueTrick.tripwire);
      final now = await current(rogue);
      await hooksFor(now).onPlayerHit(
          combat,
          PlayerHitEvent(
              attacker: a,
              character: now,
              encounterId: 'enc',
              rawDamage: 10,
              damageTaken: 5));
      expect(ofKind(CombatEventKind.trickSprung).single.detail,
          RogueTrick.tripwire.code);
      final wire = ofKind(CombatEventKind.damage).single;
      expect(wire.cause, CombatEventCause.trick);
      expect(wire.isCrit, isFalse);
      expect(wire.targetId, a.id);
    });

    test('nothing is recorded outside an active character', () async {
      final mage = await make(CharacterClass.mage, ['mage-1-firebolt']);
      CombatEvents.characterId = null;
      await cast('mage-1-firebolt', mage);
      expect(CombatEvents.pending, isEmpty);
    });
  });
}
