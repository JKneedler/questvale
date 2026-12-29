import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';

class PlayerStatModifierStats {
  final double baseAttackPower;
  final double physicalDamageMultiplier;
  final double fireDamageMultiplier;
  final double iceDamageMultiplier;
  final double poisonDamageMultiplier;
  final double additionalCritChancePercentage;
  final double additionalCritDamagePercentage;
  final double lifeStealPercentage;
  final double additionalStatusEffectDurationMultiplier;
  final double baseArmor;
  final double maxHealthPercentage;
  final double cooldownReductionPercentage;
  final double additionalFlaskPotencyPercentage;
  final double damageReflectionPercentage;
  final double blockChancePercentage;
  final double expGainMultiplier;
  final double goldGainMultiplier;
  final double fireResistPercentage;
  final double iceResistPercentage;
  final double poisonResistPercentage;
  final double penetrationPercentage;
  final double tenacityPercentage;
  final double eliteBossDamageMultiplier;
  final double burnDamageMultiplier;
  final double shieldStrengthMultiplier;
  final double counterDamageMultiplier;
  final double lowHealthDamageMultiplier;
  final double ambushDamageMultiplier;
  final double venomPotencyMultiplier;
  final double redirectDamageMultiplier;
  // Passive-only (C10): Blazing Spirit's +% Fire damage per Burning enemy,
  // and Crystal Skin's damage reduction while any enemy is Slowed/Frozen.
  final double burningEnemyFireDamage;
  final double controlledDamageReduction;
  final double cadenceDamagePerStack;
  final double hearthfirePerMote;
  final double wintersHeartPerMote;
  final double reactionDamage;
  final double burnStackCapBonus;
  final double perfectBalanceDamage;
  // Hot-Blooded: +% Rage from hits on you (and DoT ticks).
  final double rageGain;
  final double bloodlustCap;
  final double unyieldingHeal;
  final double momentumPerStack;
  final double fortressArmor;
  final double fortressRetaliation;
  final double bloodthirstLifesteal;
  final double smolderingWrath;
  final double frenzyPerStack;
  final double coldFury;
  final double ironcladOpening;
  final double shieldCapBonus;
  final double undyingRage;
  final double masterOfTheField;
  final double trickDamage;
  final double trickRefill;
  final double opportunistDamage;
  final double poisonDurationBonus;
  final double poisonWeakeningPerStack;
  final double unseen;
  final double exposedDurationBonus;
  final double dirtyFighting;
  final double deepShadows;
  final double creepingVenom;
  final double overflow;
  final double executioner;
  final double poisonStackCapBonus;
  final double masterOfTricks;

  PlayerStatModifierStats({
    required this.baseAttackPower,
    required this.physicalDamageMultiplier,
    required this.fireDamageMultiplier,
    required this.iceDamageMultiplier,
    required this.poisonDamageMultiplier,
    required this.additionalCritChancePercentage,
    required this.additionalCritDamagePercentage,
    required this.lifeStealPercentage,
    required this.additionalStatusEffectDurationMultiplier,
    required this.baseArmor,
    required this.maxHealthPercentage,
    required this.cooldownReductionPercentage,
    required this.additionalFlaskPotencyPercentage,
    required this.damageReflectionPercentage,
    required this.blockChancePercentage,
    required this.expGainMultiplier,
    required this.goldGainMultiplier,
    required this.fireResistPercentage,
    required this.iceResistPercentage,
    required this.poisonResistPercentage,
    required this.penetrationPercentage,
    required this.tenacityPercentage,
    required this.eliteBossDamageMultiplier,
    required this.burnDamageMultiplier,
    required this.shieldStrengthMultiplier,
    required this.counterDamageMultiplier,
    required this.lowHealthDamageMultiplier,
    required this.ambushDamageMultiplier,
    required this.venomPotencyMultiplier,
    required this.redirectDamageMultiplier,
    this.burningEnemyFireDamage = 0,
    this.controlledDamageReduction = 0,
    this.cadenceDamagePerStack = 0,
    this.hearthfirePerMote = 0,
    this.wintersHeartPerMote = 0,
    this.reactionDamage = 0,
    this.burnStackCapBonus = 0,
    this.perfectBalanceDamage = 0,
    this.rageGain = 0,
    this.bloodlustCap = 0,
    this.unyieldingHeal = 0,
    this.momentumPerStack = 0,
    this.fortressArmor = 0,
    this.fortressRetaliation = 0,
    this.bloodthirstLifesteal = 0,
    this.smolderingWrath = 0,
    this.frenzyPerStack = 0,
    this.coldFury = 0,
    this.ironcladOpening = 0,
    this.shieldCapBonus = 0,
    this.undyingRage = 0,
    this.masterOfTheField = 0,
    this.trickDamage = 0,
    this.trickRefill = 0,
    this.opportunistDamage = 0,
    this.poisonDurationBonus = 0,
    this.poisonWeakeningPerStack = 0,
    this.unseen = 0,
    this.exposedDurationBonus = 0,
    this.dirtyFighting = 0,
    this.deepShadows = 0,
    this.creepingVenom = 0,
    this.overflow = 0,
    this.executioner = 0,
    this.poisonStackCapBonus = 0,
    this.masterOfTricks = 0,
  });

  // Equipment and equipped passive skills both feed this same accumulator
  // (Skill System Foundations ticket, subtask 5) — the only difference is
  // where a StatModifier's value comes from: equipment-sourced ones scale
  // by the item's own tier (equipmentTierValue), passive-sourced ones carry
  // the skill's own value at its level (PassiveStatModifier.value — see
  // BasePassiveSkill.statModifiers). passiveModifiers defaults to empty so
  // every existing non-passive call site is unaffected.
  static PlayerStatModifierStats fromStatModifiers(
    List<Equipment> equipments, {
    List<PassiveStatModifier> passiveModifiers = const [],
  }) {
    double baseAttackPower = 0;
    double physicalDamageMultiplier = 0;
    double fireDamageMultiplier = 0;
    double iceDamageMultiplier = 0;
    double poisonDamageMultiplier = 0;
    double additionalCritChancePercentage = 0;
    double additionalCritDamagePercentage = 0;
    double lifeStealPercentage = 0;
    double additionalStatusEffectDurationMultiplier = 0;
    double baseArmor = 0;
    double maxHealthPercentage = 0;
    double cooldownReductionPercentage = 0;
    double additionalFlaskPotencyPercentage = 0;
    double damageReflectionPercentage = 0;
    double blockChancePercentage = 0;
    double expGainMultiplier = 0;
    double goldGainMultiplier = 0;
    double fireResistPercentage = 0;
    double iceResistPercentage = 0;
    double poisonResistPercentage = 0;
    double penetrationPercentage = 0;
    double tenacityPercentage = 0;
    double eliteBossDamageMultiplier = 0;
    double burnDamageMultiplier = 0;
    double shieldStrengthMultiplier = 0;
    double counterDamageMultiplier = 0;
    double lowHealthDamageMultiplier = 0;
    double ambushDamageMultiplier = 0;
    double venomPotencyMultiplier = 0;
    double redirectDamageMultiplier = 0;
    double burningEnemyFireDamage = 0;
    double controlledDamageReduction = 0;
    double cadenceDamagePerStack = 0;
    double hearthfirePerMote = 0;
    double wintersHeartPerMote = 0;
    double reactionDamage = 0;
    double burnStackCapBonus = 0;
    double perfectBalanceDamage = 0;
    double rageGain = 0;
    double bloodlustCap = 0;
    double unyieldingHeal = 0;
    double momentumPerStack = 0;
    double fortressArmor = 0;
    double fortressRetaliation = 0;
    double bloodthirstLifesteal = 0;
    double smolderingWrath = 0;
    double frenzyPerStack = 0;
    double coldFury = 0;
    double ironcladOpening = 0;
    double shieldCapBonus = 0;
    double undyingRage = 0;
    double masterOfTheField = 0;
    double trickDamage = 0;
    double trickRefill = 0;
    double opportunistDamage = 0;
    double poisonDurationBonus = 0;
    double poisonWeakeningPerStack = 0;
    double unseen = 0;
    double exposedDurationBonus = 0;
    double dirtyFighting = 0;
    double deepShadows = 0;
    double creepingVenom = 0;
    double overflow = 0;
    double executioner = 0;
    double poisonStackCapBonus = 0;
    double masterOfTricks = 0;

    // One accumulation switch shared by both sources below — each source
    // resolves its own `value` (equipmentTierValue vs the passive's own value)
    // before calling in, so this only ever deals with "how does this
    // StatModifierType affect the totals", not where the number came from.
    void accumulate(StatModifierType type, double value) {
      switch (type) {
        case StatModifierType.attackPower:
          baseAttackPower += value;
          break;
        case StatModifierType.physicalDamage:
          physicalDamageMultiplier += value;
          break;
        case StatModifierType.fireDamage:
          fireDamageMultiplier += value;
          break;
        case StatModifierType.iceDamage:
          iceDamageMultiplier += value;
          break;
        case StatModifierType.poisonDamage:
          poisonDamageMultiplier += value;
          break;
        case StatModifierType.critChance:
          additionalCritChancePercentage += value;
          break;
        case StatModifierType.critDamage:
          additionalCritDamagePercentage += value;
          break;
        case StatModifierType.lifeSteal:
          lifeStealPercentage += value;
          break;
        case StatModifierType.statusEffectDuration:
          additionalStatusEffectDurationMultiplier += value;
          break;
        case StatModifierType.armor:
          baseArmor += value;
          break;
        case StatModifierType.health:
          maxHealthPercentage += value;
          break;
        case StatModifierType.cooldown:
          cooldownReductionPercentage += value;
          break;
        case StatModifierType.flaskPotency:
          additionalFlaskPotencyPercentage += value;
          break;
        case StatModifierType.damageReflection:
          damageReflectionPercentage += value;
          break;
        case StatModifierType.blockChance:
          blockChancePercentage += value;
          break;
        case StatModifierType.expGain:
          expGainMultiplier += value;
          break;
        case StatModifierType.goldGain:
          goldGainMultiplier += value;
          break;
        case StatModifierType.fireResist:
          fireResistPercentage += value;
          break;
        case StatModifierType.iceResist:
          iceResistPercentage += value;
          break;
        case StatModifierType.poisonResist:
          poisonResistPercentage += value;
          break;
        case StatModifierType.elementalDamage:
          // Fire & Ice Damage %: adds to both elements (vault: Equipment
          // Modifiers, the Duelist's line).
          fireDamageMultiplier += value;
          iceDamageMultiplier += value;
          break;
        case StatModifierType.penetration:
          penetrationPercentage += value;
          break;
        case StatModifierType.tenacity:
          tenacityPercentage += value;
          break;
        case StatModifierType.eliteBossDamage:
          eliteBossDamageMultiplier += value;
          break;
        case StatModifierType.burnDamage:
          burnDamageMultiplier += value;
          break;
        case StatModifierType.shieldStrength:
          shieldStrengthMultiplier += value;
          break;
        case StatModifierType.counterDamage:
          counterDamageMultiplier += value;
          break;
        case StatModifierType.lowHealthDamage:
          lowHealthDamageMultiplier += value;
          break;
        case StatModifierType.ambushDamage:
          ambushDamageMultiplier += value;
          break;
        case StatModifierType.venomPotency:
          venomPotencyMultiplier += value;
          break;
        case StatModifierType.redirectDamage:
          redirectDamageMultiplier += value;
          break;
        case StatModifierType.burningEnemyFireDamage:
          burningEnemyFireDamage += value;
          break;
        case StatModifierType.controlledDamageReduction:
          controlledDamageReduction += value;
          break;
        case StatModifierType.cadenceDamagePerStack:
          cadenceDamagePerStack += value;
          break;
        case StatModifierType.hearthfirePerMote:
          hearthfirePerMote += value;
          break;
        case StatModifierType.wintersHeartPerMote:
          wintersHeartPerMote += value;
          break;
        case StatModifierType.reactionDamage:
          reactionDamage += value;
          break;
        case StatModifierType.burnStackCapBonus:
          burnStackCapBonus += value;
          break;
        case StatModifierType.perfectBalanceDamage:
          perfectBalanceDamage += value;
          break;
        case StatModifierType.rageGain:
          rageGain += value;
          break;
        case StatModifierType.bloodlustCap:
          bloodlustCap += value;
          break;
        case StatModifierType.unyieldingHeal:
          unyieldingHeal += value;
          break;
        case StatModifierType.momentumPerStack:
          momentumPerStack += value;
          break;
        case StatModifierType.fortressArmor:
          fortressArmor += value;
          break;
        case StatModifierType.fortressRetaliation:
          fortressRetaliation += value;
          break;
        case StatModifierType.bloodthirstLifesteal:
          bloodthirstLifesteal += value;
          break;
        case StatModifierType.smolderingWrath:
          smolderingWrath += value;
          break;
        case StatModifierType.frenzyPerStack:
          frenzyPerStack += value;
          break;
        case StatModifierType.coldFury:
          coldFury += value;
          break;
        case StatModifierType.ironcladOpening:
          ironcladOpening += value;
          break;
        case StatModifierType.shieldCapBonus:
          shieldCapBonus += value;
          break;
        case StatModifierType.undyingRage:
          undyingRage += value;
          break;
        case StatModifierType.masterOfTheField:
          masterOfTheField += value;
          break;
        case StatModifierType.trickDamage:
          trickDamage += value;
          break;
        case StatModifierType.trickRefill:
          trickRefill += value;
          break;
        case StatModifierType.opportunistDamage:
          opportunistDamage += value;
          break;
        case StatModifierType.poisonDurationBonus:
          poisonDurationBonus += value;
          break;
        case StatModifierType.poisonWeakeningPerStack:
          poisonWeakeningPerStack += value;
          break;
        case StatModifierType.unseen:
          unseen += value;
          break;
        case StatModifierType.exposedDurationBonus:
          exposedDurationBonus += value;
          break;
        case StatModifierType.dirtyFighting:
          dirtyFighting += value;
          break;
        case StatModifierType.deepShadows:
          deepShadows += value;
          break;
        case StatModifierType.creepingVenom:
          creepingVenom += value;
          break;
        case StatModifierType.overflow:
          overflow += value;
          break;
        case StatModifierType.executioner:
          executioner += value;
          break;
        case StatModifierType.poisonStackCapBonus:
          poisonStackCapBonus += value;
          break;
        case StatModifierType.masterOfTricks:
          masterOfTricks += value;
          break;
      }
    }

    for (var equipment in equipments) {
      // The item's own base Attack (weapons) and Armor (armor pieces) —
      // these never reached combat before; only modifiers did.
      baseAttackPower += equipment.attackPower;
      baseArmor += equipment.armorValue;
      // A weapon type's second base stat (wand & focus, daggers).
      cooldownReductionPercentage +=
          equipment.type.baseCooldownReduction(equipment.tier);
      additionalCritChancePercentage +=
          equipment.type.baseCritChance(equipment.tier);
      for (var statModifier in equipment.statModifiers) {
        accumulate(statModifier.type,
            statModifier.type.equipmentTierValue(equipment.tier));
      }
      // Socketed runes: worth their own rarity, not the item's tier
      // (vault: Runes/Overview, "Values").
      for (var rune in equipment.runes) {
        accumulate(rune.type, rune.value);
      }
    }
    for (var passive in passiveModifiers) {
      accumulate(passive.type, passive.value);
    }

    return PlayerStatModifierStats(
      baseAttackPower: baseAttackPower,
      physicalDamageMultiplier: physicalDamageMultiplier,
      fireDamageMultiplier: fireDamageMultiplier,
      iceDamageMultiplier: iceDamageMultiplier,
      poisonDamageMultiplier: poisonDamageMultiplier,
      additionalCritChancePercentage: additionalCritChancePercentage,
      additionalCritDamagePercentage: additionalCritDamagePercentage,
      lifeStealPercentage: lifeStealPercentage,
      additionalStatusEffectDurationMultiplier:
          additionalStatusEffectDurationMultiplier,
      baseArmor: baseArmor,
      maxHealthPercentage: maxHealthPercentage,
      cooldownReductionPercentage: cooldownReductionPercentage,
      additionalFlaskPotencyPercentage: additionalFlaskPotencyPercentage,
      damageReflectionPercentage: damageReflectionPercentage,
      blockChancePercentage: blockChancePercentage,
      expGainMultiplier: expGainMultiplier,
      goldGainMultiplier: goldGainMultiplier,
      fireResistPercentage: fireResistPercentage,
      iceResistPercentage: iceResistPercentage,
      poisonResistPercentage: poisonResistPercentage,
      penetrationPercentage: penetrationPercentage,
      tenacityPercentage: tenacityPercentage,
      eliteBossDamageMultiplier: eliteBossDamageMultiplier,
      burnDamageMultiplier: burnDamageMultiplier,
      shieldStrengthMultiplier: shieldStrengthMultiplier,
      counterDamageMultiplier: counterDamageMultiplier,
      lowHealthDamageMultiplier: lowHealthDamageMultiplier,
      ambushDamageMultiplier: ambushDamageMultiplier,
      venomPotencyMultiplier: venomPotencyMultiplier,
      redirectDamageMultiplier: redirectDamageMultiplier,
      burningEnemyFireDamage: burningEnemyFireDamage,
      controlledDamageReduction: controlledDamageReduction,
      cadenceDamagePerStack: cadenceDamagePerStack,
      hearthfirePerMote: hearthfirePerMote,
      wintersHeartPerMote: wintersHeartPerMote,
      reactionDamage: reactionDamage,
      burnStackCapBonus: burnStackCapBonus,
      perfectBalanceDamage: perfectBalanceDamage,
      rageGain: rageGain,
      bloodlustCap: bloodlustCap,
      unyieldingHeal: unyieldingHeal,
      momentumPerStack: momentumPerStack,
      fortressArmor: fortressArmor,
      fortressRetaliation: fortressRetaliation,
      bloodthirstLifesteal: bloodthirstLifesteal,
      smolderingWrath: smolderingWrath,
      frenzyPerStack: frenzyPerStack,
      coldFury: coldFury,
      ironcladOpening: ironcladOpening,
      shieldCapBonus: shieldCapBonus,
      undyingRage: undyingRage,
      masterOfTheField: masterOfTheField,
      trickDamage: trickDamage,
      trickRefill: trickRefill,
      opportunistDamage: opportunistDamage,
      poisonDurationBonus: poisonDurationBonus,
      poisonWeakeningPerStack: poisonWeakeningPerStack,
      unseen: unseen,
      exposedDurationBonus: exposedDurationBonus,
      dirtyFighting: dirtyFighting,
      deepShadows: deepShadows,
      creepingVenom: creepingVenom,
      overflow: overflow,
      executioner: executioner,
      poisonStackCapBonus: poisonStackCapBonus,
      masterOfTricks: masterOfTricks,
    );
  }
}
