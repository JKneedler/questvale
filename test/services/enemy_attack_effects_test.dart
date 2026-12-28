import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Enemy attack effects and the move gap (vault: Combat Overview, "Move
// choice" and "Attack effects"; decided 2026-12-28, C6).

// Never crits, never blocks, every chance roll fails unless it's certain.
class _NoRolls implements Random {
  @override
  double nextDouble() => 0.999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

// A fixed sequence of nextDouble values (repeating the last).
class _Scripted implements Random {
  final List<double> doubles;
  int _i = 0;
  _Scripted(this.doubles);
  @override
  double nextDouble() => doubles[min(_i++, doubles.length - 1)];
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

EnemyAttackData _attack(String name,
        {int damage = 5,
        int gap = 0,
        double weight = 1,
        List<EnemyAttackEffect> effects = const []}) =>
    EnemyAttackData(
        name: name,
        damage: damage,
        damageType: DamageType.physical,
        cooldown: 2,
        weight: weight,
        gap: gap,
        effects: effects);

EnemyData _data(List<EnemyAttackData> attacks, {int health = 100}) => EnemyData(
    id: 'brute',
    name: 'Brute',
    rarity: Rarity.common,
    enemyType: EnemyType.monster,
    experience: 0,
    health: health,
    minGold: 0,
    maxGold: 0,
    spawnRate: 1,
    attacks: attacks,
    drops: const []);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  group('move gap', () {
    final plain = _attack('Swipe');
    final ultimate = _attack('Crush', gap: 2);
    // Always picks the last attack in the list it's given, if allowed.
    final pickLast = _Scripted([0.999]);

    test('an attack can\'t come back within its gap', () {
      for (final recent in [
        ['Crush'],
        ['Swipe', 'Crush'],
      ]) {
        expect(
            EnemyAttackSchedulingService.selectMove(
                    [plain, ultimate], _Scripted([0.999]),
                    recent: recent)
                .name,
            'Swipe',
            reason: '$recent');
      }
    });

    test('after its gap it can be picked again', () {
      expect(
          EnemyAttackSchedulingService.selectMove([plain, ultimate], pickLast,
              recent: ['Swipe', 'Swipe', 'Crush']).name,
          'Crush');
      expect(
          EnemyAttackSchedulingService.selectMove(
              [plain, ultimate], _Scripted([0.999])).name,
          'Crush');
    });

    test('if every attack is in its gap, any can be picked', () {
      expect(
          EnemyAttackSchedulingService.selectMove([ultimate], _NoRolls(),
              recent: ['Crush']).name,
          'Crush');
    });
  });

  test('the v37 migration adds isSummoned, and runs twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await db.execute('CREATE TABLE ${Enemy.enemyTableName} (id TEXT)');
    await db.insert(Enemy.enemyTableName, {'id': 'e'});
    await QuestvaleDB.migrateSummonedEnemies(db);
    await QuestvaleDB.migrateSummonedEnemies(db);
    final row = (await db.query(Enemy.enemyTableName)).single;
    expect(row[Enemy.isSummonedColumnName], 0);
    await db.close();
  });

  group('effects in the data', () {
    late GameData data;
    setUpAll(() {
      data = GameData.fromJson(
        materialsJson:
            jsonDecode(File('data/materials.json').readAsStringSync()) as List,
        questZonesJson:
            jsonDecode(File('data/quest_zones.json').readAsStringSync())
                as List,
      );
    });

    test('the Fieldlands placeholders carry their riders', () {
      final fieldlands = data.questZones.first;
      EnemyAttackData attackOf(String enemy, String name) => fieldlands.enemies
          .firstWhere((e) => e.id == enemy)
          .attacks
          .firstWhere((a) => a.name == name);
      final spit = attackOf('grass-viper', 'Venom Spit').effects.single;
      expect(spit.kind, EnemyAttackEffectKind.poison);
      expect(spit.stacks, 2);
      expect(spit.duration, const Duration(hours: 6));
      expect(attackOf('bog-slime', 'Slam').effects.single.kind,
          EnemyAttackEffectKind.slow);
      final swipe = attackOf('wild-wolf', 'Claw Swipe').effects.single;
      expect(swipe.kind, EnemyAttackEffectKind.weakness);
      expect(swipe.damageType, DamageType.physical);
      expect(attackOf('thornback-boar', 'Bristle').effects.single.kind,
          EnemyAttackEffectKind.shield);
      final bellow = attackOf('thornback-boar', 'Bellow');
      expect(bellow.gap, 2);
      expect(bellow.effects.single.kind, EnemyAttackEffectKind.enrage);
    });

    test('the placeholder boss has an Ultimate, a summon and a cleanse', () {
      final fieldlands = data.questZones.first;
      final boar = fieldlands.boss!;
      final stampede = boar.attacks.firstWhere((a) => a.isUltimate);
      expect(stampede.gap, greaterThanOrEqualTo(2));
      final summon = boar.attacks
          .expand((a) => a.effects)
          .firstWhere((e) => e.kind == EnemyAttackEffectKind.summon);
      // It calls a real Fieldlands enemy, not a boss.
      expect(fieldlands.normalEnemies.map((e) => e.id), contains(summon.enemy));
      expect(
          boar.attacks.expand((a) => a.effects).map((e) => e.kind),
          containsAll(
              [EnemyAttackEffectKind.heal, EnemyAttackEffectKind.cleanse]));
    });

    test('an Elite\'s riders grow with its hits', () {
      final viper = data.questZones.first.enemies
          .firstWhere((e) => e.id == 'grass-viper');
      final spit = viper
          .asElite()
          .attacks
          .firstWhere((a) => a.name == 'Venom Spit')
          .effects
          .single;
      expect(spit.amount, 2);
      expect(spit.stacks, 2);
    });

    test('summaries read plainly', () {
      expect(
          const EnemyAttackEffect(
                  kind: EnemyAttackEffectKind.poison, stacks: 2, hours: 6)
              .summary,
          'Poisons you: 2 stacks, 6h');
      expect(
          const EnemyAttackEffect(
                  kind: EnemyAttackEffectKind.slow, hours: 2, chance: 0.5)
              .summary,
          'Slows your cooldowns for 2h (50%)');
      expect(
          const EnemyAttackEffect(
                  kind: EnemyAttackEffectKind.weakness,
                  damageType: DamageType.fire,
                  strength: 0.25,
                  hours: 6)
              .summary,
          'Weakens you: −25 Fire resist, 6h');
      expect(
          const EnemyAttackEffect(
                  kind: EnemyAttackEffectKind.enrage, strength: 0.5, attacks: 2)
              .summary,
          'Enrages: +50% damage for 2 attacks');
    });
  });

  group('in a fight', () {
    late Database db;
    late Character player;
    late EnemyAttackSchedulingService engine;
    late StatusEffectService statuses;
    const brute = Enemy(
        id: 'b1',
        enemyDataId: 'brute',
        encounterId: 'enc',
        currentHealth: 100,
        position: 0);

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      player = await CharacterCreationService(db: db)
          .create(name: 'Lab', characterClass: CharacterClass.mage);
      player = player.copyWith(currentHealth: 1000);
      await CharacterRepository(db: db).updateCharacter(player);
      await EnemyRepository(db: db).insertEnemy(brute);
      engine = EnemyAttackSchedulingService(db: db);
      statuses = engine.combatService.statusEffectService;
    });

    tearDown(() => db.close());

    Encounter encounter() => Encounter(
        id: 'enc',
        encounterType: EncounterType.genericCombat,
        questId: 'q',
        createdAt: Clock.now(),
        enemies: const [brute]);

    PlayerCombatStats stats() => PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: player.equippedEquipmentList);

    // [data]'s only attack, made now.
    Future<void> attackNow(EnemyData data,
        {EnemyAttackSchedulingService? using}) async {
      final e = using ?? engine;
      await e.scheduleNextMove(
          enemy: brute, enemyData: data, encounter: encounter());
      await e.forceAttackNow(brute.id);
      await e.reconcile(
          encounter: encounter(),
          character:
              await CharacterRepository(db: db).getCharacterById(player.id),
          playerCombatStats: stats(),
          enemyDataFor: (_) => data,
          random: _NoRolls());
    }

    test('a hit lands its statuses on the player', () async {
      await attackNow(_data([
        _attack('Spit', effects: const [
          EnemyAttackEffect(
              kind: EnemyAttackEffectKind.poison,
              stacks: 2,
              amount: 1,
              hours: 6),
          EnemyAttackEffect(
              kind: EnemyAttackEffectKind.weakness,
              damageType: DamageType.physical,
              strength: 0.25,
              hours: 6),
        ])
      ]));
      expect(await statuses.poisonStacks(player.id), 2);
      expect(await statuses.weaknessAmount(player.id, DamageType.physical),
          closeTo(0.25, 1e-9));
    });

    test('a missed attack lands no statuses, but its self effects still do',
        () async {
      final missing = EnemyAttackSchedulingService(
          db: db, decideAttack: (_, __) async => EnemyAttackOutcome.missed);
      await attackNow(
          _data([
            _attack('Spit', effects: const [
              EnemyAttackEffect(
                  kind: EnemyAttackEffectKind.poison, amount: 1, hours: 6),
              EnemyAttackEffect(
                  kind: EnemyAttackEffectKind.shield, amount: 15, hours: 8),
            ])
          ]),
          using: missing);
      expect(await statuses.poisonStacks(player.id), 0);
      expect(
          (await statuses.statusEffectRepository
                  .getInstance(brute.id, StatusEffectType.shield))!
              .magnitude,
          15);
    });

    test('an effect under its chance doesn\'t happen', () async {
      await attackNow(_data([
        _attack('Spit', effects: const [
          EnemyAttackEffect(
              kind: EnemyAttackEffectKind.poison,
              amount: 1,
              hours: 6,
              chance: 0.5),
        ])
      ]));
      expect(await statuses.poisonStacks(player.id), 0);
    });

    test('Shield self is capped at the enemy\'s max health', () async {
      await attackNow(_data([
        _attack('Harden', effects: const [
          EnemyAttackEffect(
              kind: EnemyAttackEffectKind.shield, amount: 500, hours: 8),
        ])
      ], health: 100));
      expect(
          (await statuses.statusEffectRepository
                  .getInstance(brute.id, StatusEffectType.shield))!
              .magnitude,
          100);
    });

    test('Enrage adds its % to the enemy\'s next attacks, then wears off',
        () async {
      final bellow = _attack('Bellow', damage: 4, effects: const [
        EnemyAttackEffect(
            kind: EnemyAttackEffectKind.enrage, strength: 0.5, attacks: 2),
      ]);
      final data = _data([bellow]);
      await attackNow(data);
      var marker = await statuses.getMarker(brute.id, CombatMarkerType.enraged);
      expect(marker!.stacks, 2);
      expect(marker.refId, '50');
      expect((await engine.withEnrage(brute.id, bellow)).damage, 6);

      // The next attack is enraged and spends one; this Bellow re-applies
      // it, so a plain attack after a plain attack is the test of wearing
      // off.
      final plain = _attack('Swipe', damage: 10);
      final plainData = _data([plain]);
      await attackNow(plainData);
      marker = await statuses.getMarker(brute.id, CombatMarkerType.enraged);
      expect(marker!.stacks, 1);
      await attackNow(plainData);
      expect(
          await statuses.getMarker(brute.id, CombatMarkerType.enraged), isNull);
      expect((await engine.withEnrage(brute.id, plain)).damage, 10);
    });

    test('Enrage covers an Ultimate too', () async {
      await statuses.setMarker(brute.id, CombatMarkerType.enraged,
          stacks: 2, refId: '50');
      final ultimate =
          _attack('Stampede', damage: 16).copyWith(isUltimate: true, gap: 3);
      expect((await engine.withEnrage(brute.id, ultimate)).damage, 24);
    });

    test('an enemy DoT is a total over its duration, fractions carried',
        () async {
      // Poison, 1 stack: 4 over 8h = 16 ticks of 0.25.
      await attackNow(_data([
        _attack('Bite', damage: 1, effects: const [
          EnemyAttackEffect(
              kind: EnemyAttackEffectKind.poison, total: 4, hours: 8),
        ])
      ]));
      final poison = await statuses.statusEffectRepository
          .getInstance(player.id, StatusEffectType.poison);
      expect(poison!.magnitude, closeTo(0.25, 1e-9));
      final before =
          (await CharacterRepository(db: db).getCharacterById(player.id))
              .currentHealth;
      // Each 30-minute tick builds a quarter; every fourth lands 1.
      final start = Clock.now();
      for (var tick = 1; tick <= 16; tick++) {
        await statuses.reconcile(
            encounter: encounter(),
            enemyDataFor: (_) => null,
            characterId: player.id,
            playerCombatStats: stats(),
            now: start.add(Duration(minutes: 30 * tick, seconds: 1)));
      }
      final after =
          (await CharacterRepository(db: db).getCharacterById(player.id))
              .currentHealth;
      expect(before - after, 4);
    });

    test('an enraged hit lands harder', () async {
      await statuses.setMarker(brute.id, CombatMarkerType.enraged,
          stacks: 1, refId: '100');
      final before =
          (await CharacterRepository(db: db).getCharacterById(player.id))
              .currentHealth;
      await attackNow(_data([_attack('Swipe', damage: 10)]));
      final after =
          (await CharacterRepository(db: db).getCharacterById(player.id))
              .currentHealth;
      // 20 Physical into the Mage's starting Armor: more than 10 lands.
      expect(before - after, greaterThan(10));
    });

    test('the move history keeps what the longest gap needs', () async {
      final data = _data([_attack('Swipe'), _attack('Crush', gap: 2)]);
      for (final name in ['Crush', 'Swipe', 'Swipe']) {
        await engine.completeAttack(
            enemy: brute,
            enemyData: data,
            encounter: encounter(),
            attack: data.attacks.firstWhere((a) => a.name == name),
            random: _NoRolls());
      }
      expect(await engine.recentMoves(brute.id), ['Swipe', 'Swipe']);
    });

    group('heal, summon and cleanse', () {
      final rat = EnemyData(
          id: 'rat',
          name: 'Rat',
          rarity: Rarity.common,
          enemyType: EnemyType.beast,
          experience: 5,
          health: 10,
          minGold: 0,
          maxGold: 0,
          spawnRate: 1,
          attacks: [_attack('Bite', damage: 2)],
          drops: const []);
      EnemyData? Function(Enemy) dataFor(EnemyData attacker) =>
          (e) => e.enemyDataId == 'rat' ? rat : attacker;

      Future<void> act(EnemyData attacker, EnemyAttackEffect effect) =>
          engine.completeAttack(
              enemy: brute,
              enemyData: attacker,
              encounter: encounter(),
              attack: _attack('Move', effects: [effect]),
              enemyDataFor: dataFor(attacker),
              random: _NoRolls());

      test('heal raises every living enemy, up to its max health', () async {
        final repository = EnemyRepository(db: db);
        await repository.updateEnemy(brute.copyWith(currentHealth: 50));
        const hurtRat = Enemy(
            id: 'r1',
            enemyDataId: 'rat',
            encounterId: 'enc',
            currentHealth: 4,
            position: 1);
        await repository.insertEnemy(hurtRat);
        await act(
            _data([_attack('Swipe')]),
            const EnemyAttackEffect(
                kind: EnemyAttackEffectKind.heal, amount: 15));
        expect((await repository.getEnemyById(brute.id)).currentHealth, 65);
        expect((await repository.getEnemyById('r1')).currentHealth, 10);
      });

      test('summon brings in an add with its own attack, up to the cap',
          () async {
        const effect = EnemyAttackEffect(
            kind: EnemyAttackEffectKind.summon, enemy: 'rat', count: 2);
        await act(_data([_attack('Swipe')]), effect);
        var present =
            await EnemyRepository(db: db).getEnemiesByEncounterId('enc');
        expect(present, hasLength(3));
        final add = present.firstWhere((e) => e.enemyDataId == 'rat');
        expect(add.isSummoned, isTrue);
        expect(add.currentHealth, 10);
        expect(
            await ScheduledTimerRepository(db: db)
                .getTimerForOwner(add.id, ScheduledTimerKind.enemyMove),
            isNotNull);
        // The fight is full (3 living): no more come.
        await act(_data([_attack('Swipe')]), effect);
        present = await EnemyRepository(db: db).getEnemiesByEncounterId('enc');
        expect(
            present, hasLength(EnemyAttackSchedulingService.maxEnemiesInFight));
      });

      test('a summon takes a fallen enemy\'s place; only the living count',
          () async {
        final repository = EnemyRepository(db: db);
        // A full fight of 3 with the middle one fallen.
        await repository.insertEnemy(const Enemy(
            id: 'r1',
            enemyDataId: 'rat',
            encounterId: 'enc',
            currentHealth: 0,
            position: 1));
        await repository.insertEnemy(const Enemy(
            id: 'r2',
            enemyDataId: 'rat',
            encounterId: 'enc',
            currentHealth: 10,
            position: 2));
        await act(
            _data([_attack('Swipe')]),
            const EnemyAttackEffect(
                kind: EnemyAttackEffectKind.summon, enemy: 'rat', count: 2));
        final present = await repository.getEnemiesByEncounterId('enc');
        // One came, into the fallen rat's place; the fallen one stays (it
        // still pays), but the battlefield shows the add.
        expect(present, hasLength(4));
        final add = present.firstWhere((e) => e.isSummoned);
        expect(add.position, 1);
        final shown = battlefieldEnemies(present);
        expect(shown.map((e) => e.id), ['b1', add.id, 'r2']);
      });

      test('a reconcile shows the summoned add\'s attack timer', () async {
        final squealer = _data([
          _attack('Squeal', effects: const [
            EnemyAttackEffect(kind: EnemyAttackEffectKind.summon, enemy: 'rat'),
          ])
        ]);
        await engine.scheduleNextMove(
            enemy: brute, enemyData: squealer, encounter: encounter());
        await engine.forceAttackNow(brute.id);
        final result = await engine.reconcile(
            encounter: encounter(),
            character:
                await CharacterRepository(db: db).getCharacterById(player.id),
            playerCombatStats: stats(),
            enemyDataFor: dataFor(squealer),
            random: _NoRolls());
        expect(result.attackTimersByEnemyId, hasLength(2));
      });

      Future<void> burnAndPoison() async {
        await statuses.applyBurn(
            targetId: brute.id,
            encounterId: 'enc',
            tickDamage: 1,
            applicationDuration: const Duration(hours: 6));
        await statuses.applyPoison(
            targetId: brute.id,
            encounterId: 'enc',
            tickDamage: 1,
            applicationDuration: const Duration(hours: 6));
      }

      const cleanse = EnemyAttackEffect(kind: EnemyAttackEffectKind.cleanse);

      test('a boss cleanses one of your statuses, Burn first', () async {
        await burnAndPoison();
        final boss = EnemyData(
            id: 'brute',
            name: 'Brute',
            rarity: Rarity.rare,
            enemyType: EnemyType.monster,
            experience: 0,
            health: 100,
            minGold: 0,
            maxGold: 0,
            spawnRate: 1,
            role: EnemyRole.boss,
            attacks: [_attack('Swipe')],
            drops: const []);
        await act(boss, cleanse);
        expect(await statuses.has(brute.id, StatusEffectType.burn), isFalse);
        expect(await statuses.has(brute.id, StatusEffectType.poison), isTrue);
      });

      test('a normal enemy can\'t cleanse', () async {
        await burnAndPoison();
        await act(_data([_attack('Swipe')]), cleanse);
        expect(await statuses.has(brute.id, StatusEffectType.burn), isTrue);
      });
    });

    group('Slow on the player\'s cooldowns', () {
      final now = DateTime(2026, 12, 28, 12);
      ScheduledTimer cooldown({double rate = 1}) => ScheduledTimer(
            id: 'cd',
            ownerId: CombatService.cooldownOwnerId(player.id, 'skill'),
            encounterId: 'enc',
            kind: ScheduledTimerKind.skillCooldown,
            payload: 'skill',
            remainingWorkMs: const Duration(hours: 2).inMilliseconds,
            segmentStartedAt: now,
            currentRate: rate,
            nextTriggerAt: now.add(const Duration(hours: 2)),
          );
      Future<ScheduledTimer> stored() async =>
          (await ScheduledTimerRepository(db: db).getTimerForOwner(
              CombatService.cooldownOwnerId(player.id, 'skill'),
              ScheduledTimerKind.skillCooldown))!;

      test('halves the speed of running cooldowns until it ends', () async {
        await ScheduledTimerRepository(db: db).insertTimer(cooldown());
        await statuses.applySlow(
            targetId: player.id,
            encounterId: 'enc',
            affectedTimerKind: ScheduledTimerKind.skillCooldown,
            duration: const Duration(hours: 1),
            now: now);
        var timer = await stored();
        expect(timer.currentRate, 0.5);
        expect(timer.nextTriggerAt, now.add(const Duration(hours: 4)));
        expect(await statuses.cooldownRate(player.id), 0.5);

        await statuses.removeEffect(player.id, StatusEffectType.slow,
            now: now.add(const Duration(hours: 1)));
        timer = await stored();
        // An hour at half speed used 30 minutes of the 2h.
        expect(timer.currentRate, 1);
        expect(timer.nextTriggerAt,
            now.add(const Duration(hours: 1, minutes: 90)));
      });

      test('pausing keeps the work left, and resuming takes the rate', () {
        final slowed = cooldown().copyWith(
            currentRate: 0.5, nextTriggerAt: now.add(const Duration(hours: 4)));
        final paused = slowed.pausedAt(now.add(const Duration(hours: 2)));
        expect(paused.remainingWorkMs, const Duration(hours: 1).inMilliseconds);
        final resumed = paused.resumedAt(now, rate: 0.5);
        expect(resumed.nextTriggerAt, now.add(const Duration(hours: 2)));
      });

      test('a cooldown started while Slowed runs at half speed', () async {
        final gameData = await GameData.load();
        final timer = CombatService.buildCooldownTimer(
          character: player,
          // Frost Armor: 6h.
          skillData: gameData.getSkillDataById('mage-1-frost_armor'),
          encounterId: 'enc',
          now: now,
          id: 'x',
          rate: 0.5,
        );
        expect(timer.nextTriggerAt, now.add(const Duration(hours: 12)));
      });
    });
  });
}
