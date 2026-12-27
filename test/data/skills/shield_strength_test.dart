import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';

void main() {
  group('Shield Strength % (vault: Mage skill tree, Gear & Motes)', () {
    test('no bonus: a share of max HP', () {
      final stats = PlayerCombatStats(
          playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
      expect(BaseActiveSkill.shieldAmount(0.2, stats),
          (0.2 * stats.maxHealth).round());
    });

    test('Kindling Spirit at Lv5 grows shields by 25%', () {
      final stats = PlayerCombatStats(
        playerLevel: 1,
        characterClass: CharacterClass.mage,
        equipments: [],
        passiveModifiers: const [
          PassiveStatModifier(
              type: StatModifierType.shieldStrength, value: 0.25),
        ],
      );
      expect(BaseActiveSkill.shieldAmount(0.2, stats),
          (0.2 * stats.maxHealth * 1.25).round());
    });
  });
}
