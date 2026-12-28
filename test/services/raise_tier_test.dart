import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/town/forging/forge/forge_state.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/forge_service.dart';

// Raise Tier (C2, QUES-17; vault: Equipment/Forge, "Raise Tier", and
// Tiers, "Tier-Based Value Formulas").

GameData _shippedData() => GameData.fromJson(
      materialsJson: jsonDecode(File('data/materials.json').readAsStringSync())
          as List<dynamic>,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync())
              as List<dynamic>,
    );

const _crit = StatModifier(
    id: 'mod-crit',
    location: StatModifierLocation.equipment,
    equipmentId: 'item',
    type: StatModifierType.critChance);

Equipment _item(
  EquipmentType type, {
  Rarity rarity = Rarity.rare,
  int tier = 1,
  int attack = 0,
  int armor = 0,
  List<StatModifier> mods = const [_crit],
}) =>
    Equipment(
      id: 'item',
      characterId: 'character',
      rarity: rarity,
      type: type,
      tier: tier,
      attackPower: attack,
      damageType: DamageType.physical,
      armorValue: armor,
      statModifiers: mods,
    );

void main() {
  final data = _shippedData();

  group('modifier tier curves', () {
    test('flat lines (+Attack, +Armor) follow ×1.5 per tier, whole numbers',
        () {
      for (final type in [
        StatModifierType.attackPower,
        StatModifierType.armor
      ]) {
        expect([for (var t = 1; t <= 6; t++) type.equipmentTierValue(t)],
            [4, 6, 9, 14, 20, 30]);
      }
    });

    test('percentage lines follow +50% of the Tier I value per tier', () {
      final crit = StatModifierType.critChance;
      expect(crit.equipmentTierValue(1), closeTo(0.03, 1e-9));
      expect(crit.equipmentTierValue(4), closeTo(0.075, 1e-9));
      expect(crit.equipmentTierValue(6), closeTo(0.105, 1e-9));
      // Vault example: base cooldown 4% → 10% at Tier IV, Max HP the same.
      expect(
          StatModifierType.cooldown.equipmentTierValue(4), closeTo(0.10, 1e-9));
      expect(
          StatModifierType.health.equipmentTierValue(6), closeTo(0.14, 1e-9));
    });

    test('every line keeps its Tier I value, and follows its curve', () {
      for (final type in StatModifierType.values) {
        final base = type.equipmentTierValue(1);
        for (var t = 2; t <= 6; t++) {
          final expected = type.isPercentage()
              ? base * (1 + (t - 1) * 0.5)
              : (base * pow(1.5, t - 1)).roundToDouble();
          expect(type.equipmentTierValue(t), closeTo(expected, 1e-9),
              reason: '$type at tier $t');
        }
      }
    });

    test('Tier I values are the ones items had before C2', () {
      // The old curve was tier × k, so Tier I was k.
      const before = {
        StatModifierType.attackPower: 4.0,
        StatModifierType.armor: 4.0,
        StatModifierType.critChance: .03,
        StatModifierType.critDamage: .1,
        StatModifierType.health: .04,
        StatModifierType.goldGain: .1,
        StatModifierType.fireResist: .1,
        StatModifierType.elementalDamage: .03,
      };
      before.forEach((type, value) =>
          expect(type.equipmentTierValue(1), closeTo(value, 1e-9)));
    });
  });

  group('raiseTierCost', () {
    final q2 = ForgeService.questGold(2, data.questZones);

    test('Common: 6 Q at the target tier and 10 of its shard', () {
      final cost = ForgeService.raiseTierCost(
          _item(EquipmentType.staff, rarity: Rarity.common, attack: 6),
          zones: data.questZones,
          materials: data.materials)!;
      expect(cost.gold, 6 * q2);
      expect(cost.materialCount, 10);
      expect(cost.material!.upgradeTier, 2);
      expect(cost.material!.name, 'Granite Shard');
    });

    test('rarity multiplies both: ×1, ×1.5, ×2, ×3, ×4', () {
      final costs = [
        for (final r in Rarity.values)
          ForgeService.raiseTierCost(_item(EquipmentType.ring, rarity: r),
              zones: data.questZones, materials: data.materials)!
      ];
      expect([for (final c in costs) c.materialCount], [10, 15, 20, 30, 40]);
      expect([for (final c in costs) c.gold],
          [6 * q2, 9 * q2, 12 * q2, 18 * q2, 24 * q2]);
    });

    test('a Legendary at Tier I costs 24 Q and 40 Granite Shard', () {
      final cost = ForgeService.raiseTierCost(
          _item(EquipmentType.amulet, rarity: Rarity.legendary),
          zones: data.questZones,
          materials: data.materials)!;
      expect(cost.gold, 24 * q2);
      expect(cost.materialCount, 40);
    });

    test('Tier VI has no cost: it\'s the highest tier', () {
      expect(
          ForgeService.raiseTierCost(_item(EquipmentType.ring, tier: 6),
              zones: data.questZones, materials: data.materials),
          isNull);
      final five = ForgeService.raiseTierCost(
          _item(EquipmentType.ring, tier: 5),
          zones: data.questZones,
          materials: data.materials)!;
      expect(five.material!.upgradeTier, 6);
    });
  });

  group('raisedTier', () {
    test('keeps rarity and modifiers; tier +1, name follows', () {
      final before = _item(EquipmentType.staff,
          rarity: Rarity.epic, attack: 7, mods: const [_crit]);
      final after = EquipmentService.raisedTier(before);
      expect(after.tier, 2);
      expect(after.rarity, Rarity.epic);
      expect(after.statModifiers.map((m) => m.id), ['mod-crit']);
      expect(after.itemName(after.type, CharacterClass.mage), 'Willow Staff');
      expect(after.iconPath(CharacterClass.mage), endsWith('staff-2.png'));
    });

    test('a high roll stays high, a low roll stays low', () {
      // Staff ×1.2: Tier I 5–10, Tier II 7–14.
      final staffT1 = EquipmentService.baseStatRange(1, factor: 1.2);
      final staffT2 = EquipmentService.baseStatRange(2, factor: 1.2);
      expect(
          EquipmentService.raisedTier(
                  _item(EquipmentType.staff, attack: staffT1.max))
              .attackPower,
          staffT2.max);
      expect(
          EquipmentService.raisedTier(
                  _item(EquipmentType.staff, attack: staffT1.min))
              .attackPower,
          staffT2.min);
    });

    test('armor rescales on the armor range; a top roll lands on the top', () {
      for (var t = 1; t < 6; t++) {
        final from = EquipmentService.baseStatRange(t);
        final to = EquipmentService.baseStatRange(t + 1);
        final helmet = _item(EquipmentType.helmet, tier: t, armor: from.max);
        expect(EquipmentService.raisedTier(helmet).armorValue, to.max);
      }
    });

    test('sword & shield rescales both Attack and Armor', () {
      final after = EquipmentService.raisedTier(
          _item(EquipmentType.swordAndShield, attack: 5, armor: 6));
      final a1 = EquipmentService.baseStatRange(1, factor: 0.85);
      final a2 = EquipmentService.baseStatRange(2, factor: 0.85);
      expect(after.attackPower, EquipmentService.rescaleBaseStat(5, a1, a2));
      expect(after.armorValue, 9); // the middle of 4–8 → the middle of 6–12
    });

    test('amulets and rings have no base stat to raise', () {
      final after = EquipmentService.raisedTier(_item(EquipmentType.amulet));
      expect(after.attackPower, 0);
      expect(after.armorValue, 0);
    });

    test('an older roll outside the range keeps its place, never below 1', () {
      const from = BaseStatRange(4, 8);
      const to = BaseStatRange(6, 12);
      expect(EquipmentService.rescaleBaseStat(10, from, to), 15);
      expect(EquipmentService.rescaleBaseStat(1, from, to), 2); // 1.5
      expect(
          EquipmentService.rescaleBaseStat(
              1, const BaseStatRange(8, 9), const BaseStatRange(1, 2)),
          1);
    });
  });

  group('ForgeState', () {
    test('the Tier action blocks at Tier VI; Rarity still works', () {
      final item = _item(EquipmentType.ring, tier: 6, rarity: Rarity.rare);
      final tier =
          ForgeState(selectedEquipment: item, action: ForgeAction.tier);
      expect(tier.atCeiling, isTrue);
      expect(tier.blockFor(1000000), ForgeBlock.highestTier);
      final rarity =
          ForgeState(selectedEquipment: item, action: ForgeAction.rarity);
      expect(rarity.atCeiling, isFalse);
    });

    test('a Legendary can still raise its tier', () {
      final item = _item(EquipmentType.ring, rarity: Rarity.legendary);
      expect(
          ForgeState(selectedEquipment: item, action: ForgeAction.rarity)
              .blockFor(0),
          ForgeBlock.alreadyLegendary);
      expect(
          ForgeState(selectedEquipment: item, action: ForgeAction.tier)
              .atCeiling,
          isFalse);
    });
  });
}
