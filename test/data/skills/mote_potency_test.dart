import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';

void main() {
  test('with no Mote Potency the mote payoff is unscaled', () {
    final stats = PlayerCombatStats(
        playerLevel: 1, characterClass: CharacterClass.mage, equipments: []);
    expect(BaseActiveSkill.motePotencyMultiplier(stats), 1.0);
  });

  test('the Mote Potency passive raises the mote payoff', () {
    final stats = PlayerCombatStats(
      playerLevel: 1,
      characterClass: CharacterClass.mage,
      equipments: [],
      passiveModifiers: const [
        StatModifier(
          id: 'mage-1-mote_potency:motePotency',
          location: StatModifierLocation.character,
          characterId: 'character-1',
          type: StatModifierType.motePotency,
          tier: 2,
        ),
      ],
    );
    expect(BaseActiveSkill.motePotencyMultiplier(stats),
        closeTo(1 + StatModifierType.motePotency.skillTierValue(2), 1e-9));
  });
}
