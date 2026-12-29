import 'dart:math';

import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Saved StatModifier rows store a type's .index, so any change to this
// order needs a DB migration that remaps saved rows (see
// QuestvaleDB.migrateEquipmentCleanup, v22). New types go at the end.
enum StatModifierType {
  attackPower, // flat attack power addition
  physicalDamage, // percentage physical damage multiplier
  fireDamage, // percentage fire damage multiplier
  iceDamage, // percentage ice damage multiplier
  poisonDamage, // percentage poison damage multiplier
  critChance, // percentage crit chance addition
  critDamage, // percentage crit damage addition
  lifeSteal, // percentage life steal addition
  statusEffectDuration, // percentage duration of statuses you put on enemies
  armor, // flat armor addition
  health, // percentage max HP addition (Max HP %)
  cooldown, // percentage cooldown reduction addition
  flaskPotency, // percentage flask heal addition
  damageReflection, // percentage damage reflection addition
  blockChance, // percentage block chance addition
  expGain, // percentage exp gain addition
  goldGain, // percentage gold gain addition
  fireResist, // percentage fire resist addition (Helmet Elemental Resist)
  iceResist, // percentage ice resist addition
  poisonResist, // percentage poison resist addition
  // Index 20 was Mote Potency until v24 (C10): removed with its passive,
  // which Kindling Spirit replaced, so every later index moved down one.
  // Added by B10 (2026-12-26). Their combat rules are built in the shared
  // combat core (C12) and the class tickets; here they only roll and sum.
  penetration, // ignore % of the target's positive Armor and resist
  tenacity, // enemy statuses on you last % shorter
  eliteBossDamage, // +% damage to elites, mini-bosses and bosses
  elementalDamage, // Mage: +% Fire and Ice damage
  burnDamage, // Mage: +% Burn damage
  shieldStrength, // Mage and Warrior: +% to shields you gain
  counterDamage, // Warrior: +% to the counter bonus on Open targets
  lowHealthDamage, // Warrior: +% damage while below 50% HP
  ambushDamage, // Rogue: +% damage from ambush skills
  venomPotency, // Rogue: +% to Poison's enemy attack weakening
  redirectDamage, // Rogue: +% damage of enemy attacks the Rogue turns
  // Passive-only lines (C10): skills feed them, gear never rolls them (no
  // pool lists them). Appended, so no saved index moves.
  burningEnemyFireDamage, // Blazing Spirit: +% Fire damage per Burning enemy
  controlledDamageReduction, // Crystal Skin: less damage taken while any enemy is Slowed or Frozen
  cadenceDamagePerStack, // Cadence: +% damage per alternation stack (max 3)
  hearthfirePerMote, // Hearthfire: Burn ticks +% per banked Fire mote
  wintersHeartPerMote, // Winter's Heart: damage reduction per banked Ice mote
  reactionDamage, // Thermal Overload: reactions deal % of attack power
  burnStackCapBonus, // Eternal Flame: + Burn stacks over the cap of 10 (flat)
  perfectBalanceDamage, // Perfect Balance: +% damage while Fire = Ice motes (≥1)
  // Warrior passive-only lines (C7), appended.
  rageGain, // Hot-Blooded: +% Rage from hits on you
  bloodlustCap, // Bloodlust: the most its +% per HP missing can reach
  unyieldingHeal, // Unyielding: share of max HP healed when it saves you
  momentumPerStack, // Momentum: +% damage per Opening spent (stacks to 5)
  fortressArmor, // Fortress: +% Armor
  fortressRetaliation, // Fortress: +% retaliation while holding a Shield
  bloodthirstLifesteal, // Bloodthirst: lifesteal while below 50% HP
  smolderingWrath, // Smoldering Wrath: retaliation +% at a full Rage bar
  frenzyPerStack, // Frenzy: +% damage per Frenzy stack
  coldFury, // Cold Fury: counter bonus +% at a full Rage bar
  ironcladOpening, // Ironclad Opening: 1 = owned (Blocked/absorbed → 2 Openings)
  shieldCapBonus, // Living Fortress: Shield cap +% of max HP
  undyingRage, // Undying Rage: 1 = Unyielding once per fight
  masterOfTheField, // Master of the Field: 1 = Openings stack
  trickDamage, // Cunning: +% damage from sprung tricks (Tripwire, Caltrops, Spring)
  trickRefill, // Keen Eye: extra Shadow per sprung trick (flat)
  opportunistDamage, // Opportunist: +% damage on targets carrying a Rogue effect
  poisonDurationBonus, // Venomcraft: hours added to the Rogue's Poison
  poisonWeakeningPerStack, // Venomcraft: extra attack weakening per Poison stack
  unseen, // Unseen: 1 = hits on a recently sprung enemy don't pause the Shadow refill
  exposedDurationBonus, // Lethality: hours added to the Rogue's Exposed
  dirtyFighting, // Dirty Fighting: extra Poison stacks on an Exposed or Rigged enemy
  deepShadows, // Deep Shadows: the cap of the ambush bonus from hours at a full bar (passive-only)
  creepingVenom, // Creeping Venom: hours per Poison stack grown while lurking (passive-only)
  overflow, // Overflow: a trick sprung at a full bar re-arms once (passive-only)
  executioner, // Executioner: an ambush that leaves an enemy below this share of its health kills it (passive-only)
  poisonStackCapBonus, // Pandemic: extra Poison stack cap (passive-only)
  masterOfTricks; // Master of Tricks: the Rogue can rig themselves (passive-only)

  // What a class can roll in a slot: the vault's "Per-class pools" table
  // (Equipment Modifiers, B10). A modifier only rolls for a class that can
  // use it, so there are no dead rolls.
  static List<StatModifierType> availableStatModifierTypes(
      EquipmentSlot equipmentSlot, CharacterClass characterClass) {
    return [
      ..._sharedPool(equipmentSlot),
      ..._classPool(equipmentSlot, characterClass),
    ];
  }

  static List<StatModifierType> _sharedPool(EquipmentSlot slot) {
    switch (slot) {
      case EquipmentSlot.weapon:
        return const [
          attackPower,
          critChance,
          critDamage,
          lifeSteal,
          penetration,
        ];
      case EquipmentSlot.head:
        return const [
          armor,
          health,
          cooldown,
          tenacity,
          // Elemental Resist: one choice in the pool, three elements — see
          // pickFromPool.
          fireResist,
          iceResist,
          poisonResist,
        ];
      case EquipmentSlot.body:
        return const [
          armor,
          health,
          lifeSteal,
          flaskPotency,
          damageReflection,
        ];
      case EquipmentSlot.feet:
        return const [cooldown, blockChance, expGain, goldGain];
      case EquipmentSlot.hands:
        return const [attackPower, critChance, critDamage];
      case EquipmentSlot.neck:
        return const [cooldown, expGain, eliteBossDamage];
      case EquipmentSlot.ring:
        return const [critChance, critDamage, lifeSteal];
    }
  }

  static List<StatModifierType> _classPool(
      EquipmentSlot slot, CharacterClass characterClass) {
    switch (characterClass) {
      case CharacterClass.mage:
        switch (slot) {
          case EquipmentSlot.weapon:
            return const [fireDamage, iceDamage, elementalDamage];
          case EquipmentSlot.head:
            return const [];
          case EquipmentSlot.body:
            return const [shieldStrength];
          case EquipmentSlot.feet:
            return const [statusEffectDuration];
          case EquipmentSlot.hands:
            return const [fireDamage, iceDamage, burnDamage];
          case EquipmentSlot.neck:
          case EquipmentSlot.ring:
            return const [fireDamage, iceDamage];
        }
      case CharacterClass.warrior:
        switch (slot) {
          case EquipmentSlot.weapon:
            return const [physicalDamage, counterDamage];
          case EquipmentSlot.head:
          case EquipmentSlot.feet:
            return const [];
          case EquipmentSlot.body:
            return const [shieldStrength];
          case EquipmentSlot.hands:
            return const [physicalDamage, lowHealthDamage];
          case EquipmentSlot.neck:
          case EquipmentSlot.ring:
            return const [physicalDamage];
        }
      case CharacterClass.rogue:
        switch (slot) {
          case EquipmentSlot.weapon:
            return const [physicalDamage, poisonDamage, redirectDamage];
          case EquipmentSlot.head:
            return const [];
          case EquipmentSlot.body:
            return const [venomPotency];
          case EquipmentSlot.feet:
            return const [statusEffectDuration];
          case EquipmentSlot.hands:
            return const [physicalDamage, poisonDamage, ambushDamage];
          case EquipmentSlot.neck:
          case EquipmentSlot.ring:
            return const [physicalDamage, poisonDamage];
        }
    }
  }

  // A modifier's value on an item of [tier]: every modifier is valued at
  // its item's tier (vault: Tiers, "The item's tier is the only tier"),
  // on one of the vault's two curves ("Tier-Based Value Formulas"), from
  // its Tier I value k:
  //  - flat lines (+Attack, +Armor) on the base-stat curve k × 1.5^(T − 1),
  //    rounded to a whole number like the base stats they add to;
  //  - percentage lines on the percentage curve k × (1 + (T − 1) × 0.5).
  // Both give k at Tier I, so Tier I items keep their numbers.
  double equipmentTierValue(int tier) {
    if (isElementalResist) return elementalResistTierValue(tier);
    final t = max(1, tier);
    if (!isPercentage()) {
      return (_perTier * pow(1.5, t - 1)).roundToDouble();
    }
    return percentageTierValue(_perTier, t);
  }

  // The vault's percentage curve: Base × (1 + (T − 1) × 0.5).
  static double percentageTierValue(double base, int tier) =>
      base * (1 + (tier - 1) * 0.5);

  double get _perTier {
    switch (this) {
      case attackPower:
        return 4;
      case physicalDamage:
      case fireDamage:
      case iceDamage:
      case poisonDamage:
        return .05;
      case critChance:
        return .03;
      case critDamage:
        return .1;
      case lifeSteal:
        return .04;
      case statusEffectDuration:
        return .1;
      case armor:
        return 4;
      case health:
        // Max HP %: +4% at Tier I (vault: Tiers, Health % Bonus).
        return .04;
      case cooldown:
        return .04;
      case flaskPotency:
        return .05;
      case damageReflection:
        return .05;
      case blockChance:
        return .04;
      case expGain:
      case goldGain:
        return .1;
      case fireResist:
      case iceResist:
      case poisonResist:
        return 0; // on the percentage curve instead, see above
      case penetration:
        return .05;
      case tenacity:
        return .1;
      case eliteBossDamage:
        return .05;
      case elementalDamage:
        // About 60% of a single-element roll (vault).
        return .03;
      case burnDamage:
      case shieldStrength:
      case counterDamage:
      case ambushDamage:
      case venomPotency:
      case redirectDamage:
        return .1;
      case burningEnemyFireDamage:
      case controlledDamageReduction:
      case cadenceDamagePerStack:
      case hearthfirePerMote:
      case wintersHeartPerMote:
      case reactionDamage:
      case burnStackCapBonus:
      case perfectBalanceDamage:
      case rageGain:
      case bloodlustCap:
      case unyieldingHeal:
      case momentumPerStack:
      case fortressArmor:
      case fortressRetaliation:
      case bloodthirstLifesteal:
      case smolderingWrath:
      case frenzyPerStack:
      case coldFury:
      case ironcladOpening:
      case shieldCapBonus:
      case undyingRage:
      case masterOfTheField:
      case trickDamage:
      case trickRefill:
      case opportunistDamage:
      case poisonDurationBonus:
      case poisonWeakeningPerStack:
      case unseen:
      case exposedDurationBonus:
      case dirtyFighting:
      case deepShadows:
      case creepingVenom:
      case overflow:
      case executioner:
      case poisonStackCapBonus:
      case masterOfTricks:
        return 0; // passive-only, never on gear
      case lowHealthDamage:
        return .05;
    }
  }

  // Helmet's Elemental Resist: 10% at Tier I (user decision 2026-12-24),
  // on the vault's percentage curve Base × (1 + (T − 1) × 0.5).
  static double elementalResistTierValue(int tier) =>
      percentageTierValue(0.10, tier);

  bool get isElementalResist =>
      this == StatModifierType.fireResist ||
      this == StatModifierType.iceResist ||
      this == StatModifierType.poisonResist;

  // The element a resist modifier protects against, or null.
  DamageType? get resistDamageType {
    switch (this) {
      case StatModifierType.fireResist:
        return DamageType.fire;
      case StatModifierType.iceResist:
        return DamageType.ice;
      case StatModifierType.poisonResist:
        return DamageType.poison;
      default:
        return null;
    }
  }

  // Picks one modifier from a slot's pool, counting the three Elemental
  // Resist entries as one choice (then picking the element), so a Helmet
  // isn't three times as likely to roll resist as anything else.
  static StatModifierType pickFromPool(
      List<StatModifierType> pool, Random random) {
    final resists = pool.where((t) => t.isElementalResist).toList();
    final choices = <List<StatModifierType>>[
      for (final type in pool)
        if (!type.isElementalResist) [type],
      if (resists.isNotEmpty) resists,
    ];
    final choice = choices[random.nextInt(choices.length)];
    return choice[random.nextInt(choice.length)];
  }

  bool isPercentage() {
    return ![
      StatModifierType.attackPower,
      StatModifierType.armor,
      StatModifierType.burnStackCapBonus,
      StatModifierType.trickRefill,
      StatModifierType.poisonDurationBonus,
      StatModifierType.unseen,
      StatModifierType.exposedDurationBonus,
      StatModifierType.dirtyFighting,
      StatModifierType.creepingVenom,
      StatModifierType.overflow,
      StatModifierType.poisonStackCapBonus,
      StatModifierType.masterOfTricks,
    ].contains(this);
  }

  String get displayName {
    switch (this) {
      case StatModifierType.attackPower:
        return 'Attack Power';
      case StatModifierType.physicalDamage:
        return 'Physical Damage';
      case StatModifierType.fireDamage:
        return 'Fire Damage';
      case StatModifierType.iceDamage:
        return 'Ice Damage';
      case StatModifierType.poisonDamage:
        return 'Poison Damage';
      case StatModifierType.critChance:
        return 'Crit Chance';
      case StatModifierType.critDamage:
        return 'Crit Damage';
      case StatModifierType.lifeSteal:
        return 'Life Steal';
      case StatModifierType.statusEffectDuration:
        return 'Status Duration';
      case StatModifierType.armor:
        return 'Armor';
      case StatModifierType.health:
        return 'Max HP';
      case StatModifierType.cooldown:
        return 'Skill Cooldown';
      case StatModifierType.flaskPotency:
        return 'Flask Potency';
      case StatModifierType.damageReflection:
        return 'Damage Reflection';
      case StatModifierType.blockChance:
        return 'Block Chance';
      case StatModifierType.expGain:
        return 'Exp Gain';
      case StatModifierType.goldGain:
        return 'Gold Gain';
      case StatModifierType.fireResist:
        return 'Fire Resist';
      case StatModifierType.iceResist:
        return 'Ice Resist';
      case StatModifierType.poisonResist:
        return 'Poison Resist';
      case StatModifierType.penetration:
        return 'Penetration';
      case StatModifierType.tenacity:
        return 'Tenacity';
      case StatModifierType.eliteBossDamage:
        return 'Elite & Boss Damage';
      case StatModifierType.elementalDamage:
        return 'Fire & Ice Damage';
      case StatModifierType.burnDamage:
        return 'Burn Damage';
      case StatModifierType.shieldStrength:
        return 'Shield Strength';
      case StatModifierType.counterDamage:
        return 'Counter Damage';
      case StatModifierType.lowHealthDamage:
        return 'Low-Health Damage';
      case StatModifierType.ambushDamage:
        return 'Ambush Damage';
      case StatModifierType.venomPotency:
        return 'Venom Potency';
      case StatModifierType.redirectDamage:
        return 'Redirect Damage';
      case StatModifierType.burningEnemyFireDamage:
        return 'Fire Damage per Burning Enemy';
      case StatModifierType.controlledDamageReduction:
        return 'Damage Reduction while an Enemy is Slowed';
      case StatModifierType.cadenceDamagePerStack:
        return 'Damage per Cadence Stack';
      case StatModifierType.hearthfirePerMote:
        return 'Burn Damage per Fire Mote';
      case StatModifierType.wintersHeartPerMote:
        return 'Damage Reduction per Ice Mote';
      case StatModifierType.reactionDamage:
        return 'Reaction Damage';
      case StatModifierType.burnStackCapBonus:
        return 'Burn Stack Cap';
      case StatModifierType.perfectBalanceDamage:
        return 'Damage in Perfect Balance';
      case StatModifierType.rageGain:
        return 'Rage from Hits';
      case StatModifierType.bloodlustCap:
        return 'Bloodlust Cap';
      case StatModifierType.unyieldingHeal:
        return 'Unyielding Heal';
      case StatModifierType.momentumPerStack:
        return 'Momentum per Opening';
      case StatModifierType.fortressArmor:
        return 'Fortress Armor';
      case StatModifierType.fortressRetaliation:
        return 'Retaliation while Shielded';
      case StatModifierType.bloodthirstLifesteal:
        return 'Lifesteal below Half HP';
      case StatModifierType.smolderingWrath:
        return 'Retaliation at Full Rage';
      case StatModifierType.frenzyPerStack:
        return 'Damage per Frenzy Stack';
      case StatModifierType.coldFury:
        return 'Counter Bonus at Full Rage';
      case StatModifierType.ironcladOpening:
        return 'Ironclad Opening';
      case StatModifierType.shieldCapBonus:
        return 'Shield Cap';
      case StatModifierType.undyingRage:
        return 'Undying Rage';
      case StatModifierType.masterOfTheField:
        return 'Master of the Field';
      case StatModifierType.trickDamage:
        return 'Trick Damage';
      case StatModifierType.trickRefill:
        return 'Trick Shadow Refill';
      case StatModifierType.opportunistDamage:
        return 'Opportunist Damage';
      case StatModifierType.poisonDurationBonus:
        return 'Poison Duration';
      case StatModifierType.poisonWeakeningPerStack:
        return 'Poison Weakening';
      case StatModifierType.unseen:
        return 'Unseen';
      case StatModifierType.exposedDurationBonus:
        return 'Exposed Duration';
      case StatModifierType.dirtyFighting:
        return 'Dirty Fighting';
      case StatModifierType.deepShadows:
        return 'Deep Shadows';
      case StatModifierType.creepingVenom:
        return 'Creeping Venom';
      case StatModifierType.overflow:
        return 'Overflow';
      case StatModifierType.executioner:
        return 'Executioner';
      case StatModifierType.poisonStackCapBonus:
        return 'Pandemic';
      case StatModifierType.masterOfTricks:
        return 'Master of Tricks';
    }
  }

  // "+5% Crit Chance" for a modifier worth [value].
  String valueString(double value) {
    final numberString = isPercentage()
        ? '${(value * 100).toStringAsFixed(0)}%'
        : '${value.toInt()}';
    final sign = this == StatModifierType.cooldown ? '-' : '+';
    return '$sign$numberString $displayName';
  }
}

enum StatModifierLocation {
  character,
  equipment,
  // Was `gem`. Unused: runes have their own table (Rune, C5), with their
  // modifier on the rune itself. Kept so saved indexes don't move.
  rune,
  potion,
}

// A modifier saved on an item (or, later, a rune or potion). It has no
// tier of its own: it's valued at its item's tier (vault: Tiers,
// "Tier-Based Value Formulas"; the column was dropped in v22).
class StatModifier {
  static const statModifierTableName = 'StatModifiers';

  static const idColumnName = 'id';
  static const locationColumnName = 'location';
  static const characterIdColumnName = 'characterId';
  static const equipmentIdColumnName = 'equipmentId';
  static const gemIdColumnName = 'gemId';
  static const potionIdColumnName = 'potionId';
  static const typeColumnName = 'type';

  static const createTableSQL = '''
    CREATE TABLE $statModifierTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $locationColumnName INTEGER NOT NULL,
      $characterIdColumnName VARCHAR,
      $equipmentIdColumnName VARCHAR,
      $gemIdColumnName VARCHAR,
      $potionIdColumnName VARCHAR,
      $typeColumnName INTEGER NOT NULL
    );
  ''';

  final String id;
  final StatModifierLocation location;
  final String? characterId;
  final String? equipmentId;
  final String? gemId;
  final String? potionId;
  final StatModifierType type;

  const StatModifier({
    required this.id,
    required this.location,
    this.characterId,
    this.equipmentId,
    this.gemId,
    this.potionId,
    required this.type,
  });

  Map<String, Object?> toMap() {
    return {
      idColumnName: id,
      locationColumnName: location.index,
      characterIdColumnName: characterId,
      equipmentIdColumnName: equipmentId,
      gemIdColumnName: gemId,
      potionIdColumnName: potionId,
      typeColumnName: type.index,
    };
  }

  // "+5% Crit Chance", valued at the tier of the item it's on.
  String valueString(int itemTier) =>
      type.valueString(type.equipmentTierValue(itemTier));

  @override
  String toString() {
    return 'StatModifier(id: $id, location: $location, characterId: $characterId, equipmentId: $equipmentId, gemId: $gemId, potionId: $potionId, type: $type)';
  }

  StatModifier copyWith({
    String? id,
    StatModifierLocation? location,
    String? characterId,
    String? equipmentId,
    String? gemId,
    String? potionId,
    StatModifierType? type,
  }) {
    return StatModifier(
      id: id ?? this.id,
      location: location ?? this.location,
      characterId: characterId ?? this.characterId,
      equipmentId: equipmentId ?? this.equipmentId,
      gemId: gemId ?? this.gemId,
      potionId: potionId ?? this.potionId,
      type: type ?? this.type,
    );
  }
}

// A passive skill's stat bonus at its current level. Not saved: built
// from the character's passive skills each time stats are summed
// (BasePassiveSkill.statModifiers). [value] is the skill's own Lv1→Lv5
// number (SkillEffectComponent.valueAtLevel), so a passive reads exactly
// what the vault's skill table says (Kindling Spirit 10% → 25%).
class PassiveStatModifier {
  final StatModifierType type;
  final double value;

  const PassiveStatModifier({required this.type, required this.value});
}
