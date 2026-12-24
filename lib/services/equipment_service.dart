import 'dart:math';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/stat_modifiers_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class EquipmentService {
  final Database db;
  late EquipmentRepository equipmentRepository;
  late StatModifiersRepository statModifiersRepository;
  EquipmentService({required this.db}) {
    equipmentRepository = EquipmentRepository(db: db);
    statModifiersRepository = StatModifiersRepository(db: db);
  }

  // Every new character's starting gear (vault: Equipment/Overview,
  // "Starting Gear"): one Common Tier I weapon of their class, base attack
  // at the middle of the Tier I range (6 of 4–8), Physical, no modifiers.
  // The Mage's is the Oak Staff, the Warrior's a sword, the Rogue's
  // daggers. Also re-equipped by the reset/delete-gear developer actions.
  //
  // Pure — no DB — so it's static and unit testable on its own (see
  // equipment_service_test.dart).
  static const starterWeaponAttackPower = (tierOneBaseMin + tierOneBaseMax) ~/ 2;

  static EquipmentType starterWeaponType(CharacterClass characterClass) {
    switch (characterClass) {
      case CharacterClass.warrior:
        return EquipmentType.swordAndShield;
      case CharacterClass.rogue:
        return EquipmentType.daggers;
      case CharacterClass.mage:
        return EquipmentType.staff;
    }
  }

  static Equipment generateStarterWeapon(Character character) =>
      starterWeaponFor(character.id, character.characterClass);

  static Equipment starterWeaponFor(
      String characterId, CharacterClass characterClass) {
    return Equipment(
      id: Uuid().v4(),
      characterId: characterId,
      rarity: Rarity.common,
      type: starterWeaponType(characterClass),
      tier: 1,
      attackPower: starterWeaponAttackPower,
      damageType: DamageType.physical,
      armorValue: 0,
      statModifiers: const [],
    );
  }

  Future<void> upgradeEquipment(
      Equipment equipment, CharacterClass characterClass) async {
    final newStatModifier = generateRandomTestStatModifier(
        equipment.id, equipment.type.slot, characterClass);
    await statModifiersRepository.insertStatModifier(newStatModifier);
    final upgradedEquipment = equipment.copyWith(
      rarity: Rarity.values[equipment.rarity.index + 1],
    );
    await equipmentRepository.updateEquipment(upgradedEquipment);
  }

  // The base Attack/Armor range at a tier (vault: Tiers, "Tier-Based Value
  // Formulas"): 4–8 at Tier I on the base-stat curve, ×1.5 per tier, which
  // gives the staff and robe tables' 6–12, 9–18, 14–27, 20–41 and 30–61.
  static const int tierOneBaseMin = 4;
  static const int tierOneBaseMax = 8;

  static BaseStatRange baseStatRange(int tier) {
    final scale = pow(1.5, tier - 1);
    return BaseStatRange(
        (tierOneBaseMin * scale).round(), (tierOneBaseMax * scale).round());
  }

  // Slots with a base Armor value; weapons have Attack, and amulets and
  // rings have no base stat (vault: Equipment Modifiers).
  static bool hasBaseArmor(EquipmentSlot slot) =>
      slot != EquipmentSlot.weapon &&
      slot != EquipmentSlot.neck &&
      slot != EquipmentSlot.ring;

  // A dropped item (vault: Equipment/Overview, "Gear Drops"): a random slot
  // the character's class can wear, at [tier], with one random modifier
  // per rarity step from that slot's pool (no repeats while the pool
  // lasts), and its base Attack or Armor rolled in the tier's range.
  static Equipment generateDrop(
    Character character, {
    required Rarity rarity,
    required int tier,
    Random? random,
  }) {
    final rng = random ?? Random();
    final equipmentId = Uuid().v4();
    final types =
        EquipmentType.availableEquipmentTypes(character.characterClass);
    final type = types[rng.nextInt(types.length)];
    final range = baseStatRange(tier);
    int rollBase() => range.min + rng.nextInt(range.max - range.min + 1);
    final isWeapon = type.slot == EquipmentSlot.weapon;

    final pool = [
      ...StatModifierType.availableStatModifierTypes(
          type.slot, character.characterClass)
    ];
    final modifiers = <StatModifier>[];
    for (var i = 0; i < rarity.index && pool.isNotEmpty; i++) {
      final modifierType = StatModifierType.pickFromPool(pool, rng);
      pool.remove(modifierType);
      modifiers.add(StatModifier(
        id: Uuid().v4(),
        equipmentId: equipmentId,
        type: modifierType,
        location: StatModifierLocation.equipment,
        tier: tier,
      ));
    }

    return Equipment(
      id: equipmentId,
      characterId: character.id,
      rarity: rarity,
      type: type,
      tier: tier,
      attackPower: isWeapon ? rollBase() : 0,
      damageType: DamageType.physical,
      armorValue: hasBaseArmor(type.slot) ? rollBase() : 0,
      statModifiers: modifiers,
    );
  }

  StatModifier generateRandomTestStatModifier(String equipmentId,
      EquipmentSlot equipmentSlot, CharacterClass characterClass) {
    final availableStatModifierTypes =
        StatModifierType.availableStatModifierTypes(
            equipmentSlot, characterClass);
    final statModifierType =
        StatModifierType.pickFromPool(availableStatModifierTypes, Random());
    final statModifier = StatModifier(
      id: Uuid().v4(),
      equipmentId: equipmentId,
      type: statModifierType,
      location: StatModifierLocation.equipment,
      tier: 1,
    );
    return statModifier;
  }
}

class BaseStatRange {
  final int min;
  final int max;
  const BaseStatRange(this.min, this.max);
}
