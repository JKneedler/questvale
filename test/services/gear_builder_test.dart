import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/gear_builder.dart';

const _mage = Character(
  id: 'c',
  name: 'Lab',
  characterClass: CharacterClass.mage,
  level: 80,
  gold: 0,
  currentExp: 0,
  currentHealth: 1,
  actionPoints: 0,
);

GearBuildProblem? _problem(
  EquipmentType type,
  Rarity rarity,
  List<StatModifierType> modifiers, {
  int tier = 1,
}) =>
    GearBuilder.problemWith(
      characterClass: CharacterClass.mage,
      type: type,
      tier: tier,
      rarity: rarity,
      modifiers: modifiers,
    );

void main() {
  final staffPool =
      GearBuilder.poolFor(EquipmentType.staff, CharacterClass.mage);
  final bootsPool =
      GearBuilder.poolFor(EquipmentType.boots, CharacterClass.mage);

  test('the pool is the class\'s real pool for the slot', () {
    expect(
        staffPool,
        StatModifierType.availableStatModifierTypes(
            EquipmentSlot.weapon, CharacterClass.mage));
  });

  group('modifier count follows rarity', () {
    test('Common 0 up to Legendary 4', () {
      for (final rarity in Rarity.values) {
        expect(
            GearBuilder.modifierCount(
                rarity, EquipmentType.staff, CharacterClass.mage),
            rarity.index);
      }
    });

    test('exactly the count is required', () {
      expect(
          _problem(
              EquipmentType.staff, Rarity.rare, staffPool.take(2).toList()),
          isNull);
      expect(
          _problem(
              EquipmentType.staff, Rarity.rare, staffPool.take(1).toList()),
          GearBuildProblem.tooFewModifiers);
      expect(
          _problem(
              EquipmentType.staff, Rarity.rare, staffPool.take(3).toList()),
          GearBuildProblem.tooManyModifiers);
      expect(_problem(EquipmentType.staff, Rarity.common, const []), isNull);
    });
  });

  test('modifiers outside the slot\'s pool are refused', () {
    final notOnBoots =
        StatModifierType.values.firstWhere((t) => !bootsPool.contains(t));
    expect(_problem(EquipmentType.boots, Rarity.uncommon, [notOnBoots]),
        GearBuildProblem.outsidePool);
  });

  test('duplicate types are refused', () {
    expect(
        _problem(EquipmentType.staff, Rarity.rare,
            [staffPool.first, staffPool.first]),
        GearBuildProblem.duplicate);
  });

  test('items of another class and tiers outside I–VI are refused', () {
    expect(_problem(EquipmentType.bow, Rarity.common, const []),
        GearBuildProblem.notInClass);
    expect(_problem(EquipmentType.staff, Rarity.common, const [], tier: 7),
        GearBuildProblem.badTier);
    expect(_problem(EquipmentType.staff, Rarity.common, const [], tier: 0),
        GearBuildProblem.badTier);
  });

  test('fillRandom tops up to the count from the pool, no duplicates', () {
    for (var seed = 0; seed < 50; seed++) {
      final picks = GearBuilder.fillRandom(
        characterClass: CharacterClass.mage,
        type: EquipmentType.staff,
        rarity: Rarity.legendary,
        picks: [staffPool.first],
        random: Random(seed),
      );
      expect(picks.length, 4);
      expect(picks.first, staffPool.first);
      expect(picks.toSet().length, 4);
      expect(picks.every(staffPool.contains), isTrue);
      expect(_problem(EquipmentType.staff, Rarity.legendary, picks), isNull);
    }
  });

  group('build', () {
    test('base stat is Low, Mid or High of the tier\'s real range', () {
      final range = EquipmentService.baseStatRange(6,
          factor: EquipmentType.staff.attackFactor);
      int attack(BaseStatPick pick) => GearBuilder.build(
            character: _mage,
            type: EquipmentType.staff,
            tier: 6,
            rarity: Rarity.common,
            modifiers: const [],
            baseStat: pick,
          ).attackPower;
      expect(attack(BaseStatPick.low), range.min);
      expect(attack(BaseStatPick.high), range.max);
      expect(attack(BaseStatPick.mid), inInclusiveRange(range.min, range.max));
    });

    test('armor pieces get Armor, jewellery gets neither', () {
      final robe = GearBuilder.build(
          character: _mage,
          type: EquipmentType.chestplate,
          tier: 3,
          rarity: Rarity.common,
          modifiers: const []);
      expect(robe.armorValue, EquipmentService.baseStatRange(3).max);
      expect(robe.attackPower, 0);
      final ring = GearBuilder.build(
          character: _mage,
          type: EquipmentType.ring,
          tier: 3,
          rarity: Rarity.common,
          modifiers: const []);
      expect(ring.armorValue, 0);
      expect(ring.attackPower, 0);
    });

    test('a legal build carries its modifiers; an illegal one throws', () {
      final mods = staffPool.take(4).toList();
      final staff = GearBuilder.build(
          character: _mage,
          type: EquipmentType.staff,
          tier: 6,
          rarity: Rarity.legendary,
          modifiers: mods);
      expect(staff.statModifiers.map((m) => m.type), mods);
      expect(
          staff.statModifiers.every((m) => m.equipmentId == staff.id), isTrue);
      expect(staff.tier, 6);
      expect(
          () => GearBuilder.build(
              character: _mage,
              type: EquipmentType.staff,
              tier: 6,
              rarity: Rarity.legendary,
              modifiers: mods.take(3).toList()),
          throwsArgumentError);
    });
  });
}
