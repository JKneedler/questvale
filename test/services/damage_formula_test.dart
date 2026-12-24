import 'package:flutter_test/flutter_test.dart';
import 'dart:math';

import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/damage_formula.dart';

void main() {
  group('armor', () {
    test('K is 40 at Tier I and ×1.5 per tier', () {
      expect(DamageFormula.armorK(1), 40);
      expect(DamageFormula.armorK(2), 60);
      expect(DamageFormula.armorK(3), closeTo(90, 1e-9));
    });

    test('reduction is armor / (armor + K)', () {
      expect(DamageFormula.armorReduction(40, 1), 0.5);
      expect(DamageFormula.armorReduction(20, 1), closeTo(1 / 3, 1e-9));
      expect(DamageFormula.armorReduction(0, 1), 0);
    });

    test('the same armor counts for less in a higher tier', () {
      expect(DamageFormula.armorReduction(40, 2), 0.4);
    });

    test('caps at 75%', () {
      expect(DamageFormula.armorReduction(10000, 1), 0.75);
    });

    test('only reduces Physical damage', () {
      expect(
          DamageFormula.mitigate(10, DamageType.physical,
              armor: 40, resist: 0, zoneTier: 1),
          5);
      expect(
          DamageFormula.mitigate(10, DamageType.fire,
              armor: 40, resist: 0, zoneTier: 1),
          10);
    });
  });

  group('resist', () {
    test('elemental damage is × (1 − resist)', () {
      expect(
          DamageFormula.mitigate(10, DamageType.fire,
              armor: 0, resist: 0.5, zoneTier: 1),
          5);
      expect(
          DamageFormula.mitigate(10, DamageType.ice,
              armor: 0, resist: -0.5, zoneTier: 1),
          15);
    });

    test('players cap at 75%, enemies at 100%, both floor at −100%', () {
      expect(DamageFormula.clampResist(0.9, isPlayer: true), 0.75);
      expect(DamageFormula.clampResist(1.2, isPlayer: false), 1.0);
      expect(DamageFormula.clampResist(-3, isPlayer: true), -1.0);
      expect(DamageFormula.clampResist(-3, isPlayer: false), -1.0);
    });
  });

  group('rounding', () {
    test('a hit rounds to nearest with a minimum of 1 if anything got through',
        () {
      expect(DamageFormula.roundHit(5.5), 6);
      expect(DamageFormula.roundHit(5.4), 5);
      expect(DamageFormula.roundHit(0.2), 1);
      expect(DamageFormula.roundHit(0), 0);
    });

    test('lifesteal and reflection round with no minimum', () {
      expect(DamageFormula.roundNoMinimum(0.4), 0);
      expect(DamageFormula.roundNoMinimum(0.5), 1);
    });
  });

  group('outgoingHit', () {
    int hit({
      double attackPower = 10,
      double multiplier = 1,
      DamageType type = DamageType.physical,
      bool isCrit = false,
      double armor = 0,
      double resist = 0,
      int zoneTier = 1,
      bool frozen = false,
    }) =>
        DamageFormula.outgoingHit(
          attackPower: attackPower,
          damageMultiplier: multiplier,
          damageType: type,
          isCrit: isCrit,
          critMultiplier: 1.5,
          targetArmor: armor,
          targetResist: resist,
          zoneTier: zoneTier,
          targetFrozen: frozen,
        );

    test('attack power × multiplier', () {
      expect(hit(attackPower: 6, multiplier: 1.4), 8); // 8.4
    });

    test('a crit multiplies by the crit multiplier', () {
      expect(hit(attackPower: 10, isCrit: true), 15);
    });

    test('full order: crit, then armor, then Freeze, then rounding', () {
      // 10 × 1.5 = 15, × (1 − 40/80) = 7.5, × 0.75 = 5.625 → 6
      expect(hit(isCrit: true, armor: 40, frozen: true), 6);
    });

    test('immune targets take 0', () {
      expect(hit(type: DamageType.fire, resist: 1.0), 0);
    });

    test('a weakness at most doubles damage', () {
      expect(hit(type: DamageType.fire, resist: -1.0), 20);
    });

    test('a tiny hit still deals 1', () {
      expect(hit(attackPower: 1, multiplier: 0.1), 1);
    });
  });

  group('incomingHit', () {
    IncomingHitResult hit({
      int damage = 10,
      DamageType type = DamageType.physical,
      double armor = 0,
      double resist = 0,
      bool blocked = false,
      double reflection = 0,
    }) =>
        DamageFormula.incomingHit(
          damage: damage,
          damageType: type,
          playerArmor: armor,
          playerResist: resist,
          zoneTier: 1,
          blocked: blocked,
          reflection: reflection,
        );

    test('player armor reduces physical hits', () {
      expect(hit(armor: 40).toShield, 5);
    });

    test('player resist reduces elemental hits', () {
      expect(hit(type: DamageType.fire, resist: 0.75).toShield, 3); // 2.5
    });

    test('a block stops the whole hit and reflects nothing', () {
      final r = hit(blocked: true, reflection: 0.5);
      expect(r.blocked, isTrue);
      expect(r.toShield, 0);
      expect(r.reflected, 0);
    });

    test('reflection is a share of the damage after mitigation and block', () {
      expect(hit(armor: 40, reflection: 0.2).reflected, 1); // 5 × 0.2
      expect(hit(reflection: 0.04).reflected, 0); // 0.4, no minimum
    });
  });

  group('lifestealHeal', () {
    test('heals a share of the HP removed, rounded with no minimum', () {
      expect(
          DamageFormula.lifestealHeal(
              damageDone: 20, lifeSteal: 0.1, currentHealth: 30, maxHealth: 60),
          2);
      expect(
          DamageFormula.lifestealHeal(
              damageDone: 4, lifeSteal: 0.1, currentHealth: 30, maxHealth: 60),
          0);
    });

    test('never heals past max HP or from 0 HP', () {
      expect(
          DamageFormula.lifestealHeal(
              damageDone: 100, lifeSteal: 1, currentHealth: 55, maxHealth: 60),
          5);
      expect(
          DamageFormula.lifestealHeal(
              damageDone: 100, lifeSteal: 1, currentHealth: 0, maxHealth: 60),
          0);
    });
  });

  group('cooldownMultiplier', () {
    test('is 1 − reduction, capped at 50%', () {
      expect(DamageFormula.cooldownMultiplier(0.2), 0.8);
      expect(DamageFormula.cooldownMultiplier(0.9), 0.5);
      expect(DamageFormula.cooldownMultiplier(0), 1);
    });
  });

  group('StatModifierType', () {
    test('AP Efficiency is gone and no slot rolls it', () {
      expect(StatModifierType.values.map((t) => t.name),
          isNot(contains('apEfficiency')));
      // Saved indices the v19 migration relies on.
      expect(StatModifierType.statusEffectChance.index, 8);
      expect(StatModifierType.fireResist.index, 19);
      expect(StatModifierType.motePotency.index, 22);
    });

    test('Helmets can roll Elemental Resist; rings no longer roll block', () {
      final helmet = StatModifierType.availableStatModifierTypes(
          EquipmentSlot.head, CharacterClass.warrior);
      expect(
          helmet,
          containsAll([
            StatModifierType.fireResist,
            StatModifierType.iceResist,
            StatModifierType.poisonResist,
          ]));
      expect(
          StatModifierType.availableStatModifierTypes(
              EquipmentSlot.ring, CharacterClass.mage),
          isNot(contains(StatModifierType.blockChance)));
    });

    test('pickFromPool counts the three resists as one choice', () {
      final pool = StatModifierType.availableStatModifierTypes(
          EquipmentSlot.head, CharacterClass.warrior); // 4 others + 3 resists
      final rng = Random(1);
      var resists = 0;
      const n = 5000;
      for (var i = 0; i < n; i++) {
        if (StatModifierType.pickFromPool(pool, rng).isElementalResist) {
          resists++;
        }
      }
      expect(resists / n, closeTo(1 / 5, 0.03));
    });
  });
}
