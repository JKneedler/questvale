import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// B10's instant effects and attack warnings (vault: Status Effects,
// Instant Effects; Combat Overview, Attack Cadence).

final _now = DateTime(2026, 12, 27, 12);

ScheduledTimer _timer(
        {Duration left = const Duration(hours: 2), double rate = 1}) =>
    ScheduledTimer(
      id: 't',
      ownerId: 'enemy-1',
      encounterId: 'enc',
      kind: ScheduledTimerKind.enemyMove,
      payload: 'Bite',
      remainingWorkMs: (left.inMilliseconds * rate).round(),
      segmentStartedAt: _now,
      currentRate: rate,
      nextTriggerAt:
          rate <= 0 ? _now.add(const Duration(days: 3650)) : _now.add(left),
    );

const _bite = EnemyAttackData(
    name: 'Bite',
    damage: 20,
    damageType: DamageType.physical,
    cooldown: 2,
    weight: 1);

Enemy _enemy(String id, {int hp = 10}) => Enemy(
    id: id,
    enemyDataId: 'rat',
    encounterId: 'enc',
    currentHealth: hp,
    position: 0);

void main() {
  group('pull forward', () {
    test('moves the attack to 5 minutes from now', () {
      final pulled =
          EnemyAttackSchedulingService.pulledForward(_timer(), _now)!;
      expect(pulled.nextTriggerAt, _now.add(const Duration(minutes: 5)));
      expect(pulled.remainingWorkMs, const Duration(minutes: 5).inMilliseconds);
    });

    test('never moves an attack later', () {
      expect(
          EnemyAttackSchedulingService.pulledForward(
              _timer(left: const Duration(minutes: 3)), _now),
          isNull);
    });

    test('a Slowed enemy still attacks 5 minutes from now', () {
      final pulled =
          EnemyAttackSchedulingService.pulledForward(_timer(rate: 0.5), _now)!;
      expect(pulled.nextTriggerAt, _now.add(const Duration(minutes: 5)));
      expect(pulled.currentRate, 0.5);
      expect(pulled.remainingWorkMs,
          const Duration(minutes: 5).inMilliseconds ~/ 2);
    });

    test('a Frozen enemy can\'t be pulled', () {
      expect(EnemyAttackSchedulingService.pulledForward(_timer(rate: 0), _now),
          isNull);
    });
  });

  group('push back', () {
    test('adds the delay to the attack', () {
      final pushed = EnemyAttackSchedulingService.pushedBack(
          _timer(), _now, const Duration(hours: 3));
      expect(pushed.nextTriggerAt, _now.add(const Duration(hours: 5)));
    });

    test('a Slowed enemy\'s push lasts twice as long on the clock', () {
      final pushed = EnemyAttackSchedulingService.pushedBack(
          _timer(rate: 0.5), _now, const Duration(hours: 1));
      expect(pushed.nextTriggerAt, _now.add(const Duration(hours: 4)));
    });

    test('a Frozen enemy banks the push for after the Freeze', () {
      final pushed = EnemyAttackSchedulingService.pushedBack(
          _timer(rate: 0), _now, const Duration(hours: 1));
      expect(pushed.currentRate, 0);
      expect(pushed.remainingWorkMs, const Duration(hours: 1).inMilliseconds);
    });
  });

  group('redirected attacks', () {
    const slime = EnemyData(
      id: 'slime',
      name: 'Slime',
      rarity: Rarity.common,
      enemyType: EnemyType.monster,
      experience: 0,
      health: 30,
      minGold: 0,
      maxGold: 0,
      spawnRate: 1,
      armor: 40,
      attacks: [],
      drops: [],
    );

    test('keep the attacker\'s size and type, then the target\'s Armor', () {
      // 20 Physical into Armor 40 at Tier I → 10.
      expect(
          CombatService.computeRedirectedHit(attack: _bite, targetData: slime),
          10);
    });

    test('the attacker\'s damage reduction applies, then Redirect Damage %',
        () {
      // 20 × (1 − 0.2 Poison) × (1 + 0.5) = 24, Armor halves it → 12.
      expect(
          CombatService.computeRedirectedHit(
              attack: _bite,
              targetData: slime,
              attackerDamageReduction: 0.2,
              redirectBonus: 0.5),
          12);
    });

    test('the target\'s Sunder and Freeze count', () {
      // Sunder 100% → Armor 0; Frozen → × 0.75: 20 × 0.75 = 15.
      expect(
          CombatService.computeRedirectedHit(
              attack: _bite,
              targetData: slime,
              armorSunder: 1,
              targetFrozen: true),
          15);
    });

    test(
        'go to another living enemy; Mirror fizzles alone; Backfire hits '
        'itself', () {
      final attacker = _enemy('a');
      final enemies = [attacker, _enemy('b'), _enemy('c', hp: 0)];
      expect(CombatService.pickRedirectTarget(attacker, enemies, Random(1))!.id,
          'b');
      expect(CombatService.pickRedirectTarget(attacker, [attacker], Random(1)),
          isNull);
      expect(
          CombatService.pickRedirectTarget(attacker, [attacker], Random(1),
                  backfire: true)!
              .id,
          'a');
    });
  });

  group('attack warnings', () {
    test('only for a hit that could kill, counting the shield', () {
      expect(
          EnemyAttackSchedulingService.shouldWarn(
              predictedDamage: 30,
              currentHealth: 30,
              shield: 0,
              isUltimate: false),
          isTrue);
      expect(
          EnemyAttackSchedulingService.shouldWarn(
              predictedDamage: 30,
              currentHealth: 20,
              shield: 15,
              isUltimate: false),
          isFalse);
      expect(
          EnemyAttackSchedulingService.shouldWarn(
              predictedDamage: 5,
              currentHealth: 90,
              shield: 0,
              isUltimate: false),
          isFalse);
    });

    test('always for a boss Ultimate', () {
      expect(
          EnemyAttackSchedulingService.shouldWarn(
              predictedDamage: 1,
              currentHealth: 90,
              shield: 0,
              isUltimate: true),
          isTrue);
    });

    test('the prediction runs step 0 and Armor, without a block', () {
      expect(
          EnemyAttackSchedulingService.predictedIncomingDamage(
              attack: _bite,
              damageReduction: 0.5,
              playerArmor: 40,
              playerResist: 0,
              zoneTier: 1),
          5);
    });
  });
}
