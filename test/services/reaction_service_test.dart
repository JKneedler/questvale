import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/reaction_service.dart';
import 'package:questvale/services/status_effect_service.dart';

Character _mage({List<String> skills = const []}) => Character(
      id: 'c',
      name: 'Test',
      characterClass: CharacterClass.mage,
      level: 20,
      gold: 0,
      currentExp: 0,
      currentHealth: 10,
      actionPoints: 0,
      skills: [
        for (final id in skills)
          CharacterSkill(id: id, characterId: 'c', skillId: id, level: 1),
      ],
    );

StatusEffectType? _spend(DamageType hit,
        {bool burn = false, bool slow = false, bool freeze = false}) =>
    ReactionRules.statusToSpend(hit,
        burnCharged: burn, slowCharged: slow, freezeCharged: freeze);

Enemy _enemy(String id, int hp) => Enemy(
    id: id,
    enemyDataId: 'rat',
    encounterId: 'e',
    currentHealth: hp,
    position: 0);

void main() {
  group('Thermal Shock is opt-in', () {
    test('off without the passive, on with it', () {
      expect(ReactionRules.enabledFor(_mage()), isFalse);
      expect(
          ReactionRules.enabledFor(
              _mage(skills: [ReactionRules.thermalShockSkillId])),
          isTrue);
    });
  });

  group('what reacts (vault: Element Reactions)', () {
    test('Ice on a charged Burn spends it and banks Fire', () {
      expect(_spend(DamageType.ice, burn: true), StatusEffectType.burn);
      expect(ReactionRules.bankedElement(DamageType.ice), MoteElement.fire);
    });

    test('Fire on a charged Slow or Freeze spends it and banks Ice', () {
      expect(_spend(DamageType.fire, slow: true), StatusEffectType.slow);
      expect(_spend(DamageType.fire, freeze: true), StatusEffectType.freeze);
      // One reaction per hit: Slow first when both are charged.
      expect(_spend(DamageType.fire, slow: true, freeze: true),
          StatusEffectType.slow);
      expect(ReactionRules.bankedElement(DamageType.fire), MoteElement.ice);
    });

    test('a spent status does not react; same-element hits never do', () {
      expect(_spend(DamageType.ice), isNull);
      expect(_spend(DamageType.fire, burn: true), isNull);
      expect(_spend(DamageType.ice, slow: true, freeze: true), isNull);
      expect(_spend(DamageType.physical, burn: true, slow: true), isNull);
    });
  });

  group('feedback', () {
    test('summary line counts motes per element', () {
      const reactions = [
        ReactionEvent(
            enemyId: 'a',
            spentStatus: StatusEffectType.burn,
            bankedElement: MoteElement.fire),
        ReactionEvent(
            enemyId: 'b',
            spentStatus: StatusEffectType.burn,
            bankedElement: MoteElement.fire),
        ReactionEvent(
            enemyId: 'b',
            spentStatus: StatusEffectType.slow,
            bankedElement: MoteElement.ice),
      ];
      expect(
          reactionSummary(reactions), 'Thermal Shock! +2 Fire, +1 Ice motes');
      expect(
          reactionSummary(const [
            ReactionEvent(
                enemyId: 'a',
                spentStatus: StatusEffectType.burn,
                bankedElement: MoteElement.fire,
                fizzled: true)
          ]),
          'Thermal Shock! Bank full');
      expect(reactions.first.logLine, 'Thermal Shock: +1 Fire mote');
    });
  });

  group('Freeze, Shatter and targeting helpers', () {
    test('how long a Freeze has held counts from its first application', () {
      final first = DateTime(2026, 12, 27, 1);
      final freeze = StatusEffectInstance(
          ownerId: 'e',
          effectType: StatusEffectType.freeze,
          stacks: 1,
          magnitude: first.millisecondsSinceEpoch.toDouble());
      expect(
          StatusEffectService.frozenDuration(
              freeze, first.add(const Duration(hours: 5))),
          const Duration(hours: 5));
    });

    test('pickOtherLiving skips the excluded and the dead', () {
      final enemies = [_enemy('a', 10), _enemy('b', 0), _enemy('c', 4)];
      for (var seed = 0; seed < 20; seed++) {
        expect(CombatService.pickOtherLiving(enemies, {'a'}, Random(seed))?.id,
            'c');
      }
      expect(CombatService.pickOtherLiving(enemies, {'a', 'c'}, Random(1)),
          isNull);
    });

    test('overkill is the damage past the HP left, only on a kill', () {
      expect(
          CombatService.overkillOf(
              30, DamageResult(damageDone: 5, didKill: true)),
          25);
      expect(
          CombatService.overkillOf(
              30, DamageResult(damageDone: 30, didKill: false)),
          0);
    });
  });
}
