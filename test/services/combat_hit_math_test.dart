import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';

// The shared hit math from B10 (vault: Combat Formulas): the +% damage
// pool, the damage-reduction pool, damage sources, Penetration, the crit
// cap, and hybrid hits.

PlayerCombatStats _stats({
  double attack = 10,
  double physical = 0,
  double fire = 0,
  double ice = 0,
  double crit = 0,
  double penetration = 0,
  double eliteBoss = 0,
  double burn = 0,
  double redirect = 0,
}) {
  final stats = PlayerCombatStats(
      playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
  stats.statModifierStats = PlayerStatModifierStats(
    baseAttackPower: attack,
    physicalDamageMultiplier: physical,
    fireDamageMultiplier: fire,
    iceDamageMultiplier: ice,
    poisonDamageMultiplier: 0,
    additionalCritChancePercentage: crit,
    additionalCritDamagePercentage: 0,
    lifeStealPercentage: 0,
    additionalStatusEffectDurationMultiplier: 0,
    baseArmor: 0,
    maxHealthPercentage: 0,
    cooldownReductionPercentage: 0,
    additionalFlaskPotencyPercentage: 0,
    damageReflectionPercentage: 0,
    blockChancePercentage: 0,
    expGainMultiplier: 0,
    goldGainMultiplier: 0,
    fireResistPercentage: 0,
    iceResistPercentage: 0,
    poisonResistPercentage: 0,
    additionalMotePotencyPercentage: 0,
    penetrationPercentage: penetration,
    tenacityPercentage: 0,
    eliteBossDamageMultiplier: eliteBoss,
    burnDamageMultiplier: burn,
    shieldStrengthMultiplier: 0,
    counterDamageMultiplier: 0,
    lowHealthDamageMultiplier: 0,
    ambushDamageMultiplier: 0,
    venomPotencyMultiplier: 0,
    redirectDamageMultiplier: redirect,
  );
  return stats;
}

EnemyData _enemy({
  int armor = 0,
  Map<DamageType, double> resists = const {},
  EnemyRole role = EnemyRole.normal,
}) =>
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
      role: role,
      attacks: const [],
      drops: const [],
    );

DamageData _hit(SkillDamageType type, [double multiplier = 1]) =>
    DamageData(damageMultiplier: multiplier, damageType: type);

void main() {
  group('+% damage pool', () {
    test('lines add together and apply once', () {
      expect(DamageFormula.damageBonusMultiplier([0.2, 0.15]), 1.35);
      expect(DamageFormula.damageBonusMultiplier([]), 1);
      expect(DamageFormula.damageBonusMultiplier([-2]), 0);
    });

    test('a Burn tick with Fire +20% and Burn +15% gets +35%, not ×1.38', () {
      final stats = _stats(attack: 100, fire: 0.2, burn: 0.15);
      expect(
          stats.attackPowerWith(DamageType.fire,
              source: DamageSource.selfFiring,
              extraLines: [stats.statModifierStats.burnDamageMultiplier]),
          closeTo(135, 1e-9));
    });

    test('Elite & Boss % joins the pool only against an elite or boss', () {
      final stats = _stats(attack: 10, fire: 0.2, eliteBoss: 0.3);
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.fire), stats,
              enemyData: _enemy()),
          12);
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.fire), stats,
              enemyData: _enemy(role: EnemyRole.boss)),
          15); // 10 × (1 + 0.2 + 0.3)
    });

    test(
        'extra lines (passives, self-buffs) add, the skill multiplier and '
        'crit multiply', () {
      final stats = _stats(attack: 10, physical: 0.2);
      // 10 × (1 + 0.2 + 0.3) × 2 × 1.5 crit = 45
      expect(
          CombatService.computeHitDamage(
              _hit(SkillDamageType.physical, 2), stats,
              extraDamageLines: [0.3], isCrit: true),
          45);
    });

    test('a redirected attack gets only Redirect Damage %', () {
      final stats = _stats(physical: 0.5, eliteBoss: 0.5, redirect: 0.2);
      expect(
          stats.damageBonusLines(DamageType.physical,
              source: DamageSource.redirected, targetIsEliteOrBoss: true),
          [0.2]);
    });
  });

  group('damage-reduction pool (step 0)', () {
    test('sources add into one pool, capped at 75%', () {
      expect(
          DamageFormula.pooledDamageReduction([0.2, 0.1]), closeTo(0.3, 1e-9));
      expect(DamageFormula.pooledDamageReduction([0.5, 0.4]), 0.75);
      expect(DamageFormula.pooledDamageReduction([]), 0);
      expect(DamageFormula.pooledDamageReduction([-0.3]), 0);
    });

    test('Artifacts raise the cap +5% each, to a 90% ceiling', () {
      expect(DamageFormula.damageReductionCap(), 0.75);
      expect(DamageFormula.damageReductionCap(artifactRaises: 1), 0.8);
      expect(DamageFormula.damageReductionCap(artifactRaises: 3), 0.9);
      expect(DamageFormula.damageReductionCap(artifactRaises: 9), 0.9);
      expect(
          DamageFormula.pooledDamageReduction([0.95],
              cap: DamageFormula.damageReductionCap(artifactRaises: 2)),
          closeTo(0.85, 1e-9));
      expect(_stats().damageReductionCap, 0.75);
    });

    test('applies before Armor on an incoming hit', () {
      // 20 × (1 − 0.5) = 10, then Armor 40 at Tier I halves it to 5.
      final hit = DamageFormula.incomingHit(
        damage: 20,
        damageType: DamageType.physical,
        playerArmor: 40,
        playerResist: 0,
        zoneTier: 1,
        blocked: false,
        reflection: 0,
        damageReduction: 0.5,
      );
      expect(hit.afterReduction, 10);
      expect(hit.afterMitigation, 5);
    });

    test('the nameplate figure is the attack after step 0', () {
      expect(DamageFormula.reducedAttack(20, 0.3), 14);
      expect(DamageFormula.reducedAttack(3, 0.75), 1); // minimum 1
      expect(DamageFormula.reducedAttack(20, 0), 20);
    });

    test('shrinks the player\'s own hits too (Poisoned player)', () {
      final stats = _stats(attack: 10);
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.physical), stats,
              damageReduction: 0.2),
          8);
    });
  });

  group('damage sources', () {
    test('only cast hits crit, react and count as player hits', () {
      expect(DamageSource.cast.canCrit, isTrue);
      expect(DamageSource.selfFiring.canCrit, isFalse);
      expect(DamageSource.redirected.canCrit, isFalse);
      expect(DamageSource.cast.triggersReactions, isTrue);
      expect(DamageSource.selfFiring.triggersReactions, isFalse);
      expect(DamageSource.cast.countsAsPlayerHit, isTrue);
      expect(DamageSource.redirected.countsAsPlayerHit, isFalse);
      expect(DamageSource.cast.pausesShadowRefill, isTrue);
      expect(DamageSource.selfFiring.pausesShadowRefill, isFalse);
    });

    test(
        'cast and self-firing hits get the pool and lifesteal; redirects '
        'get neither', () {
      expect(DamageSource.cast.getsDamageBonusPool, isTrue);
      expect(DamageSource.selfFiring.getsDamageBonusPool, isTrue);
      expect(DamageSource.redirected.getsDamageBonusPool, isFalse);
      expect(DamageFormula.lifestealFor(20, 0.1), 2);
      expect(
          DamageFormula.lifestealFor(20, 0.1, source: DamageSource.selfFiring),
          2);
      expect(
          DamageFormula.lifestealFor(20, 0.1, source: DamageSource.redirected),
          0);
    });
  });

  group('Penetration', () {
    test('ignores a share of positive Armor and resist only', () {
      expect(DamageFormula.penetrate(40, 0.25), 30);
      expect(DamageFormula.penetrate(0.5, 0.5), 0.25);
      expect(DamageFormula.penetrate(-0.5, 0.5), -0.5); // weakness untouched
      expect(DamageFormula.penetrate(40, 2), 0); // capped at 100%
    });

    test('adds to a skill\'s own armor piercing, capped at 100%', () {
      expect(DamageFormula.armorIgnored(0.2, armorPiercing: 0.5), 0.7);
      expect(DamageFormula.armorIgnored(0.6, armorPiercing: 0.5), 1);
      expect(DamageFormula.armorIgnored(-0.2), 0);
    });

    test('lands on the hit: Armor for Physical, resist for elements', () {
      final stats = _stats(attack: 20, penetration: 0.5);
      // Armor 40 → 20 at Tier I: 20 × (1 − 20/60) = 13.3 → 13.
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.physical), stats,
              enemyData: _enemy(armor: 40)),
          13);
      // Armor fully pierced with the skill's 50% on top.
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.physical), stats,
              enemyData: _enemy(armor: 40), armorPiercing: 0.5),
          20);
      // Fire resist 50% → 25%: 20 × 0.75 = 15.
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.fire), stats,
              enemyData: _enemy(resists: {DamageType.fire: 0.5})),
          15);
      // A weakness isn't touched: 20 × 1.5 = 30.
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.fire), stats,
              enemyData: _enemy(resists: {DamageType.fire: -0.5})),
          30);
    });

    test('an immune target stays immune without Penetration', () {
      final stats = _stats(attack: 20);
      expect(
          CombatService.computeHitDamage(_hit(SkillDamageType.fire), stats,
              enemyData: _enemy(resists: {DamageType.fire: 1.0})),
          0);
    });
  });

  group('crit chance', () {
    test('caps at 100%, Exposed-style bonuses included', () {
      final stats = _stats(crit: 0.9);
      expect(stats.critChance, closeTo(0.95, 1e-9));
      expect(stats.critChanceWith(bonus: 0.25), 1);
      expect(stats.uncappedCritChance, closeTo(0.95, 1e-9));
      expect(_stats(crit: 2).critChance, 1);
    });
  });

  group('hybrid hits', () {
    test('share one crit; each part resists and rounds on its own', () {
      final stats = _stats(attack: 10);
      final enemy = _enemy(resists: {DamageType.fire: 1.0});
      final parts = [
        _hit(SkillDamageType.fire, 0.75),
        _hit(SkillDamageType.ice, 0.75),
      ];
      // Fire part immune → 0; Ice part 10 × 0.75 = 7.5 → 8.
      expect(
          CombatService.computeHybridHitDamages(parts, stats, enemyData: enemy),
          [0, 8]);
      // A crit lifts both parts: Ice 7.5 × 1.5 = 11.25 → 11.
      expect(
          CombatService.computeHybridHitDamages(parts, stats,
              enemyData: enemy, isCrit: true),
          [0, 11]);
    });

    test('rounding per part, not on the sum', () {
      final stats = _stats(attack: 10);
      // 10 × 0.25 = 2.5 → 3 each, so 6 (rounding the 5 total would be 5).
      expect(
          CombatService.computeHybridHitDamages([
            _hit(SkillDamageType.fire, 0.25),
            _hit(SkillDamageType.ice, 0.25),
          ], stats),
          [3, 3]);
    });
  });
}
