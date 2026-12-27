import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';

Character _character(CharacterClass characterClass) {
  return Character(
    id: 'character-1',
    name: 'Test',
    characterClass: characterClass,
    level: 1,
    gold: 0,
    currentExp: 0,
    currentHealth: 10,
    actionPoints: 0,
  );
}

void main() {
  dropTests();
  group('generateStarterWeapon', () {
    test('picks each class\'s primary weapon type', () {
      expect(
          EquipmentService.generateStarterWeapon(
                  _character(CharacterClass.warrior))
              .type,
          EquipmentType.swordAndShield);
      expect(
          EquipmentService.generateStarterWeapon(
                  _character(CharacterClass.rogue))
              .type,
          EquipmentType.daggers);
      expect(
          EquipmentService.generateStarterWeapon(
                  _character(CharacterClass.mage))
              .type,
          EquipmentType.staff);
    });

    test(
        'is Common Tier I, base attack at the middle of its type\'s range, '
        'no modifiers', () {
      final weapon = EquipmentService.generateStarterWeapon(
          _character(CharacterClass.mage));
      expect(weapon.rarity, Rarity.common);
      expect(weapon.tier, 1);
      expect(weapon.attackPower, 7); // Oak Staff: 5–10 (4–8 × 1.2)
      expect(weapon.armorValue, 0);
      expect(weapon.damageType, DamageType.physical);
      expect(weapon.statModifiers, isEmpty);
    });

    test('the Warrior\'s sword & shield has lower attack plus base Armor', () {
      final weapon = EquipmentService.generateStarterWeapon(
          _character(CharacterClass.warrior));
      expect(weapon.attackPower, 5); // 3–7 (4–8 × 0.85)
      expect(weapon.armorValue, 6); // middle of 4–8
    });

    test('the Rogue\'s daggers have lower attack', () {
      final weapon = EquipmentService.generateStarterWeapon(
          _character(CharacterClass.rogue));
      expect(weapon.attackPower, 5);
      expect(weapon.armorValue, 0);
    });

    test('the resulting weapon gives a character non-zero attack power', () {
      final character = _character(CharacterClass.mage);
      final weapon = EquipmentService.generateStarterWeapon(character);
      final stats = PlayerCombatStats(
          playerLevel: character.level,
          characterClass: character.characterClass,
          equipments: [weapon]);
      expect(stats.physicalAttackPower, 7);
    });

    test('is deterministic, not randomized, across repeated calls', () {
      final character = _character(CharacterClass.warrior);
      final a = EquipmentService.generateStarterWeapon(character);
      final b = EquipmentService.generateStarterWeapon(character);
      expect(a.type, b.type);
      expect(a.rarity, b.rarity);
      expect(a.tier, b.tier);
      expect(a.attackPower, b.attackPower);
    });
  });
}

void dropTests() {
  group('generateDrop', () {
    test('has one modifier per rarity step, none repeated', () {
      for (final rarity in Rarity.values) {
        for (var i = 0; i < 20; i++) {
          final item = EquipmentService.generateDrop(
              _character(CharacterClass.mage),
              rarity: rarity,
              tier: 1);
          expect(item.rarity, rarity);
          expect(item.statModifiers.length, rarity.index);
          expect(item.statModifiers.map((m) => m.type).toSet().length,
              item.statModifiers.length);
        }
      }
    });

    test('rolls base stats in the tier range, by slot', () {
      for (var i = 0; i < 200; i++) {
        final item = EquipmentService.generateDrop(
            _character(CharacterClass.warrior),
            rarity: Rarity.common,
            tier: 1);
        final slot = item.type.slot;
        if (item.type == EquipmentType.twoHandedSword) {
          expect(item.attackPower, inInclusiveRange(5, 10)); // ×1.2
          expect(item.armorValue, 0);
        } else if (item.type == EquipmentType.swordAndShield) {
          expect(item.attackPower, inInclusiveRange(3, 7)); // ×0.85
          expect(item.armorValue, inInclusiveRange(4, 8));
        } else if (slot == EquipmentSlot.neck || slot == EquipmentSlot.ring) {
          expect(item.attackPower, 0);
          expect(item.armorValue, 0);
        } else {
          expect(item.attackPower, 0);
          expect(item.armorValue, inInclusiveRange(4, 8));
        }
        expect(item.tier, 1);
      }
    });

    test('only gives slots the class can wear', () {
      final allowed =
          EquipmentType.availableEquipmentTypes(CharacterClass.rogue).toSet();
      for (var i = 0; i < 50; i++) {
        expect(
            allowed.contains(EquipmentService.generateDrop(
                    _character(CharacterClass.rogue),
                    rarity: Rarity.rare,
                    tier: 1)
                .type),
            isTrue);
      }
    });

    test('base stat ranges follow the Tiers note tables', () {
      String r(int t) {
        final range = EquipmentService.baseStatRange(t);
        return '${range.min}-${range.max}';
      }

      expect([for (var t = 1; t <= 6; t++) r(t)],
          ['4-8', '6-12', '9-18', '14-27', '20-41', '30-61']);
    });

    test('Raise Rarity adds a modifier the item doesn\'t have yet', () {
      final item = EquipmentService.generateDrop(
          _character(CharacterClass.mage),
          rarity: Rarity.epic,
          tier: 1);
      for (var i = 0; i < 30; i++) {
        final added =
            EquipmentService.generateStatModifier(item, CharacterClass.mage);
        expect(
            item.statModifiers.map((m) => m.type), isNot(contains(added.type)));
      }
    });
  });
}
