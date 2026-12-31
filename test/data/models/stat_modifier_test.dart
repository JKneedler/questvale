import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';

List<StatModifierType> _pool(EquipmentSlot slot, CharacterClass cls) =>
    StatModifierType.availableStatModifierTypes(slot, cls);

Equipment _item(EquipmentType type,
        {int tier = 1, List<StatModifierType> mods = const []}) =>
    Equipment(
      id: 'eq-${type.name}',
      characterId: 'char-1',
      rarity: Rarity.common,
      type: type,
      tier: tier,
      attackPower: 0,
      damageType: DamageType.physical,
      armorValue: 0,
      statModifiers: [
        for (final m in mods)
          StatModifier(
              id: 'mod-${m.name}',
              location: StatModifierLocation.equipment,
              type: m),
      ],
    );

void main() {
  group('StatModifierType — B10 changes', () {
    test('removed types are gone; new ones exist', () {
      final names = StatModifierType.values.map((t) => t.name).toSet();
      for (final removed in [
        'statusEffectChance',
        'resourceRegen',
        'apEfficiency',
      ]) {
        expect(names, isNot(contains(removed)));
      }
      expect(
          names, containsAll(['penetration', 'tenacity', 'eliteBossDamage']));
    });

    test('saved indices (the v22 migration and skills.json rely on them)', () {
      expect(StatModifierType.statusEffectDuration.index, 8);
      expect(StatModifierType.fireResist.index, 17);
      // Mote Potency (20) was removed in v24.
      expect(StatModifierType.penetration.index, 20);
      expect(StatModifierType.burnDamage.index, 24);
      expect(StatModifierType.shieldStrength.index, 25);
      expect(StatModifierType.redirectDamage.index, 30);
    });
  });

  group('per-class pools (vault: Equipment Modifiers, Per-class pools)', () {
    test('the Mage pools match the table', () {
      const mage = CharacterClass.mage;
      expect(
          _pool(EquipmentSlot.weapon, mage),
          unorderedEquals(const [
            StatModifierType.attackPower,
            StatModifierType.critChance,
            StatModifierType.critDamage,
            StatModifierType.lifeSteal,
            StatModifierType.penetration,
            StatModifierType.fireDamage,
            StatModifierType.iceDamage,
            StatModifierType.elementalDamage,
          ]));
      expect(_pool(EquipmentSlot.body, mage),
          contains(StatModifierType.shieldStrength));
      expect(_pool(EquipmentSlot.feet, mage),
          contains(StatModifierType.statusEffectDuration));
      expect(_pool(EquipmentSlot.hands, mage),
          contains(StatModifierType.burnDamage));
    });

    test('the Warrior never rolls Status Duration; the Rogue does', () {
      expect(_pool(EquipmentSlot.feet, CharacterClass.warrior),
          isNot(contains(StatModifierType.statusEffectDuration)));
      expect(_pool(EquipmentSlot.feet, CharacterClass.rogue),
          contains(StatModifierType.statusEffectDuration));
    });

    test(
        'damage type % by class: Mage Fire/Ice, Warrior Physical, Rogue '
        'Physical/Poison', () {
      for (final slot in [
        EquipmentSlot.weapon,
        EquipmentSlot.hands,
        EquipmentSlot.neck,
        EquipmentSlot.ring,
      ]) {
        final mage = _pool(slot, CharacterClass.mage);
        expect(
            mage,
            containsAll(
                [StatModifierType.fireDamage, StatModifierType.iceDamage]));
        expect(mage, isNot(contains(StatModifierType.physicalDamage)));
        expect(mage, isNot(contains(StatModifierType.poisonDamage)));

        final warrior = _pool(slot, CharacterClass.warrior);
        expect(warrior, contains(StatModifierType.physicalDamage));
        expect(warrior, isNot(contains(StatModifierType.fireDamage)));
        expect(warrior, isNot(contains(StatModifierType.poisonDamage)));

        final rogue = _pool(slot, CharacterClass.rogue);
        expect(
            rogue,
            containsAll([
              StatModifierType.physicalDamage,
              StatModifierType.poisonDamage
            ]));
        expect(rogue, isNot(contains(StatModifierType.iceDamage)));
      }
    });

    test('class lines only roll for their class', () {
      const only = {
        StatModifierType.elementalDamage: CharacterClass.mage,
        StatModifierType.burnDamage: CharacterClass.mage,
        StatModifierType.counterDamage: CharacterClass.warrior,
        StatModifierType.lowHealthDamage: CharacterClass.warrior,
        StatModifierType.ambushDamage: CharacterClass.rogue,
        StatModifierType.venomPotency: CharacterClass.rogue,
        StatModifierType.redirectDamage: CharacterClass.rogue,
      };
      for (final entry in only.entries) {
        for (final cls in CharacterClass.values) {
          final rolls = EquipmentSlot.values
              .any((slot) => _pool(slot, cls).contains(entry.key));
          expect(rolls, cls == entry.value, reason: '${entry.key} for $cls');
        }
      }
      expect(
          EquipmentSlot.values.any((slot) => _pool(slot, CharacterClass.rogue)
              .contains(StatModifierType.shieldStrength)),
          isFalse);
    });

    test('Mote Potency is gone from the enum (v24)', () {
      expect(StatModifierType.values.map((t) => t.name),
          isNot(contains('motePotency')));
    });

    test('every class has at least 4 choices in every slot', () {
      for (final cls in CharacterClass.values) {
        for (final slot in EquipmentSlot.values) {
          final resists = _pool(slot, cls).where((t) => t.isElementalResist);
          final choices = _pool(slot, cls).length -
              (resists.isEmpty ? 0 : resists.length - 1);
          expect(choices, greaterThanOrEqualTo(4), reason: '$cls $slot');
        }
      }
    });

    test('Helmets roll Tenacity and Elemental Resist for every class', () {
      for (final cls in CharacterClass.values) {
        expect(
            _pool(EquipmentSlot.head, cls),
            containsAll(const [
              StatModifierType.tenacity,
              StatModifierType.fireResist,
              StatModifierType.iceResist,
              StatModifierType.poisonResist,
            ]));
      }
    });

    test('pickFromPool counts the three resists as one choice', () {
      final pool = _pool(EquipmentSlot.head, CharacterClass.warrior);
      final rng = Random(1);
      var resists = 0;
      const n = 5000;
      for (var i = 0; i < n; i++) {
        if (StatModifierType.pickFromPool(pool, rng).isElementalResist) {
          resists++;
        }
      }
      expect(resists / n, closeTo(1 / 5, 0.03)); // 4 others + resist
    });
  });

  group('values come from the item\'s tier', () {
    test('valueString uses the tier it is given', () {
      const modifier = StatModifier(
          id: 'm',
          location: StatModifierLocation.equipment,
          type: StatModifierType.critChance);
      expect(modifier.valueString(1), '+3% Crit Chance');
      // Percentage curve: 3% × (1 + 0.5) = 4.5%, shown rounded.
      expect(modifier.valueString(3), '+6% Crit Chance');
      const cooldown = StatModifier(
          id: 'c',
          location: StatModifierLocation.equipment,
          type: StatModifierType.cooldown);
      expect(cooldown.valueString(1), '-4% Skill Cooldown');
      const maxHp = StatModifier(
          id: 'h',
          location: StatModifierLocation.equipment,
          type: StatModifierType.health);
      expect(maxHp.valueString(1), '+4% Max HP');
    });

    test('a modifier sums at its item\'s tier', () {
      final stats = PlayerStatModifierStats.fromStatModifiers([
        _item(EquipmentType.ring, tier: 3, mods: [StatModifierType.critDamage])
      ]);
      // 10% × (1 + 2 × 0.5) on the percentage curve.
      expect(stats.additionalCritDamagePercentage, closeTo(0.2, 1e-9));
    });

    test('Fire & Ice Damage % adds to both elements', () {
      final stats = PlayerStatModifierStats.fromStatModifiers([
        _item(EquipmentType.staff, mods: [StatModifierType.elementalDamage])
      ]);
      expect(stats.fireDamageMultiplier, closeTo(0.03, 1e-9));
      expect(stats.iceDamageMultiplier, closeTo(0.03, 1e-9));
    });

    test('the new B10 lines sum into their own totals', () {
      final stats = PlayerStatModifierStats.fromStatModifiers([
        _item(EquipmentType.staff, mods: [StatModifierType.penetration]),
        _item(EquipmentType.helmet, mods: [StatModifierType.tenacity]),
        _item(EquipmentType.amulet, mods: [StatModifierType.eliteBossDamage]),
      ]);
      expect(stats.penetrationPercentage, closeTo(0.05, 1e-9));
      expect(stats.tenacityPercentage, closeTo(0.1, 1e-9));
      expect(stats.eliteBossDamageMultiplier, closeTo(0.05, 1e-9));
    });
  });

  group('passive modifiers', () {
    test('add their own value', () {
      final stats = PlayerStatModifierStats.fromStatModifiers(
        const [],
        passiveModifiers: const [
          PassiveStatModifier(type: StatModifierType.fireDamage, value: 0.125)
        ],
      );
      expect(stats.fireDamageMultiplier, closeTo(0.125, 1e-9));
    });

    test('add to the same stat as gear', () {
      final stats = PlayerStatModifierStats.fromStatModifiers(
        [
          _item(EquipmentType.ring, mods: [StatModifierType.iceDamage])
        ],
        passiveModifiers: const [
          PassiveStatModifier(type: StatModifierType.iceDamage, value: 0.05)
        ],
      );
      expect(stats.iceDamageMultiplier, closeTo(0.1, 1e-9));
    });
  });

  group('weapon types (vault: Equipment Overview, Weapon Types)', () {
    test('high-attack types ×1.2, the others ×0.85', () {
      for (final t in [
        EquipmentType.staff,
        EquipmentType.twoHandedSword,
        EquipmentType.bow
      ]) {
        expect(t.attackFactor, 1.2);
      }
      for (final t in [
        EquipmentType.wandAndFocus,
        EquipmentType.swordAndShield,
        EquipmentType.daggers
      ]) {
        expect(t.attackFactor, 0.85);
      }
      expect(EquipmentType.helmet.attackFactor, 1);
    });

    test('wand & focus gives base cooldown reduction on the percentage curve',
        () {
      expect(EquipmentType.wandAndFocus.baseCooldownReduction(1),
          closeTo(0.05, 1e-9));
      expect(EquipmentType.wandAndFocus.baseCooldownReduction(6),
          closeTo(0.175, 1e-9));
      expect(EquipmentType.staff.baseCooldownReduction(1), 0);
      final stats = PlayerCombatStats(
          playerLevel: 1,
          characterClass: CharacterClass.mage,
          equipments: [_item(EquipmentType.wandAndFocus)]);
      expect(stats.cooldownMultiplier, closeTo(0.95, 1e-9));
    });

    test('daggers give base crit chance on the percentage curve', () {
      expect(EquipmentType.daggers.baseCritChance(1), closeTo(0.05, 1e-9));
      expect(EquipmentType.bow.baseCritChance(1), 0);
      final stats = PlayerStatModifierStats.fromStatModifiers(
          [_item(EquipmentType.daggers, tier: 3)]);
      expect(stats.additionalCritChancePercentage, closeTo(0.1, 1e-9));
    });

    test('sword & shield carries base Armor; other weapons don\'t', () {
      expect(EquipmentType.swordAndShield.hasBaseArmor, isTrue);
      expect(EquipmentType.twoHandedSword.hasBaseArmor, isFalse);
      expect(EquipmentType.helmet.hasBaseArmor, isTrue);
      expect(EquipmentType.ring.hasBaseArmor, isFalse);
    });
  });

  group('item names (vault: Tiers)', () {
    String name(EquipmentType type, CharacterClass cls, int tier) =>
        _item(type, tier: tier).itemName(type, cls);

    test('Mage tracks', () {
      expect(name(EquipmentType.staff, CharacterClass.mage, 1), 'Oak Staff');
      expect(
          name(EquipmentType.staff, CharacterClass.mage, 6), 'Worldroot Staff');
      expect(name(EquipmentType.wandAndFocus, CharacterClass.mage, 1),
          'Quartz Focus');
      expect(name(EquipmentType.wandAndFocus, CharacterClass.mage, 5),
          'Moonstone Focus');
      expect(name(EquipmentType.chestplate, CharacterClass.mage, 4),
          'Aether Robe');
      expect(name(EquipmentType.helmet, CharacterClass.mage, 1),
          'Apprentice Hood');
    });

    test('Warrior and Rogue tracks', () {
      expect(name(EquipmentType.swordAndShield, CharacterClass.warrior, 1),
          'Bronze Sword');
      expect(name(EquipmentType.twoHandedSword, CharacterClass.warrior, 5),
          'Mythril Greatsword');
      expect(name(EquipmentType.chestplate, CharacterClass.warrior, 2),
          'Iron Plate');
      expect(name(EquipmentType.daggers, CharacterClass.rogue, 2),
          'Bog Iron Daggers');
      expect(name(EquipmentType.bow, CharacterClass.rogue, 1), 'Ash Bow');
      expect(name(EquipmentType.chestplate, CharacterClass.rogue, 3),
          'Wolfhide Cloak');
    });

    test('amulets and rings use the gem track for every class (QUES-41)', () {
      const gems = [
        'Topaz',
        'Peridot',
        'Ruby',
        'Sapphire',
        'Diamond',
        'Amethyst'
      ];
      for (final cls in CharacterClass.values) {
        for (var tier = 1; tier <= 6; tier++) {
          expect(name(EquipmentType.amulet, cls, tier),
              '${gems[tier - 1]} Amulet');
          expect(name(EquipmentType.ring, cls, tier), '${gems[tier - 1]} Ring');
        }
      }
      expect(
          name(EquipmentType.ring, CharacterClass.warrior, 9), 'Amethyst Ring');
    });

    test('six tiers; anything past VI keeps the last name', () {
      for (final track in GearNameTrack.values) {
        expect(track.names, hasLength(6));
      }
      expect(GearNameTrack.mageStaff.nameAt(8), 'Worldroot');
    });
  });
}
