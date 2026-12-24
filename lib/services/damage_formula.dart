import 'dart:math';

import 'package:questvale/helpers/shared_enums.dart';

// An enemy's hit on the player, resolved up to the shield (see
// DamageFormula.incomingHit).
class IncomingHitResult {
  // Damage after Armor/resist and the block roll; what reflection reads.
  final int afterMitigation;
  final bool blocked;
  // What reaches the shield (0 when blocked).
  final int toShield;
  // Damage reflected back at the attacker (B6: reflection % of the damage
  // after block, rounded with no minimum).
  final int reflected;

  const IncomingHitResult({
    required this.afterMitigation,
    required this.blocked,
    required this.toShield,
    required this.reflected,
  });
}

// Every combat formula from the vault's 07_Balance_and_Formulas/Combat
// Formulas.md, as pure functions so they can be unit tested on their own
// (see damage_formula_test.dart). CombatService and StatusEffectService do
// the DB work around them.
class DamageFormula {
  static const armorReductionCap = 0.75;
  static const playerResistCap = 0.75;
  static const enemyResistCap = 1.0;
  static const resistFloor = -1.0;
  static const freezeDamageTakenMultiplier = 0.75;

  // K = 40 × 1.5^(zone tier − 1): the same Armor counts for less in harder
  // zones, matching gear's own ×1.5-per-tier base-stat curve.
  static double armorK(int zoneTier) =>
      40 * pow(1.5, max(1, zoneTier) - 1).toDouble();

  // armor / (armor + K), capped at 75%.
  static double armorReduction(double armor, int zoneTier) {
    if (armor <= 0) return 0;
    return min(armorReductionCap, armor / (armor + armorK(zoneTier)));
  }

  // Players can't be immune (cap 75%); enemies can (cap 100%). Weaknesses
  // at most double damage (floor −100%).
  static double clampResist(double resist, {required bool isPlayer}) => resist
      .clamp(resistFloor, isPlayer ? playerResistCap : enemyResistCap)
      .toDouble();

  // Step 4 of the hit order: Physical goes through Armor, every element
  // through resist % (already clamped by the caller's side).
  static double mitigate(
    double amount,
    DamageType damageType, {
    required double armor,
    required double resist,
    required int zoneTier,
  }) {
    if (damageType == DamageType.physical) {
      return amount * (1 - armorReduction(armor, zoneTier));
    }
    return amount * (1 - resist);
  }

  // Step 6: nearest whole number, at least 1 if anything got through.
  static int roundHit(double amount) {
    if (amount <= 0) return 0;
    return max(1, amount.round());
  }

  // Lifesteal and reflection: nearest whole number, no minimum.
  static int roundNoMinimum(double amount) => amount <= 0 ? 0 : amount.round();

  // Steps 1–3: attack power × multiplier, × crit multiplier on a crit.
  static double rawOutgoing({
    required double attackPower,
    required double damageMultiplier,
    required bool isCrit,
    required double critMultiplier,
  }) =>
      attackPower * damageMultiplier * (isCrit ? critMultiplier : 1);

  // Steps 4–6, shared by direct hits and every DoT tick (B6: a tick runs
  // these when it lands, against the target's defenses at that moment).
  static int landHit(
    double raw,
    DamageType damageType, {
    required double targetArmor,
    required double targetResist,
    required int zoneTier,
    required bool targetFrozen,
  }) {
    var amount = mitigate(raw, damageType,
        armor: targetArmor, resist: targetResist, zoneTier: zoneTier);
    if (targetFrozen) amount *= freezeDamageTakenMultiplier;
    return roundHit(amount);
  }

  // The full outgoing hit (player → enemy), steps 1–6.
  static int outgoingHit({
    required double attackPower,
    required double damageMultiplier,
    required DamageType damageType,
    required bool isCrit,
    required double critMultiplier,
    required double targetArmor,
    required double targetResist,
    required int zoneTier,
    bool targetFrozen = false,
  }) =>
      landHit(
        rawOutgoing(
          attackPower: attackPower,
          damageMultiplier: damageMultiplier,
          isCrit: isCrit,
          critMultiplier: critMultiplier,
        ),
        damageType,
        targetArmor: targetArmor,
        targetResist: targetResist,
        zoneTier: zoneTier,
        targetFrozen: targetFrozen,
      );

  // The incoming hit (enemy → player) up to the shield: mitigation, then
  // the block roll (stops the whole hit), then reflection off what's left.
  // Enemies never crit.
  static IncomingHitResult incomingHit({
    required int damage,
    required DamageType damageType,
    required double playerArmor,
    required double playerResist,
    required int zoneTier,
    required bool blocked,
    required double reflection,
  }) {
    final mitigated = roundHit(mitigate(damage.toDouble(), damageType,
        armor: playerArmor, resist: playerResist, zoneTier: zoneTier));
    if (blocked || mitigated <= 0) {
      return IncomingHitResult(
          afterMitigation: mitigated,
          blocked: blocked,
          toShield: 0,
          reflected: 0);
    }
    return IncomingHitResult(
      afterMitigation: mitigated,
      blocked: false,
      toShield: mitigated,
      reflected: roundNoMinimum(mitigated * max(0, reflection)),
    );
  }

  // Lifesteal heal off the HP a hit actually removed (user decision
  // 2026-12-24: overkill doesn't heal), never past max HP.
  static int lifestealHeal({
    required int damageDone,
    required double lifeSteal,
    required int currentHealth,
    required int maxHealth,
  }) {
    if (currentHealth <= 0) return 0;
    final heal = roundNoMinimum(damageDone * max(0, lifeSteal));
    return max(0, min(heal, maxHealth - currentHealth));
  }

  // Cooldown reduction is capped at 50% (user decision 2026-12-24).
  static const cooldownReductionCap = 0.5;
  static double cooldownMultiplier(double cooldownReduction) =>
      1 - cooldownReduction.clamp(0, cooldownReductionCap).toDouble();
}
