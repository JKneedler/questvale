import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/quest_rewards.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';

void main() {
  group('player sprite by weapon type (QUES-15)', () {
    test('each weapon type has its own sprite', () {
      expect(characterSpriteAsset(CharacterClass.mage, EquipmentType.staff),
          'images/characters/mage-staff.png');
      expect(
          characterSpriteAsset(CharacterClass.mage, EquipmentType.wandAndFocus),
          'images/characters/mage-wand-and-focus.png');
      expect(
          characterSpriteAsset(
              CharacterClass.warrior, EquipmentType.twoHandedSword),
          'images/characters/warrior-two-handed-sword.png');
      expect(
          characterSpriteAsset(
              CharacterClass.warrior, EquipmentType.swordAndShield),
          'images/characters/warrior-sword-and-shield.png');
      expect(characterSpriteAsset(CharacterClass.rogue, EquipmentType.bow),
          'images/characters/rogue-bow.png');
      expect(characterSpriteAsset(CharacterClass.rogue, EquipmentType.daggers),
          'images/characters/rogue-daggers.png');
    });

    test('no weapon shows the high-attack type', () {
      expect(characterSpriteAsset(CharacterClass.mage, null),
          'images/characters/mage-staff.png');
      expect(characterSpriteAsset(CharacterClass.warrior, null),
          'images/characters/warrior-two-handed-sword.png');
      expect(characterSpriteAsset(CharacterClass.rogue, null),
          'images/characters/rogue-bow.png');
    });
  });

  group('boss looks by break (QUES-15)', () {
    test('no breaks is just the base sprite', () {
      expect(
          enemySpriteAssets('Burrow-Vole'), ['images/enemies/burrow-vole.png']);
    });

    test('each later look falls back to the one before', () {
      expect(enemySpriteAssets('the-heart', breaks: 2), [
        'images/enemies/the-heart-break2.png',
        'images/enemies/the-heart-break1.png',
        'images/enemies/the-heart.png',
      ]);
    });
  });

  group('chest opening (QUES-15)', () {
    test('closed: no lift, steady glow, closed sprite', () {
      const o = ChestOpening(0);
      expect(o.lift, 0);
      expect(o.swapped, isFalse);
      expect(o.glow, 0.7);
    });

    test('the lid lifts in whole pixels up to the swap', () {
      final lifts = [
        for (double t = 0.05; t < ChestOpening.swapAt; t += 0.05)
          ChestOpening(t).lift
      ];
      expect(lifts.every((l) => l >= 0 && l <= ChestOpening.maxLift), isTrue);
      expect(lifts.last, ChestOpening.maxLift);
      for (int i = 1; i < lifts.length; i++) {
        expect(lifts[i], greaterThanOrEqualTo(lifts[i - 1]));
      }
    });

    test('then it swaps to the open sprite and the glow flares', () {
      const o = ChestOpening(1);
      expect(o.swapped, isTrue);
      expect(o.lift, 0);
      expect(o.glow, 1);
    });
  });

  testWidgets('a sprite not drawn yet falls back to the next asset',
      (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SceneSprite(
          asset: 'images/characters/not-drawn-yet.png',
          fallbacks: [placeholderCharacterAsset],
          size: SpriteSize.medium,
        ),
      ),
    ));
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (tester.widgetList<RawImage>(find.byType(RawImage)).isNotEmpty) {
        break;
      }
    }
    final images = tester.widgetList<RawImage>(find.byType(RawImage));
    expect(images.length, 1);
    expect(images.first.image, isNotNull);
  });
}
