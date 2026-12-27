import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';

Equipment _weapon({
  required DamageType damageType,
  EquipmentType type = EquipmentType.wandAndFocus,
  List<StatModifier> statModifiers = const [],
}) {
  return Equipment(
    id: 'weapon-1',
    characterId: 'character-1',
    rarity: Rarity.common,
    type: type,
    tier: 1,
    attackPower: 0,
    damageType: damageType,
    armorValue: 0,
    statModifiers: statModifiers,
  );
}

Equipment _attackPowerGear({double tierValue = 4}) {
  // attackPower's equipmentTierValue is flat (tier * 4), so tier 1 gives a
  // clean +4 baseAttackPower to build the expected numbers off of below.
  return Equipment(
    id: 'weapon-1',
    characterId: 'character-1',
    rarity: Rarity.common,
    type: EquipmentType.wandAndFocus,
    tier: 1,
    attackPower: 0,
    damageType: DamageType.fire,
    armorValue: 0,
    statModifiers: const [
      StatModifier(
        id: 'mod-1',
        location: StatModifierLocation.equipment,
        equipmentId: 'weapon-1',
        type: StatModifierType.attackPower,
      ),
    ],
  );
}

Equipment _gear(EquipmentType type,
    {int attackPower = 0,
    int armorValue = 0,
    List<StatModifierType> mods = const []}) {
  return Equipment(
    id: 'gear-${type.name}',
    characterId: 'character-1',
    rarity: Rarity.common,
    type: type,
    tier: 1,
    attackPower: attackPower,
    damageType: DamageType.physical,
    armorValue: armorValue,
    statModifiers: [
      for (final m in mods)
        StatModifier(
          id: 'mod-${m.name}',
          location: StatModifierLocation.equipment,
          type: m,
        ),
    ],
  );
}

void main() {
  group('gear base stats and new modifiers', () {
    PlayerCombatStats stats(List<Equipment> gear) => PlayerCombatStats(
        playerLevel: 1, characterClass: CharacterClass.mage, equipments: gear);

    test('base Attack and Armor on gear count toward combat stats', () {
      final s = stats([
        _gear(EquipmentType.staff, attackPower: 6),
        _gear(EquipmentType.helmet, armorValue: 5),
        _gear(EquipmentType.chestplate, armorValue: 7),
      ]);
      expect(s.physicalAttackPower, 6);
      expect(s.armor, 12);
    });

    test('Elemental Resist gives 10% at Tier I, capped at 75% for players', () {
      expect(
          stats([
            _gear(EquipmentType.helmet, mods: [StatModifierType.fireResist])
          ]).resistFor(DamageType.fire),
          closeTo(0.10, 1e-9));
      final stacked = stats([
        for (var i = 0; i < 9; i++)
          _gear(EquipmentType.helmet, mods: [StatModifierType.iceResist])
      ]);
      expect(stacked.resistFor(DamageType.ice), 0.75);
      expect(stacked.resistFor(DamageType.physical), 0);
    });

    test('crit is 5% at ×1.5 with no gear', () {
      final s = stats(const []);
      expect(s.critChance, 0.05);
      expect(s.critDamage, 1.5);
    });

    test('cooldown reduction is capped at 50%', () {
      final s = stats([
        for (var i = 0; i < 20; i++)
          _gear(EquipmentType.boots, mods: [StatModifierType.cooldown])
      ]);
      expect(s.cooldownMultiplier, 0.5);
    });
  });

  group('weaponDamageType', () {
    test('picks up the equipped weapon\'s DamageType', () {
      final stats = PlayerCombatStats(
          playerLevel: 1,
          characterClass: CharacterClass.mage,
          equipments: [_weapon(damageType: DamageType.ice)]);
      expect(stats.weaponDamageType, DamageType.ice);
    });

    test('defaults to physical when nothing is equipped in the weapon slot',
        () {
      final stats = PlayerCombatStats(
          playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
      expect(stats.weaponDamageType, DamageType.physical);
    });

    test('ignores non-weapon equipment when looking for the weapon slot', () {
      final helmet = Equipment(
        id: 'helmet-1',
        characterId: 'character-1',
        rarity: Rarity.common,
        type: EquipmentType.helmet,
        tier: 1,
        attackPower: 0,
        damageType: DamageType.poison,
        armorValue: 4,
        statModifiers: const [],
      );
      final stats = PlayerCombatStats(
          playerLevel: 1,
          characterClass: CharacterClass.mage,
          equipments: [helmet]);
      expect(stats.weaponDamageType, DamageType.physical);
    });
  });

  group('attackPowerFor', () {
    test('physical/fire/ice/poison each read their own matching getter', () {
      final stats = PlayerCombatStats(
          playerLevel: 1,
          characterClass: CharacterClass.mage,
          equipments: [_attackPowerGear()]);
      expect(stats.attackPowerFor(SkillDamageType.physical),
          stats.physicalAttackPower);
      expect(stats.attackPowerFor(SkillDamageType.fire), stats.fireAttackPower);
      expect(stats.attackPowerFor(SkillDamageType.ice), stats.iceAttackPower);
      expect(stats.attackPowerFor(SkillDamageType.poison),
          stats.poisonAttackPower);
    });

    test('weaponType defers to the equipped weapon\'s own DamageType', () {
      final stats = PlayerCombatStats(
          playerLevel: 1,
          characterClass: CharacterClass.mage,
          equipments: [
            _weapon(damageType: DamageType.ice, statModifiers: [
              const StatModifier(
                id: 'mod-1',
                location: StatModifierLocation.equipment,
                equipmentId: 'weapon-1',
                type: StatModifierType.attackPower,
              ),
              // Also roll an iceDamage multiplier so iceAttackPower actually
              // diverges numerically from physicalAttackPower below — without
              // this, both read the same baseAttackPower with a 0 multiplier
              // and the two getters coincidentally match by value even if
              // weaponType resolved to the wrong one.
              const StatModifier(
                id: 'mod-2',
                location: StatModifierLocation.equipment,
                equipmentId: 'weapon-1',
                type: StatModifierType.iceDamage,
              ),
            ])
          ]);
      expect(stats.attackPowerFor(SkillDamageType.weaponType),
          stats.iceAttackPower);
      expect(stats.attackPowerFor(SkillDamageType.weaponType),
          isNot(stats.physicalAttackPower));
    });

    test('weaponType falls back to physical for an ungeared character', () {
      final stats = PlayerCombatStats(
          playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
      expect(stats.attackPowerFor(SkillDamageType.weaponType), 0);
      expect(stats.attackPowerFor(SkillDamageType.weaponType),
          stats.physicalAttackPower);
    });
  });

  group('maxHealth', () {
    test('class base + level term, raised by gear\'s Max HP %', () {
      final equipment = Equipment(
        id: 'chest-1',
        characterId: 'character-1',
        rarity: Rarity.common,
        type: EquipmentType.chestplate,
        tier: 2,
        attackPower: 0,
        damageType: DamageType.physical,
        armorValue: 0,
        statModifiers: const [
          StatModifier(
            id: 'mod-1',
            location: StatModifierLocation.equipment,
            equipmentId: 'chest-1',
            type: StatModifierType.health,
          ),
        ],
      );
      final stats = PlayerCombatStats(
          playerLevel: 10,
          characterClass: CharacterClass.mage,
          equipments: [equipment]);
      // (baseMaxHealth(mage)=60 + 3*(10-1)) × (1 + Max HP % tier-2 (8%))
      // = 93.96 → 94.
      expect(stats.maxHealth, 94);
    });

    test('differs by class at the same level with no gear', () {
      final warrior = PlayerCombatStats(
          playerLevel: 1,
          characterClass: CharacterClass.warrior,
          equipments: []);
      final mage = PlayerCombatStats(
          playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
      expect(warrior.maxHealth, isNot(mage.maxHealth));
    });

    test('matches the vault\'s per-class values with no gear', () {
      const expected = {
        CharacterClass.warrior: {1: 100, 20: 195, 60: 395, 120: 695},
        CharacterClass.rogue: {1: 80, 20: 156, 60: 316, 120: 556},
        CharacterClass.mage: {1: 60, 20: 117, 60: 237, 120: 417},
      };
      expected.forEach((characterClass, byLevel) {
        byLevel.forEach((level, health) {
          final stats = PlayerCombatStats(
              playerLevel: level,
              characterClass: characterClass,
              equipments: const []);
          expect(stats.maxHealth, health,
              reason: '${characterClass.name} level $level');
        });
      });
    });
  });
}
