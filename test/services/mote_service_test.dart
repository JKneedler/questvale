import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/mote_service.dart';

const characterId = 'character-1';

SkillData _skill({
  MoteInteractionType moteInteraction = MoteInteractionType.none,
  MoteElement? moteElement,
  MoteRequirement requires = MoteRequirement.none,
  List<SkillEffectComponent> effects = const [],
}) {
  return SkillData(
    id: 'test-skill',
    characterClass: CharacterClass.mage,
    tier: 1,
    name: 'Test Skill',
    description: '',
    iconPath: '',
    type: SkillType.active,
    buttonColor: SkillButtonColor.pyromancer,
    moteInteraction: moteInteraction,
    moteElement: moteElement,
    declaredMoteRequirement: requires,
    effects: effects,
  );
}

void main() {
  group('applyInteraction — none', () {
    test('touches nothing, regardless of moteElement being set', () {
      const motes = MageMotes(characterId: characterId, fireMotes: 1);
      final result = MoteService.applyInteraction(
          motes, _skill(moteElement: MoteElement.fire),
          cap: 3);
      expect(result.motes, isNull);
      expect(result.motesConsumed, 0);
      expect(result.moteGenerated, isFalse);
    });

    test(
        'is a no-op even if moteInteraction is generate/consume but no element is set',
        () {
      const motes = MageMotes(characterId: characterId);
      final result = MoteService.applyInteraction(
          motes, _skill(moteInteraction: MoteInteractionType.generate),
          cap: 3);
      expect(result.motes, isNull);
    });
  });

  group('applyInteraction — generate', () {
    test('banks 1 mote of the declared element', () {
      const motes = MageMotes(characterId: characterId);
      final result = MoteService.applyInteraction(
          motes,
          _skill(
              moteInteraction: MoteInteractionType.generate,
              moteElement: MoteElement.fire),
          cap: 3);
      expect(result.motes?.fireMotes, 1);
      expect(result.moteGenerated, isTrue);
      expect(result.moteFizzled, isFalse);
    });

    test('fizzles silently at the shared cap', () {
      const motes = MageMotes(characterId: characterId, fireMotes: 3);
      final result = MoteService.applyInteraction(
          motes,
          _skill(
              moteInteraction: MoteInteractionType.generate,
              moteElement: MoteElement.ice),
          cap: 3);
      expect(result.moteGenerated, isFalse);
      expect(result.moteFizzled, isTrue);
      expect(result.motes?.iceMotes, 0);
    });
  });

  group('applyInteraction — consume', () {
    test('reports the consumed count for the skill to scale its effect', () {
      const motes = MageMotes(characterId: characterId, iceMotes: 3);
      final result = MoteService.applyInteraction(
          motes,
          _skill(
              moteInteraction: MoteInteractionType.consume,
              moteElement: MoteElement.ice),
          cap: 3);
      expect(result.motesConsumed, 3);
      expect(result.motes?.iceMotes, 0);
    });

    test('consuming an empty element reports 0 consumed, not an error', () {
      const motes = MageMotes(characterId: characterId);
      final result = MoteService.applyInteraction(
          motes,
          _skill(
              moteInteraction: MoteInteractionType.consume,
              moteElement: MoteElement.fire),
          cap: 3);
      expect(result.motesConsumed, 0);
    });
  });

  group('meetsMoteRequirement', () {
    final emberBurst = _skill(
        moteInteraction: MoteInteractionType.consume,
        moteElement: MoteElement.fire);

    test('a consumer is blocked with no mote of its element banked', () {
      const motes = MageMotes(characterId: characterId, iceMotes: 2);
      expect(MoteService.meetsMoteRequirement(emberBurst, motes), isFalse);
    });

    test('a consumer is allowed with one mote of its element banked', () {
      const motes = MageMotes(characterId: characterId, fireMotes: 1);
      expect(MoteService.meetsMoteRequirement(emberBurst, motes), isTrue);
    });

    test('generators and plain skills are never blocked', () {
      const empty = MageMotes(characterId: characterId);
      expect(
          MoteService.meetsMoteRequirement(
              _skill(
                  moteInteraction: MoteInteractionType.generate,
                  moteElement: MoteElement.fire),
              empty),
          isTrue);
      expect(MoteService.meetsMoteRequirement(_skill(), empty), isTrue);
    });

    test('a caster without a mote bank is not blocked', () {
      expect(MoteService.meetsMoteRequirement(emberBurst, null), isTrue);
    });
  });

  group('hard require-gates (vault: Mage skill tree)', () {
    test('Combust-shaped: ≥2 Fire', () {
      final combust = _skill(
          moteInteraction: MoteInteractionType.consume,
          moteElement: MoteElement.fire,
          requires: const MoteRequirement(fire: 2));
      expect(
          MoteService.meetsMoteRequirement(
              combust, const MageMotes(characterId: characterId, fireMotes: 1)),
          isFalse);
      expect(
          MoteService.meetsMoteRequirement(
              combust, const MageMotes(characterId: characterId, fireMotes: 2)),
          isTrue);
    });

    test('Pyroclasm-shaped: ≥3 Fire', () {
      final pyroclasm = _skill(
          moteInteraction: MoteInteractionType.consume,
          moteElement: MoteElement.fire,
          requires: const MoteRequirement(fire: 3));
      expect(
          MoteService.meetsMoteRequirement(
              pyroclasm,
              const MageMotes(
                  characterId: characterId, fireMotes: 2, iceMotes: 3)),
          isFalse);
    });

    test('Frostfire Spark-shaped: one of each, spends one of each', () {
      final spark =
          _skill(moteInteraction: MoteInteractionType.consumeOneOfEach);
      expect(spark.moteRequirement.fire, 1);
      expect(spark.moteRequirement.ice, 1);
      expect(
          MoteService.meetsMoteRequirement(
              spark, const MageMotes(characterId: characterId, fireMotes: 3)),
          isFalse);
      final result = MoteService.applyInteraction(
          const MageMotes(characterId: characterId, fireMotes: 2, iceMotes: 2),
          spark,
          cap: 4);
      expect(result.fireConsumed, 1);
      expect(result.iceConsumed, 1);
      expect(result.motes?.fireMotes, 1);
      expect(result.motes?.iceMotes, 1);
      expect(result.moteGenerated, isFalse);
    });

    test('Convergence-shaped: ≥2 of each, spends everything', () {
      final convergence = _skill(
          moteInteraction: MoteInteractionType.consumeAllBoth,
          requires: const MoteRequirement(fire: 2, ice: 2));
      expect(
          MoteService.meetsMoteRequirement(
              convergence,
              const MageMotes(
                  characterId: characterId, fireMotes: 4, iceMotes: 1)),
          isFalse);
      final result = MoteService.applyInteraction(
          const MageMotes(characterId: characterId, fireMotes: 3, iceMotes: 2),
          convergence,
          cap: 6);
      expect(result.motesConsumed, 5);
      expect(result.motes?.totalMotes, 0);
    });
  });

  group('hybrid skills', () {
    test('a Fire + Ice skill is hybrid and generates nothing', () {
      final brand = _skill(effects: const [
        SkillEffectComponent(
            kind: SkillEffectKind.damage,
            baseValue: 0.5,
            damageType: SkillDamageType.fire),
        SkillEffectComponent(
            kind: SkillEffectKind.damage,
            baseValue: 0.5,
            damageType: SkillDamageType.ice),
      ]);
      expect(brand.isHybrid, isTrue);
      final result = MoteService.applyInteraction(
          const MageMotes(characterId: characterId), brand,
          cap: 3);
      expect(result.motes, isNull);
    });

    test('skills.json moteRequires parses into the gate', () {
      final data = SkillData.fromJson({
        'id': 'x',
        'class': 2,
        'tier': 3,
        'name': 'Combust',
        'description': '',
        'iconPath': '',
        'buttonColor': 1,
        'type': 0,
        'moteInteraction': 2,
        'moteElement': 0,
        'moteRequires': {'fire': 2},
      });
      expect(data.moteRequirement.fire, 2);
      expect(data.moteRequirement.ice, 0);
    });
  });
}
