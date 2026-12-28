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
  // at the middle of its type's Tier I range (the Oak Staff's 5–10 gives
  // 7), Physical, no modifiers. The Mage's is the Oak Staff, the
  // Warrior's a sword & shield, the Rogue's daggers. Also re-equipped by
  // the reset/delete-gear developer actions.
  //
  // Pure — no DB — so it's static and unit testable on its own (see
  // equipment_service_test.dart).
  static int starterWeaponAttackPower(EquipmentType type) {
    final range = baseStatRange(1, factor: type.attackFactor);
    return (range.min + range.max) ~/ 2;
  }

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
    final type = starterWeaponType(characterClass);
    final baseRange = baseStatRange(1);
    return Equipment(
      id: Uuid().v4(),
      characterId: characterId,
      rarity: Rarity.common,
      type: type,
      tier: 1,
      attackPower: starterWeaponAttackPower(type),
      damageType: DamageType.physical,
      armorValue: type.hasBaseArmor ? (baseRange.min + baseRange.max) ~/ 2 : 0,
      statModifiers: const [],
    );
  }

  Future<void> upgradeEquipment(
      Equipment equipment, CharacterClass characterClass) async {
    final newStatModifier = generateStatModifier(equipment, characterClass);
    await statModifiersRepository.insertStatModifier(newStatModifier);
    final upgradedEquipment = equipment.copyWith(
      rarity: Rarity.values[equipment.rarity.index + 1],
    );
    await equipmentRepository.updateEquipment(upgradedEquipment);
  }

  /// Raise Tier on [equipment] (vault: Equipment/Forge, "Raise Tier"):
  /// one tier up, keeping rarity, modifiers and sockets. Modifier values
  /// follow the item's tier, so they rescale by themselves; the name and
  /// art come from the tier too.
  Future<Equipment> raiseTier(Equipment equipment) async {
    final raised = raisedTier(equipment);
    await equipmentRepository.updateEquipment(raised);
    return raised;
  }

  /// [equipment] one tier up, with base Attack and Armor moved to the new
  /// tier's range at the same position in it (a high roll stays high).
  /// Pure, so it's unit testable.
  static Equipment raisedTier(Equipment equipment) {
    final from = equipment.tier;
    final to = from + 1;
    final factor = equipment.type.attackFactor;
    return equipment.copyWith(
      tier: to,
      attackPower: equipment.attackPower > 0
          ? rescaleBaseStat(
              equipment.attackPower,
              baseStatRange(from, factor: factor),
              baseStatRange(to, factor: factor))
          : 0,
      armorValue: equipment.armorValue > 0
          ? rescaleBaseStat(
              equipment.armorValue, baseStatRange(from), baseStatRange(to))
          : 0,
    );
  }

  /// [value]'s position in [from], carried to the same position in [to].
  /// Not clamped: an older item outside its tier's range stays as far
  /// outside it, so nothing it had is lost. Never below 1.
  static int rescaleBaseStat(int value, BaseStatRange from, BaseStatRange to) {
    final width = from.max - from.min;
    final position = width == 0 ? 0.5 : (value - from.min) / width;
    return max(1, (to.min + position * (to.max - to.min)).round());
  }

  // The base Attack/Armor range at a tier (vault: Tiers, "Tier-Based Value
  // Formulas"): 4–8 at Tier I on the base-stat curve, ×1.5 per tier, which
  // gives the staff and robe tables' 6–12, 9–18, 14–27, 20–41 and 30–61.
  static const int tierOneBaseMin = 4;
  static const int tierOneBaseMax = 8;

  // [factor] is a weapon type's attack factor (EquipmentType.attackFactor).
  static BaseStatRange baseStatRange(int tier, {double factor = 1}) {
    final scale = pow(1.5, tier - 1) * factor;
    return BaseStatRange(
        (tierOneBaseMin * scale).round(), (tierOneBaseMax * scale).round());
  }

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
    BaseStatRange range(double factor) => baseStatRange(tier, factor: factor);
    int roll(BaseStatRange r) => r.min + rng.nextInt(r.max - r.min + 1);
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
      ));
    }

    return Equipment(
      id: equipmentId,
      characterId: character.id,
      rarity: rarity,
      type: type,
      tier: tier,
      attackPower: isWeapon ? roll(range(type.attackFactor)) : 0,
      damageType: DamageType.physical,
      armorValue: type.hasBaseArmor ? roll(range(1)) : 0,
      statModifiers: modifiers,
    );
  }

  // One new modifier for Raise Rarity: from the item's pool for the
  // class, skipping types it already has while any are left.
  static StatModifier generateStatModifier(
      Equipment equipment, CharacterClass characterClass,
      {Random? random}) {
    final pool = StatModifierType.availableStatModifierTypes(
        equipment.type.slot, characterClass);
    final existing = equipment.statModifiers.map((m) => m.type).toSet();
    final fresh = pool.where((t) => !existing.contains(t)).toList();
    return StatModifier(
      id: Uuid().v4(),
      equipmentId: equipment.id,
      type: StatModifierType.pickFromPool(
          fresh.isEmpty ? pool : fresh, random ?? Random()),
      location: StatModifierLocation.equipment,
    );
  }
}

class BaseStatRange {
  final int min;
  final int max;
  const BaseStatRange(this.min, this.max);
}
