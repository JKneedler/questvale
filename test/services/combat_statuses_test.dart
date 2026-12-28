import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/combat/enemy_sheet.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/status_effect_service.dart';

// B10's statuses (vault: Status Effects): Poison, typed Weakness, Exposed,
// the immunity rule, Status Duration / Tenacity and rate-modifier
// stacking.

PlayerCombatStats _stats({
  double attack = 10,
  double statusDuration = 0,
  double tenacity = 0,
  double fireResist = 0,
  double venom = 0,
}) {
  final stats = PlayerCombatStats(
      playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
  stats.statModifierStats = PlayerStatModifierStats(
    baseAttackPower: attack,
    physicalDamageMultiplier: 0,
    fireDamageMultiplier: 0,
    iceDamageMultiplier: 0,
    poisonDamageMultiplier: 0,
    additionalCritChancePercentage: 0,
    additionalCritDamagePercentage: 0,
    lifeStealPercentage: 0,
    additionalStatusEffectDurationMultiplier: statusDuration,
    baseArmor: 0,
    maxHealthPercentage: 0,
    cooldownReductionPercentage: 0,
    additionalFlaskPotencyPercentage: 0,
    damageReflectionPercentage: 0,
    blockChancePercentage: 0,
    expGainMultiplier: 0,
    goldGainMultiplier: 0,
    fireResistPercentage: fireResist,
    iceResistPercentage: 0,
    poisonResistPercentage: 0,
    penetrationPercentage: 0,
    tenacityPercentage: tenacity,
    eliteBossDamageMultiplier: 0,
    burnDamageMultiplier: 0,
    shieldStrengthMultiplier: 0,
    counterDamageMultiplier: 0,
    lowHealthDamageMultiplier: 0,
    ambushDamageMultiplier: 0,
    venomPotencyMultiplier: venom,
    redirectDamageMultiplier: 0,
  );
  return stats;
}

EnemyData _enemy({int armor = 0, Map<DamageType, double> resists = const {}}) =>
    EnemyData(
      id: 'test',
      name: 'Test',
      rarity: Rarity.common,
      enemyType: EnemyType.beast,
      experience: 0,
      health: 100,
      minGold: 0,
      maxGold: 0,
      spawnRate: 1,
      armor: armor,
      resists: resists,
      attacks: const [],
      drops: const [],
    );

DamageData _hit(SkillDamageType type) =>
    DamageData(damageMultiplier: 1, damageType: type);

void main() {
  group('status enum', () {
    test('saved indices of existing statuses don\'t move', () {
      expect(StatusEffectType.burn.index, 0);
      expect(StatusEffectType.slow.index, 1);
      expect(StatusEffectType.freeze.index, 2);
      expect(StatusEffectType.weaknessFire.index, 3);
      expect(StatusEffectType.shield.index, 4);
    });

    test('Burn and Poison are the DoTs, each with its own type', () {
      expect(StatusEffectType.poison.ticks, isTrue);
      expect(StatusEffectType.burn.ticks, isTrue);
      expect(StatusEffectType.exposed.ticks, isFalse);
      expect(StatusEffectType.poison.damageType, DamageType.poison);
      expect(StatusEffectType.poison.stackCap, 10);
    });

    test('one Weakness form per type (Ice appended by C8)', () {
      expect(StatusEffectType.weaknessFor(DamageType.fire),
          StatusEffectType.weaknessFire);
      expect(StatusEffectType.weaknessFor(DamageType.poison),
          StatusEffectType.weaknessPoison);
      expect(StatusEffectType.weaknessFor(DamageType.physical),
          StatusEffectType.weaknessPhysical);
      expect(StatusEffectType.weaknessFor(DamageType.ice),
          StatusEffectType.weaknessIce);
      expect(StatusEffectType.weaknessIce.weaknessDamageType, DamageType.ice);
      expect(StatusEffectType.weaknessPhysical.label, 'Sunder');
    });
  });

  group('Poison', () {
    test('weakens its holder\'s attacks −2% per stack', () {
      expect(StatusEffectService.poisonDamageReduction(10), closeTo(0.2, 1e-9));
      expect(StatusEffectService.poisonDamageReduction(0), 0);
      // Venom Potency % grows it.
      expect(StatusEffectService.poisonDamageReduction(10, venomPotency: 0.5),
          closeTo(0.3, 1e-9));
    });

    test('its weakening goes into the pool, which caps it at 75%', () {
      final fifteenStacks = StatusEffectService.poisonDamageReduction(15,
          venomPotency: 2); // 0.9 on its own
      expect(DamageFormula.pooledDamageReduction([fifteenStacks]), 0.75);
      // A 10-damage attack from a 10-stack Poisoned enemy shows 8.
      expect(
          DamageFormula.reducedAttack(
              10,
              DamageFormula.pooledDamageReduction(
                  [StatusEffectService.poisonDamageReduction(10)])),
          8);
    });

    test('ticks every 30 minutes on its own owner id', () {
      final now = DateTime(2026, 12, 27, 12);
      final timer = StatusEffectService.buildDotTimer(
        effectType: StatusEffectType.poison,
        targetId: 'enemy-1',
        encounterId: 'enc',
        remainingMs: const Duration(hours: 4).inMilliseconds,
        now: now,
        id: 't',
      );
      expect(timer.payload, 'poison');
      expect(timer.kind, ScheduledTimerKind.statusEffectTick);
      expect(timer.ownerId, 'enemy-1:poison');
      expect(timer.nextTriggerAt, now.add(const Duration(minutes: 30)));
      expect(timer.recurring, isTrue);
    });

    test('merges like Burn, with Pandemic\'s higher cap', () {
      final capped = StatusEffectService.mergeBurnApplication(
          oldRemainingMs: 1000,
          oldStacks: 10,
          applicationDurationMs: 9000,
          newStacks: 3);
      expect(capped.stacks, 10);
      final pandemic = StatusEffectService.mergeBurnApplication(
          oldRemainingMs: 1000,
          oldStacks: 10,
          applicationDurationMs: 9000,
          newStacks: 3,
          stackCap: 15);
      expect(pandemic.stacks, 13);
    });
  });

  group('immunity', () {
    test('only 100% resist blocks a DoT', () {
      expect(StatusEffectService.blocksDot(1.0), isTrue);
      expect(StatusEffectService.blocksDot(0.99), isFalse);
      expect(StatusEffectService.blocksDot(-0.5), isFalse);
    });

    test('Weakness is the way through immunity', () {
      // Corrode takes a Poison-immune slime to 75%, and Poison lands.
      final resist =
          StatusEffectService.effectiveResist(1.0, 0.25, isPlayer: false);
      expect(resist, 0.75);
      expect(StatusEffectService.blocksDot(resist), isFalse);
    });
  });

  group('typed Weakness', () {
    test('resist forms lower resist in points, floored at −100%', () {
      expect(StatusEffectService.effectiveResist(0.5, 0.25, isPlayer: false),
          0.25);
      expect(
          StatusEffectService.effectiveResist(-0.5, 1, isPlayer: false), -1.0);
      // The player's cap still holds after Weakness.
      expect(
          StatusEffectService.effectiveResist(0.9, 0.1, isPlayer: true), 0.75);
    });

    test('the Physical form (Sunder) lowers Armor by a %, floored at 0', () {
      expect(StatusEffectService.effectiveArmor(40, 0.4), 24);
      expect(StatusEffectService.effectiveArmor(40, 1.5), 0);
      expect(StatusEffectService.effectiveArmor(0, 0.4), 0);
    });

    test('strongest wins: equal or stronger replaces, weaker does nothing', () {
      expect(
          StatusEffectService.weaknessReplaces(
              existingAmount: null, newAmount: 0.1),
          isTrue);
      expect(
          StatusEffectService.weaknessReplaces(
              existingAmount: 0.25, newAmount: 0.25),
          isTrue);
      expect(
          StatusEffectService.weaknessReplaces(
              existingAmount: 0.25, newAmount: 0.4),
          isTrue);
      expect(
          StatusEffectService.weaknessReplaces(
              existingAmount: 0.25, newAmount: 0.1),
          isFalse);
    });

    test('raises damage taken from that type only', () {
      final stats = _stats(attack: 20);
      final enemy = _enemy(armor: 40, resists: {DamageType.fire: 0.5});
      // Fire resist 50% − 25 points = 25%: 20 × 0.75 = 15.
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.fire), stats,
              enemyData: enemy, resistWeakness: 0.25),
          15);
      // Sunder 50%: Armor 40 → 20, 20 × (1 − 20/60) = 13.3 → 13.
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.physical), stats,
              enemyData: enemy, armorSunder: 0.5),
          13);
    });

    test('lowers the player\'s resist when an enemy applies it', () {
      final stats = _stats(fireResist: 0.3);
      expect(stats.resistFor(DamageType.fire), closeTo(0.3, 1e-9));
      expect(
          stats.resistFor(DamageType.fire, weakness: 0.5), closeTo(-0.2, 1e-9));
    });

    test('a hybrid hit uses each part\'s own Weakness', () {
      final stats = _stats(attack: 20);
      expect(
          CombatService.computeHybridHitDamages(
              [_hit(SkillDamageType.fire), _hit(SkillDamageType.ice)], stats,
              enemyData: _enemy(), weaknesses: {DamageType.fire: 0.5}),
          [30, 20]);
    });
  });

  group('Exposed', () {
    test('+25% crit chance, still capped at 100%', () {
      expect(CombatService.exposedCritBonus(exposed: true), 0.25);
      expect(CombatService.exposedCritBonus(exposed: false), 0);
      final stats = _stats();
      expect(
          stats.critChanceWith(
              bonus: CombatService.exposedCritBonus(exposed: true)),
          closeTo(0.30, 1e-9));
    });

    test('the longest duration wins', () {
      expect(
          StatusEffectService.exposedRemainingMs(
              existingRemainingMs: 5000, newDurationMs: 2000),
          5000);
      expect(
          StatusEffectService.exposedRemainingMs(
              existingRemainingMs: 1000, newDurationMs: 2000),
          2000);
    });
  });

  group('durations', () {
    test('Status Duration lengthens statuses on enemies', () {
      final stats = _stats(statusDuration: 0.2);
      expect(stats.statusDurationMultiplier, 1.2);
      expect(
          StatusEffectService.scaledDuration(const Duration(hours: 10),
              StatusEffectType.burn, stats.statusDurationMultiplier),
          const Duration(hours: 12));
    });

    test('Tenacity shortens statuses on the player, capped at 75%', () {
      expect(_stats(tenacity: 0.2).tenacityMultiplier, 0.8);
      expect(_stats(tenacity: 2).tenacityMultiplier, 0.25);
      expect(
          StatusEffectService.scaledDuration(
              const Duration(hours: 10), StatusEffectType.poison, 0.8),
          const Duration(hours: 8));
    });

    test('Shield is never touched', () {
      expect(
          StatusEffectService.scaledDuration(
              const Duration(hours: 10), StatusEffectType.shield, 2),
          const Duration(hours: 10));
    });
  });

  group('rate modifiers', () {
    test('the single strongest applies; Freeze overrides Slow', () {
      expect(StatusEffectService.strongestRate(frozen: true, slowed: true), 0);
      expect(
          StatusEffectService.strongestRate(frozen: false, slowed: true), 0.5);
      expect(
          StatusEffectService.strongestRate(frozen: false, slowed: false), 1);
    });
  });

  group('enemy sheet chips', () {
    StatusEffectInstance effect(StatusEffectType type,
            {int stacks = 1, double magnitude = 0}) =>
        StatusEffectInstance(
            ownerId: 'e',
            effectType: type,
            stacks: stacks,
            magnitude: magnitude);

    test('DoTs show stacks, Weakness shows its size', () {
      expect(effectChipLabel(effect(StatusEffectType.poison, stacks: 4)),
          'Poison x4');
      expect(
          effectChipLabel(
              effect(StatusEffectType.weaknessFire, magnitude: 0.25)),
          'Fire Weakness −25');
      expect(
          effectChipLabel(
              effect(StatusEffectType.weaknessPhysical, magnitude: 0.4)),
          'Sunder −40%');
      expect(effectChipLabel(effect(StatusEffectType.exposed)), 'Exposed');
    });
  });
}
