import 'dart:math';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:uuid/uuid.dart';

// Where in the tier's real range the gear builder puts the base stat.
enum BaseStatPick { low, mid, high }

// Why a build can't be made yet.
enum GearBuildProblem {
  notInClass,
  badTier,
  tooManyModifiers,
  tooFewModifiers,
  outsidePool,
  duplicate
}

// Developer gear builder (vault: Account Page, "Gear builder"): makes any
// item the class could really drop, within the real rules: the rarity's
// modifier count, the class's pool for that slot, no duplicate types, the
// tier's base stat range. Pure, so the rules are unit tested.
class GearBuilder {
  static const minTier = 1;
  static const maxTier = 6;

  // How many modifiers an item of [rarity] carries (as drops roll them),
  // capped by how many types the pool has.
  static int modifierCount(
          Rarity rarity, EquipmentType type, CharacterClass characterClass) =>
      min(rarity.index, poolFor(type, characterClass).length);

  static List<StatModifierType> poolFor(
          EquipmentType type, CharacterClass characterClass) =>
      StatModifierType.availableStatModifierTypes(type.slot, characterClass);

  static int pickFrom(BaseStatRange range, BaseStatPick pick) {
    switch (pick) {
      case BaseStatPick.low:
        return range.min;
      case BaseStatPick.mid:
        return ((range.min + range.max) / 2).round();
      case BaseStatPick.high:
        return range.max;
    }
  }

  // The first rule the build breaks, or null if it can be made.
  static GearBuildProblem? problemWith({
    required CharacterClass characterClass,
    required EquipmentType type,
    required int tier,
    required Rarity rarity,
    required List<StatModifierType> modifiers,
  }) {
    if (!EquipmentType.availableEquipmentTypes(characterClass).contains(type)) {
      return GearBuildProblem.notInClass;
    }
    if (tier < minTier || tier > maxTier) return GearBuildProblem.badTier;
    final pool = poolFor(type, characterClass);
    if (modifiers.any((m) => !pool.contains(m))) {
      return GearBuildProblem.outsidePool;
    }
    if (modifiers.toSet().length != modifiers.length) {
      return GearBuildProblem.duplicate;
    }
    final count = modifierCount(rarity, type, characterClass);
    if (modifiers.length > count) return GearBuildProblem.tooManyModifiers;
    if (modifiers.length < count) return GearBuildProblem.tooFewModifiers;
    return null;
  }

  // [picks] topped up to the rarity's count with random types from the
  // pool that aren't taken, weighted as drops are.
  static List<StatModifierType> fillRandom({
    required CharacterClass characterClass,
    required EquipmentType type,
    required Rarity rarity,
    required List<StatModifierType> picks,
    Random? random,
  }) {
    final rng = random ?? Random();
    final result = [...picks];
    final left = poolFor(type, characterClass)
        .where((t) => !result.contains(t))
        .toList();
    final count = modifierCount(rarity, type, characterClass);
    while (result.length < count && left.isNotEmpty) {
      final next = StatModifierType.pickFromPool(left, rng);
      left.remove(next);
      result.add(next);
    }
    return result;
  }

  // Builds the item. Throws ArgumentError if [problemWith] says no.
  static Equipment build({
    required Character character,
    required EquipmentType type,
    required int tier,
    required Rarity rarity,
    required List<StatModifierType> modifiers,
    BaseStatPick baseStat = BaseStatPick.high,
  }) {
    final problem = problemWith(
      characterClass: character.characterClass,
      type: type,
      tier: tier,
      rarity: rarity,
      modifiers: modifiers,
    );
    if (problem != null) throw ArgumentError('Gear build: $problem');
    final id = const Uuid().v4();
    final isWeapon = type.slot == EquipmentSlot.weapon;
    return Equipment(
      id: id,
      characterId: character.id,
      rarity: rarity,
      type: type,
      tier: tier,
      attackPower: isWeapon
          ? pickFrom(
              EquipmentService.baseStatRange(tier, factor: type.attackFactor),
              baseStat)
          : 0,
      damageType: DamageType.physical,
      armorValue: type.hasBaseArmor
          ? pickFrom(EquipmentService.baseStatRange(tier), baseStat)
          : 0,
      statModifiers: [
        for (final modifier in modifiers)
          StatModifier(
            id: const Uuid().v4(),
            equipmentId: id,
            type: modifier,
            location: StatModifierLocation.equipment,
          ),
      ],
    );
  }
}
