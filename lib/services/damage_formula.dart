import 'dart:math';

import 'package:questvale/helpers/shared_enums.dart';

// The three kinds of damage the player can cause (vault: Combat Formulas,
// Damage Sources, B10). Every class rule about "never crits / never reacts
// / never spends Openings" follows from this table, so callers ask the
// source instead of re-deciding per skill.
enum DamageSource {
  // Every hit a cast makes at the moment of casting: basic attack, skills,
  // area hits, hybrid parts, second targets, splash, overkill jumps.
  cast,
  // Player damage that fires later on its own: DoT ticks, retaliation,
  // gear reflection, lingering repeat hits, reaction damage.
  selfFiring,
  // An enemy's attack turned onto another enemy or itself.
  redirected;

  // Crit and Exposed. Enemy attacks never crit, so redirects don't either.
  bool get canCrit => this == DamageSource.cast;

  // Reactions (Thermal Shock) and spending Openings.
  bool get triggersReactions => this == DamageSource.cast;

  // Damage-type % and the rest of the +% damage pool. A redirected attack
  // only gets Redirect Damage %.
  bool get getsDamageBonusPool => this != DamageSource.redirected;

  // Lifesteal now covers every self-firing hit too (B10).
  bool get lifesteals => this != DamageSource.redirected;

  // Only attacking casts pause the Rogue's Shadow refill.
  bool get pausesShadowRefill => this == DamageSource.cast;

  // For effects that need "a player hit" (Opening spends and the like).
  bool get countsAsPlayerHit => this == DamageSource.cast;
}

// An enemy's hit on the player, resolved up to the shield (see
// DamageFormula.incomingHit).
class IncomingHitResult {
  // The attack after step 0 (the damage-reduction pool), before Armor or
  // resist: the number an enemy nameplate shows for its next attack.
  final int afterReduction;
  // Damage after Armor/resist and the block roll; what reflection reads.
  final int afterMitigation;
  final bool blocked;
  // What reaches the shield (0 when blocked).
  final int toShield;
  // Damage reflected back at the attacker (B6: reflection % of the damage
  // after block, rounded with no minimum).
  final int reflected;

  const IncomingHitResult({
    required this.afterReduction,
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
  // Crit chance past 100% is wasted (B10).
  static const critChanceCap = 1.0;
  // Step 0 of the hit order: every effect that shrinks an attack adds into
  // one pool, capped at 75%. Only Artifacts raise the cap, +5% each, to a
  // hard ceiling of 90% (B10).
  static const damageReductionBaseCap = 0.75;
  static const damageReductionRaisePerArtifact = 0.05;
  static const damageReductionCeiling = 0.90;

  static double damageReductionCap({int artifactRaises = 0}) => min(
      damageReductionCeiling,
      damageReductionBaseCap +
          max(0, artifactRaises) * damageReductionRaisePerArtifact);

  // Adds every damage-reduction source into one pool, clamped to
  // 0..[cap]. Sources are fractions (0.2 = 20% less damage).
  static double pooledDamageReduction(Iterable<double> sources,
      {double cap = damageReductionBaseCap}) {
    final total = sources.fold<double>(0, (sum, s) => sum + s);
    return total.clamp(0.0, cap).toDouble();
  }

  // Step 0: the attack after the damage-reduction pool, rounded like any
  // hit (minimum 1 if anything is left). What a nameplate shows.
  static int reducedAttack(int damage, double damageReduction) =>
      roundHit(damage * (1 - damageReduction.clamp(0.0, 1.0)));

  // Every "+X% damage" line that applies to a hit adds into one pool
  // (B10), applied once as × (1 + pool). Never below × 0.
  static double damageBonusMultiplier(Iterable<double> lines) =>
      max(0, 1 + lines.fold<double>(0, (sum, l) => sum + l)).toDouble();

  // Crit chance, with any per-target bonus (Exposed), capped at 100%.
  static double cappedCritChance(double chance) =>
      chance.clamp(0.0, critChanceCap).toDouble();

  // Penetration ignores a share of the target's *positive* Armor or resist;
  // a weakness (negative resist) is never touched (B10). [penetration] is
  // clamped to 0..100%.
  static double penetrate(double defence, double penetration) {
    if (defence <= 0) return defence;
    return defence * (1 - penetration.clamp(0.0, 1.0));
  }

  // Share of Armor a hit ignores: gear Penetration plus the skill's own
  // armor piercing (Rampage, Eviscerate…), capped at 100% (B10).
  static double armorIgnored(double penetration, {double armorPiercing = 0}) =>
      (max(0.0, penetration) + max(0.0, armorPiercing))
          .clamp(0.0, 1.0)
          .toDouble();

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

  // Steps 1–3: [attackPower] (already × (1 + the +% damage pool)) × the
  // skill's multiplier, × the crit multiplier on a crit.
  static double rawOutgoing({
    required double attackPower,
    required double damageMultiplier,
    required bool isCrit,
    required double critMultiplier,
  }) =>
      attackPower * damageMultiplier * (isCrit ? critMultiplier : 1);

  // Step 0, then steps 4–6, shared by direct hits and every DoT tick (B6:
  // a tick runs these when it lands, against the target's defenses at
  // that moment). [damageReduction] is the attacker's pooled step-0
  // reduction (already capped); [armorPenetration] and [resistPenetration]
  // the share of the target's positive Armor / resist ignored.
  static int landHit(
    double raw,
    DamageType damageType, {
    required double targetArmor,
    required double targetResist,
    required int zoneTier,
    required bool targetFrozen,
    double damageReduction = 0,
    double armorPenetration = 0,
    double resistPenetration = 0,
    double frozenTaken = freezeDamageTakenMultiplier,
  }) {
    var amount = raw * (1 - damageReduction.clamp(0.0, 1.0));
    amount = mitigate(amount, damageType,
        armor: penetrate(targetArmor, armorPenetration),
        resist: penetrate(targetResist, resistPenetration),
        zoneTier: zoneTier);
    // [frozenTaken]: Freeze's damage-taken multiplier (×1.25 under
    // Ember Caverns' Heat; ZoneModifiers.frozenTaken).
    if (targetFrozen) amount *= frozenTaken;
    return roundHit(amount);
  }

  // The full outgoing hit (player → enemy), step 0 and steps 1–6.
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
    double damageReduction = 0,
    double armorPenetration = 0,
    double resistPenetration = 0,
    double frozenTaken = freezeDamageTakenMultiplier,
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
        damageReduction: damageReduction,
        armorPenetration: armorPenetration,
        resistPenetration: resistPenetration,
        frozenTaken: frozenTaken,
      );

  // The incoming hit (enemy → player) up to the shield: step 0 (the pooled
  // [damageReduction], already capped), mitigation, then the block roll
  // (stops the whole hit), then reflection off what's left. Enemies never
  // crit.
  static IncomingHitResult incomingHit({
    required int damage,
    required DamageType damageType,
    required double playerArmor,
    required double playerResist,
    required int zoneTier,
    required bool blocked,
    required double reflection,
    double damageReduction = 0,
  }) {
    final reduced = damage * (1 - damageReduction.clamp(0.0, 1.0));
    final mitigated = roundHit(mitigate(reduced, damageType,
        armor: playerArmor, resist: playerResist, zoneTier: zoneTier));
    final afterReduction = roundHit(reduced);
    if (blocked || mitigated <= 0) {
      return IncomingHitResult(
          afterReduction: afterReduction,
          afterMitigation: mitigated,
          blocked: blocked,
          toShield: 0,
          reflected: 0);
    }
    return IncomingHitResult(
      afterReduction: afterReduction,
      afterMitigation: mitigated,
      blocked: false,
      toShield: mitigated,
      reflected: roundNoMinimum(mitigated * max(0, reflection)),
    );
  }

  // Lifesteal earned by one hit of [source] that removed [damageDone] HP:
  // rounded with no minimum, nothing for redirected attacks.
  static int lifestealFor(int damageDone, double lifeSteal,
          {DamageSource source = DamageSource.cast}) =>
      source.lifesteals ? roundNoMinimum(damageDone * max(0, lifeSteal)) : 0;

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
