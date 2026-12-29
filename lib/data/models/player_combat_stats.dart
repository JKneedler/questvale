import 'dart:math';

import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/damage_formula.dart';

class PlayerCombatStats {
  late PlayerStatModifierStats statModifierStats;
  final int playerLevel;
  final CharacterClass characterClass;
  // The running misc potions' resist, Tenacity and Status Duration
  // (PotionService.bonusesFor; C3). Their +% damage and damage reduction
  // are read by StatusEffectService instead, beside the Shrine's.
  final PotionBonuses potionBonuses;

  // passiveModifiers is pre-flattened by the caller (see
  // PlayerCubit.loadCharacter — one BasePassiveSkill.statModifiers(...)
  // call per equipped passive CharacterSkill, concatenated) rather than
  // this class knowing about BasePassiveSkill/SkillService itself; it stays
  // a plain stats/data object, same as it already is for equipments.
  PlayerCombatStats({
    required this.playerLevel,
    required this.characterClass,
    required List<Equipment> equipments,
    List<PassiveStatModifier> passiveModifiers = const [],
    this.potionBonuses = PotionBonuses.none,
  }) {
    statModifierStats = PlayerStatModifierStats.fromStatModifiers(equipments,
        passiveModifiers: passiveModifiers);
  }

  // Attack power with each type's +% damage pool (no extra lines): what
  // the stat sheets show, and what a skill of that type scales from.
  double get physicalAttackPower => attackPowerWith(DamageType.physical);
  double get fireAttackPower => attackPowerWith(DamageType.fire);
  double get iceAttackPower => attackPowerWith(DamageType.ice);
  double get poisonAttackPower => attackPowerWith(DamageType.poison);

  double get baseAttackPower => statModifierStats.baseAttackPower;

  // The damage-type % line for [damageType] (Elemental Damage % is
  // already summed into Fire and Ice).
  double typeDamageBonus(DamageType damageType) {
    switch (damageType) {
      case DamageType.physical:
        return statModifierStats.physicalDamageMultiplier;
      case DamageType.fire:
        return statModifierStats.fireDamageMultiplier;
      case DamageType.ice:
        return statModifierStats.iceDamageMultiplier;
      case DamageType.poison:
        return statModifierStats.poisonDamageMultiplier;
    }
  }

  // Every "+X% damage" line that applies to one hit, as a list to add into
  // the one +% damage pool (vault: Combat Formulas, B10): the damage-type
  // %, Elite & Boss Damage % against an elite or boss, then whatever the
  // caller adds ([extraLines]: narrower gear lines such as Burn Damage %,
  // passives, self-buffs). A redirected enemy attack gets none of these,
  // only Redirect Damage %.
  List<double> damageBonusLines(
    DamageType damageType, {
    DamageSource source = DamageSource.cast,
    bool targetIsEliteOrBoss = false,
    Iterable<double> extraLines = const [],
  }) {
    if (!source.getsDamageBonusPool) {
      return [statModifierStats.redirectDamageMultiplier];
    }
    return [
      typeDamageBonus(damageType),
      if (targetIsEliteOrBoss) statModifierStats.eliteBossDamageMultiplier,
      ...extraLines,
    ];
  }

  // Base attack power × (1 + the +% damage pool), steps 1 of the outgoing
  // hit. Only the skill multiplier, crit, the counter bonus, Armor/resist
  // and Freeze multiply on top of this.
  double attackPowerWith(
    DamageType damageType, {
    DamageSource source = DamageSource.cast,
    bool targetIsEliteOrBoss = false,
    Iterable<double> extraLines = const [],
  }) =>
      baseAttackPower *
      DamageFormula.damageBonusMultiplier(damageBonusLines(damageType,
          source: source,
          targetIsEliteOrBoss: targetIsEliteOrBoss,
          extraLines: extraLines));

  // A skill's declared SkillDamageType as attack power with that type's
  // +% damage pool.
  double attackPowerFor(SkillDamageType damageType) =>
      attackPowerWith(damageTypeFor(damageType));

  // Capped at 100% (B10); chance past it is wasted.
  double get critChance => critChanceWith();
  // Crit chance with a per-target bonus (Exposed's +25%), still capped.
  double critChanceWith({double bonus = 0}) =>
      DamageFormula.cappedCritChance(BASE_CRIT_CHANCE +
          statModifierStats.additionalCritChancePercentage +
          bonus);
  // The uncapped total, so a stat sheet can say when chance is wasted.
  double get uncappedCritChance =>
      BASE_CRIT_CHANCE + statModifierStats.additionalCritChancePercentage;
  // Share of the target's positive Armor and resist ignored (gear
  // Penetration), 0..100%. Skills with their own armor piercing add to it
  // through DamageFormula.armorIgnored.
  double get penetration =>
      statModifierStats.penetrationPercentage.clamp(0.0, 1.0).toDouble();
  // How many Artifacts raise the damage-reduction cap. Artifacts aren't
  // built yet, so it's 0 and the cap is the base 75%.
  int get damageReductionCapRaises => 0;
  // The player's damage-reduction cap (step 0 of the hit order).
  double get damageReductionCap => DamageFormula.damageReductionCap(
      artifactRaises: damageReductionCapRaises);
  double get critDamage =>
      BASE_CRIT_DAMAGE_MULTIPLIER +
      statModifierStats.additionalCritDamagePercentage;
  double get lifeSteal => statModifierStats.lifeStealPercentage;
  // Statuses the player puts on enemies last this much longer (Status
  // Duration gear, B10). Never self-buffs, markers or Shield.
  double get statusDurationMultiplier =>
      1 +
      max(
          0.0,
          statModifierStats.additionalStatusEffectDurationMultiplier +
              potionBonuses.statusDuration);
  // Enemy statuses on the player last this much shorter (Tenacity, B10),
  // capped at 75% shorter so gear never makes the player immune.
  static const tenacityCap = 0.75;
  double get tenacityMultiplier =>
      1 -
      (statModifierStats.tenacityPercentage + potionBonuses.tenacity)
          .clamp(0.0, tenacityCap);
  // Venom Potency %: grows Poison's weakening of enemy attacks.
  // Venomcraft's +1% per stack joins it as its share of the 2% base (+50%),
  // so the whole weakening is one figure; gear's % doesn't grow that part.
  static const poisonBasePerStack = 0.02;
  double get venomPotency =>
      statModifierStats.venomPotencyMultiplier +
      statModifierStats.poisonWeakeningPerStack / poisonBasePerStack;

  // Hours Lethality adds to the Rogue's Exposed.
  Duration get exposedDurationBonus =>
      Duration(minutes: (statModifierStats.exposedDurationBonus * 60).round());

  // Hours Venomcraft adds to the Rogue's Poison.
  Duration get poisonDurationBonus =>
      Duration(minutes: (statModifierStats.poisonDurationBonus * 60).round());

  // The most Burn stacks the player's Burns hold: 10, 15 with Eternal Flame
  // (vault: Mage skill tree, Tier 5).
  // The most Poison stacks the Rogue's Poison reaches (Pandemic raises it
  // at Tier 5).
  int get poisonStackCap =>
      StatusEffectType.poison.stackCap +
      statModifierStats.poisonStackCapBonus.round();

  int get burnStackCap =>
      StatusEffectType.burn.stackCap +
      statModifierStats.burnStackCapBonus.round();
  // Gear Armor, × (1 + Fortress's +% Armor).
  double get armor =>
      statModifierStats.baseArmor * (1 + statModifierStats.fortressArmor);
  // × (1 + Shield Strength %) on every shield the player gains (gear and
  // Kindling Spirit; vault: Mage skill tree).
  double get shieldStrengthMultiplier =>
      1 + statModifierStats.shieldStrengthMultiplier;
  // The single source of truth for max HP: the class base plus the class's
  // per-level gain for each level past 1 (vault: Level Base Values), raised
  // by gear's Max HP % (vault: Equipment Modifiers — Max HP is a percentage,
  // so it's worth the same share to every class).
  // Rounded to int: it feeds int-typed sinks (QvBar.maxValue, the
  // applyEnemyAttackDamage clamp).
  int get maxHealth => ((characterClass.baseMaxHealth +
              characterClass.healthPerLevel * (playerLevel - 1)) *
          (1 + statModifierStats.maxHealthPercentage))
      .round();
  // The most Shield the player can hold: max HP, raised by Living Fortress
  // (the Warrior's Tier 5 passive) to 150%.
  int get shieldCap =>
      (maxHealth * (1 + statModifierStats.shieldCapBonus)).round();
  // Cooldown reduction, capped at 50% (DamageFormula.cooldownMultiplier).
  double get cooldownMultiplier => DamageFormula.cooldownMultiplier(
      statModifierStats.cooldownReductionPercentage);
  get additionalFlaskPotencyPercentage =>
      statModifierStats.additionalFlaskPotencyPercentage;
  double get damageReflection => statModifierStats.damageReflectionPercentage;
  double get blockChance => statModifierStats.blockChancePercentage;
  double get expGainMultiplier => 1 + statModifierStats.expGainMultiplier;
  double get goldGainMultiplier => 1 + statModifierStats.goldGainMultiplier;
  // Resist % per element, clamped to the player's range (−100%..75%;
  // players can't be immune). Physical uses Armor instead, so it's 0.
  // [weakness] is a Weakness status on the player for that type, in
  // points, taken off before clamping.
  double resistFor(DamageType damageType, {double weakness = 0}) {
    final raw = <DamageType, double>{
          DamageType.fire:
              statModifierStats.fireResistPercentage + potionBonuses.fireResist,
          DamageType.ice:
              statModifierStats.iceResistPercentage + potionBonuses.iceResist,
          DamageType.poison: statModifierStats.poisonResistPercentage +
              potionBonuses.poisonResist,
        }[damageType] ??
        0;
    return DamageFormula.clampResist(raw - max(0.0, weakness), isPlayer: true);
  }

  // A skill's declared damage type as the element it deals. Weapons have
  // no damage type (vault: Combat Formulas), so this never looks at gear.
  DamageType damageTypeFor(SkillDamageType damageType) {
    switch (damageType) {
      case SkillDamageType.physical:
        return DamageType.physical;
      case SkillDamageType.fire:
        return DamageType.fire;
      case SkillDamageType.ice:
        return DamageType.ice;
      case SkillDamageType.poison:
        return DamageType.poison;
    }
  }
}
