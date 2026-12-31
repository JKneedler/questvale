import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_resource_resolver.dart';

SkillData _skill() {
  return SkillData(
    id: 'test-skill',
    characterClass: CharacterClass.rogue,
    tier: 1,
    name: 'Test Skill',
    description: '',
    iconPath: '',
    type: SkillType.active,
    buttonColor: SkillButtonColor.pyromancer,
  );
}

void main() {
  group('NoopClassResourceResolver', () {
    // The do-nothing resolver for a class with no resource. Pure/no DB,
    // unlike the Mage, Warrior and Rogue resolvers.
    test('always resolves to NoopClassResourceResult, regardless of skill',
        () async {
      const resolver = NoopClassResourceResolver();
      final result = await resolver.resolve(
          _skill(),
          const Character(
            id: 'character-1',
            name: 'Test',
            characterClass: CharacterClass.rogue,
            level: 1,
            gold: 0,
            currentExp: 0,
            currentHealth: 10,
            actionPoints: 0,
          ));
      expect(result, isA<NoopClassResourceResult>());
    });
  });
}
