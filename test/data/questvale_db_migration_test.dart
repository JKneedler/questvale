import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/helpers/shared_enums.dart';

// v19 StatModifierType indexes, as saved before v22.
const _v19AttackPower = 0;
const _v19PhysicalDamage = 1;
const _v19FireDamage = 2;
const _v19StatusEffectChance = 8;
const _v19StatusEffectDuration = 9;
const _v19Armor = 10;
const _v19ResourceRegen = 13;
const _v19GoldGain = 18;
const _v19MotePotency = 22;

SavedModifierRow _row(String id, int v19Type,
        {String? equipmentId = 'item',
        EquipmentType? type = EquipmentType.staff,
        CharacterClass cls = CharacterClass.mage}) =>
    SavedModifierRow(
      id: id,
      equipmentId: equipmentId,
      savedType: v19Type,
      equipmentType: type?.index,
      characterClass: cls.index,
    );

void main() {
  group('v19 → v22 type indexes', () {
    test('kept types shift past the two removed ones', () {
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19AttackPower),
          StatModifierType.attackPower.index);
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19StatusEffectDuration),
          StatModifierType.statusEffectDuration.index);
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19Armor),
          StatModifierType.armor.index);
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19GoldGain),
          StatModifierType.goldGain.index);
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19MotePotency), 20);
    });

    test('Status Effect Chance and Resource Regen are gone', () {
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19StatusEffectChance), isNull);
      expect(QuestvaleDB.v19ToV22TypeIndex(_v19ResourceRegen), isNull);
    });
  });

  group('planEquipmentCleanup', () {
    test('keeps valid modifiers and moves their index', () {
      final plan = QuestvaleDB.planEquipmentCleanup([
        _row('a', _v19FireDamage),
        _row('b', _v19AttackPower),
      ], Random(1));
      expect(plan, {
        'a': StatModifierType.fireDamage.index,
        'b': StatModifierType.attackPower.index,
      });
    });

    test('re-rolls removed and out-of-pool types within the slot, no repeats',
        () {
      for (var seed = 0; seed < 50; seed++) {
        final plan = QuestvaleDB.planEquipmentCleanup([
          _row('keep', _v19FireDamage),
          _row('sec', _v19StatusEffectChance), // removed
          _row('mote', _v19MotePotency), // no longer on gear
          _row('phys', _v19PhysicalDamage), // Mage can't use Physical
        ], Random(seed));
        final pool = StatModifierType.availableStatModifierTypes(
            EquipmentSlot.weapon, CharacterClass.mage);
        final types =
            plan.values.map((i) => StatModifierType.values[i!]).toList();
        expect(types.toSet(), hasLength(4), reason: 'no repeats');
        expect(pool, containsAll(types));
        expect(plan['keep'], StatModifierType.fireDamage.index);
      }
    });

    test('Resource Regen on an amulet re-rolls from the amulet pool', () {
      final plan = QuestvaleDB.planEquipmentCleanup(
          [_row('rr', _v19ResourceRegen, type: EquipmentType.amulet)],
          Random(3));
      expect(
          StatModifierType.availableStatModifierTypes(
              EquipmentSlot.neck, CharacterClass.mage),
          contains(StatModifierType.values[plan['rr']!]));
    });

    test('deletes when the pool has nothing left', () {
      final rows = [
        for (var i = 0; i < 6; i++)
          _row('r$i', _v19StatusEffectChance,
              type: EquipmentType.ring, cls: CharacterClass.warrior),
      ];
      final plan = QuestvaleDB.planEquipmentCleanup(rows, Random(2));
      // A Warrior ring has 4 choices: Crit Chance, Crit Damage, Lifesteal,
      // Physical %.
      expect(plan.values.where((v) => v != null), hasLength(4));
      expect(plan.values.where((v) => v == null), hasLength(2));
    });

    test('a modifier with no item keeps its type, or goes if removed', () {
      final plan = QuestvaleDB.planEquipmentCleanup([
        _row('x', _v19Armor, equipmentId: null, type: null),
        _row('y', _v19ResourceRegen, equipmentId: null, type: null),
      ], Random(1));
      expect(plan['x'], StatModifierType.armor.index);
      expect(plan['y'], isNull);
    });
  });

  group('v24: Mote Potency removed', () {
    // v23 indexes.
    const v23FireDamage = 2;
    const v23MotePotency = 20;
    const v23Penetration = 21;
    const v23BurnDamage = 25;
    const v23RedirectDamage = 31;

    test('later indexes move down one; Mote Potency is gone', () {
      expect(QuestvaleDB.v23ToV24TypeIndex(v23FireDamage),
          StatModifierType.fireDamage.index);
      expect(QuestvaleDB.v23ToV24TypeIndex(v23MotePotency), isNull);
      expect(QuestvaleDB.v23ToV24TypeIndex(v23Penetration),
          StatModifierType.penetration.index);
      expect(QuestvaleDB.v23ToV24TypeIndex(v23BurnDamage),
          StatModifierType.burnDamage.index);
      expect(QuestvaleDB.v23ToV24TypeIndex(v23RedirectDamage),
          StatModifierType.redirectDamage.index);
    });

    test('a saved Mote Potency modifier is re-rolled from the item\'s pool',
        () {
      for (var seed = 0; seed < 30; seed++) {
        final plan = QuestvaleDB.planModifierRemap([
          _row('fire', v23FireDamage, type: EquipmentType.gloves),
          _row('burn', v23BurnDamage, type: EquipmentType.gloves),
          _row('mote', v23MotePotency, type: EquipmentType.gloves),
        ], QuestvaleDB.v23ToV24TypeIndex, Random(seed));
        expect(plan['fire'], StatModifierType.fireDamage.index);
        expect(plan['burn'], StatModifierType.burnDamage.index);
        final pool = StatModifierType.availableStatModifierTypes(
            EquipmentSlot.hands, CharacterClass.mage);
        final rerolled = StatModifierType.values[plan['mote']!];
        expect(pool, contains(rerolled));
        expect(
            rerolled,
            isNot(anyOf(
                StatModifierType.fireDamage, StatModifierType.burnDamage)));
      }
    });

    test('v19 → today maps through both removals', () {
      expect(QuestvaleDB.v19ToCurrentTypeIndex(_v19MotePotency), isNull);
      expect(QuestvaleDB.v19ToCurrentTypeIndex(_v19GoldGain),
          StatModifierType.goldGain.index);
    });

    test('the passive keeps its skill row under the new id', () {
      expect(QuestvaleDB.motePotencySkillId, 'mage-1-mote_potency');
      expect(QuestvaleDB.kindlingSpiritSkillId, 'mage-1-kindling_spirit');
    });
  });
}
