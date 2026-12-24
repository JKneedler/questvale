import 'dart:math';

import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';

enum StatModifierType {
  attackPower, // flat attack power addition
  physicalDamage, // percentage physical damage multiplier
  fireDamage, // percentage fire damage multiplier
  iceDamage, // percentage ice damage multiplier
  poisonDamage, // percentage poison damage multiplier
  critChance, // percentage crit chance addition
  critDamage, // percentage crit damage addition
  lifeSteal, // percentage life steal addition
  statusEffectChance, // percentage status effect chance addition
  statusEffectDuration, // percentage status effect duration addition
  armor, // flat armor addition
  health, // flat health addition
  cooldown, // percentage cooldown reduction addition
  resourceRegen, // flat resource regen addition
  flaskPotency, // percentage flask heal addition (flask heals go from 50% to 60% with 10% flask potency for example)
  damageReflection, // percentage damage reflection addition
  blockChance, // percentage block chance addition
  expGain, // percentage exp gain addition
  goldGain, // percentage gold gain addition
  // Resist % to one element (Helmet's Elemental Resist modifier). These
  // took the old yes/no immunity entries' places — players can't be
  // immune (vault: Combat Formulas, Resistance) — and AP Efficiency was
  // removed from just above statusEffectChance (B6); the v19 migration in
  // questvale_db.dart shifts saved rows to match.
  fireResist, // percentage fire resist addition
  iceResist, // percentage ice resist addition
  poisonResist, // percentage poison resist addition
  // Mage's Mote-axis analog to attackPower (see the vault's Mage skill
  // tree) — percentage bonus to a mote-consumer skill's payoff. Added at
  // the end of this enum, not alongside attackPower above, since .index is
  // persisted per equipment's StatModifier rows and reordering would
  // silently reinterpret every already-saved modifier as the wrong type.
  motePotency; // percentage bonus to consumed-mote skill effects

  // Which class this modifier is meaningful for — null (the default, and
  // every type above motePotency) means every class can roll it, same as
  // it's always worked. A handful of types only make sense for one class's
  // kit (Mote Potency needs a Mage's Mote system to do anything), so they
  // narrow this instead of getting their own copy of the per-slot lists
  // below. This is a filter composed with availableStatModifierTypes, not
  // a separate per-class table — the slot lists stay the single source of
  // truth for "what's thematically right for this slot"; class-gating is
  // an orthogonal, sparse overlay on top.
  CharacterClass? get classRestriction {
    switch (this) {
      case StatModifierType.motePotency:
      case StatModifierType.fireDamage:
      case StatModifierType.iceDamage:
        return CharacterClass.mage;
      default:
        return null;
    }
  }

  // characterClass is required (not optional) so no caller can forget to
  // filter and let e.g. a Warrior roll a Mote Potency modifier by omission
  // — every real call site already has a Character/class in scope anyway.
  static List<StatModifierType> availableStatModifierTypes(
      EquipmentSlot equipmentSlot, CharacterClass characterClass) {
    final forSlot = _statModifierTypesForSlot(equipmentSlot);
    return forSlot
        .where((type) =>
            type.classRestriction == null ||
            type.classRestriction == characterClass)
        .toList();
  }

  static List<StatModifierType> _statModifierTypesForSlot(
      EquipmentSlot equipmentSlot) {
    switch (equipmentSlot) {
      case EquipmentSlot.weapon:
        return [
          StatModifierType.attackPower,
          StatModifierType.physicalDamage,
          StatModifierType.fireDamage,
          StatModifierType.iceDamage,
          StatModifierType.poisonDamage,
          StatModifierType.critChance,
          StatModifierType.critDamage,
          StatModifierType.lifeSteal,
          StatModifierType.statusEffectChance,
          StatModifierType.motePotency,
        ];
      case EquipmentSlot.head:
        return [
          StatModifierType.armor,
          StatModifierType.health,
          StatModifierType.cooldown,
          StatModifierType.resourceRegen,
          // Elemental Resist: one modifier slot in the pool, three
          // elements — see pickFromPool.
          StatModifierType.fireResist,
          StatModifierType.iceResist,
          StatModifierType.poisonResist,
        ];
      case EquipmentSlot.body:
        return [
          StatModifierType.armor,
          StatModifierType.health,
          StatModifierType.lifeSteal,
          StatModifierType.flaskPotency,
          StatModifierType.damageReflection,
        ];
      case EquipmentSlot.hands:
        return [
          StatModifierType.armor,
          StatModifierType.critChance,
          StatModifierType.critDamage,
          StatModifierType.attackPower,
          StatModifierType.physicalDamage,
          StatModifierType.fireDamage,
          StatModifierType.iceDamage,
          StatModifierType.poisonDamage,
          StatModifierType.motePotency,
        ];
      case EquipmentSlot.feet:
        return [
          StatModifierType.armor,
          StatModifierType.cooldown,
          StatModifierType.blockChance,
          StatModifierType.statusEffectDuration,
          StatModifierType.expGain,
          StatModifierType.goldGain,
        ];
      case EquipmentSlot.neck:
        return [
          StatModifierType.resourceRegen,
          StatModifierType.cooldown,
          StatModifierType.physicalDamage,
          StatModifierType.fireDamage,
          StatModifierType.iceDamage,
          StatModifierType.poisonDamage,
          StatModifierType.expGain,
        ];
      case EquipmentSlot.ring:
        return [
          StatModifierType.critChance,
          StatModifierType.critDamage,
          StatModifierType.lifeSteal,
          StatModifierType.physicalDamage,
          StatModifierType.fireDamage,
          StatModifierType.iceDamage,
          StatModifierType.poisonDamage,
        ];
      default:
        return [];
    }
  }

  double equipmentTierValue(int tier) {
    switch (this) {
      case StatModifierType.attackPower:
        return tier * 4;
      case StatModifierType.physicalDamage:
        return tier * .05;
      case StatModifierType.fireDamage:
        return tier * .05;
      case StatModifierType.iceDamage:
        return tier * .05;
      case StatModifierType.poisonDamage:
        return tier * .05;
      case StatModifierType.critChance:
        return tier * .03;
      case StatModifierType.critDamage:
        return tier * .1;
      case StatModifierType.lifeSteal:
        return tier * .04;
      case StatModifierType.statusEffectChance:
        return tier * .05;
      case StatModifierType.statusEffectDuration:
        return tier * .1;
      case StatModifierType.armor:
        return tier * 4;
      case StatModifierType.health:
        return tier * 10;
      case StatModifierType.cooldown:
        return tier * .04;
      case StatModifierType.resourceRegen:
        return tier * 10;
      case StatModifierType.flaskPotency:
        return tier * .05;
      case StatModifierType.damageReflection:
        return tier * .05;
      case StatModifierType.blockChance:
        return tier * .04;
      case StatModifierType.expGain:
        return tier * .1;
      case StatModifierType.goldGain:
        return tier * .1;
      case StatModifierType.fireResist:
      case StatModifierType.iceResist:
      case StatModifierType.poisonResist:
        return elementalResistTierValue(tier);
      case StatModifierType.motePotency:
        return tier * .05;
      default:
        return 0.0;
    }
  }

  double skillTierValue(int tier) {
    switch (this) {
      case StatModifierType.attackPower:
        return tier * 4;
      case StatModifierType.physicalDamage:
        return tier * .05;
      case StatModifierType.fireDamage:
        return tier * .05;
      case StatModifierType.iceDamage:
        return tier * .05;
      case StatModifierType.poisonDamage:
        return tier * .05;
      case StatModifierType.critChance:
        return tier * .03;
      case StatModifierType.critDamage:
        return tier * .1;
      case StatModifierType.lifeSteal:
        return tier * .04;
      case StatModifierType.statusEffectChance:
        return tier * .05;
      case StatModifierType.statusEffectDuration:
        return tier * .1;
      case StatModifierType.armor:
        return tier * 4;
      case StatModifierType.health:
        return tier * 10;
      case StatModifierType.cooldown:
        return tier * .04;
      case StatModifierType.resourceRegen:
        return tier * 10;
      case StatModifierType.flaskPotency:
        return tier * .05;
      case StatModifierType.damageReflection:
        return tier * .05;
      case StatModifierType.blockChance:
        return tier * .04;
      case StatModifierType.expGain:
        return tier * .1;
      case StatModifierType.goldGain:
        return tier * .1;
      case StatModifierType.fireResist:
      case StatModifierType.iceResist:
      case StatModifierType.poisonResist:
        return elementalResistTierValue(tier);
      case StatModifierType.motePotency:
        return tier * .05;
      default:
        return 0.0;
    }
  }

  // Helmet's Elemental Resist: 10% at Tier I (user decision 2026-12-24),
  // on the vault's percentage curve Base × (1 + (T − 1) × 0.5).
  static double elementalResistTierValue(int tier) =>
      0.10 * (1 + (tier - 1) * 0.5);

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
      StatModifierType.health,
      StatModifierType.resourceRegen,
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
      case StatModifierType.statusEffectChance:
        return 'Status Effect Chance';
      case StatModifierType.statusEffectDuration:
        return 'Status Effect Duration';
      case StatModifierType.armor:
        return 'Armor';
      case StatModifierType.health:
        return 'Health';
      case StatModifierType.cooldown:
        return 'Skill Cooldown';
      case StatModifierType.resourceRegen:
        return 'Resource Regen';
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
      case StatModifierType.motePotency:
        return 'Mote Potency';
    }
  }
}

enum StatModifierLocation {
  character,
  equipment,
  gem,
  potion,
}

class StatModifier {
  static const statModifierTableName = 'StatModifiers';

  static const idColumnName = 'id';
  static const locationColumnName = 'location';
  static const characterIdColumnName = 'characterId';
  static const equipmentIdColumnName = 'equipmentId';
  static const gemIdColumnName = 'gemId';
  static const potionIdColumnName = 'potionId';
  static const typeColumnName = 'type';
  static const tierColumnName = 'tier';

  static const createTableSQL = '''
    CREATE TABLE $statModifierTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $locationColumnName INTEGER NOT NULL,
      $characterIdColumnName VARCHAR,
      $equipmentIdColumnName VARCHAR,
      $gemIdColumnName VARCHAR,
      $potionIdColumnName VARCHAR,
      $typeColumnName INTEGER NOT NULL,
      $tierColumnName INTEGER NOT NULL
    );
  ''';

  final String id;
  final StatModifierLocation location;
  final String? characterId;
  final String? equipmentId;
  final String? gemId;
  final String? potionId;
  final StatModifierType type;
  final int tier;

  const StatModifier({
    required this.id,
    required this.location,
    this.characterId,
    this.equipmentId,
    this.gemId,
    this.potionId,
    required this.type,
    required this.tier,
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
      tierColumnName: tier,
    };
  }

  String valueString() {
    final value = type.equipmentTierValue(tier);
    final numberString = type.isPercentage()
        ? '${(value * 100).toStringAsFixed(0)}%'
        : '${value.toInt()}';
    final sign = type == StatModifierType.cooldown ? '-' : '+';
    return '$sign$numberString ${type.displayName}';
  }

  @override
  String toString() {
    return 'StatModifier(id: $id, location: $location, characterId: $characterId, equipmentId: $equipmentId, gemId: $gemId, potionId: $potionId, type: $type, tier: $tier)';
  }

  StatModifier copyWith({
    String? id,
    StatModifierLocation? location,
    String? characterId,
    String? equipmentId,
    String? gemId,
    String? potionId,
    StatModifierType? type,
    int? tier,
  }) {
    return StatModifier(
      id: id ?? this.id,
      location: location ?? this.location,
      characterId: characterId ?? this.characterId,
      equipmentId: equipmentId ?? this.equipmentId,
      gemId: gemId ?? this.gemId,
      potionId: potionId ?? this.potionId,
      type: type ?? this.type,
      tier: tier ?? this.tier,
    );
  }
}
