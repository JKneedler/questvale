import 'dart:io';
import 'dart:typed_data';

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

  group('chest opening (QUES-54)', () {
    test('closed shows the closed frame and a steady glow', () {
      const o = ChestOpening(0);
      expect(o.frame, 0);
      expect(o.open, isFalse);
      expect(o.glow, 0.7);
    });

    test('the frames play in order', () {
      final frames = [
        for (double t = 0; t <= 1.0001; t += 0.05) ChestOpening(t).frame
      ];
      expect(frames.toSet(), {0, 1, 2, 3});
      for (int i = 1; i < frames.length; i++) {
        expect(frames[i], greaterThanOrEqualTo(frames[i - 1]));
      }
    });

    test('it ends open, with the glow flared', () {
      const o = ChestOpening(1);
      expect(o.frame, 3);
      expect(o.open, isTrue);
      expect(o.glow, 1);
    });

    test('every frame is a 40px canvas, drawn at 80pt', () {
      expect(SpriteSize.chest.points, 80);
      expect(ChestOpening.frames.length, 4);
    });
  });

  testWidgets('a sprite not drawn yet falls back to the next asset',
      (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SceneSprite(
          asset: 'images/characters/not-drawn-yet.png',
          fallbacks: ['images/characters/mage-staff.png'],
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

  test('delivered D1 art fits its canvas (QUES-54)', () {
    final sizes = <String, int>{
      for (final c in [
        'mage-staff',
        'mage-wand-and-focus',
        'warrior-two-handed-sword',
        'warrior-sword-and-shield',
        'rogue-bow',
        'rogue-daggers'
      ])
        'images/characters/$c.png': 48,
      for (final f in ChestOpening.frames) f: 40,
      'images/rooms/shrine.png': 48,
      'images/rooms/campfire.png': 48,
      'images/rooms/merchant.png': 48,
      'images/enemies/dummy.png': 48,
      'images/enemies/boss-dummy.png': 96,
    };
    sizes.forEach((path, canvas) {
      final bytes = File(path).readAsBytesSync();
      // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
      final data = ByteData.sublistView(bytes);
      expect(data.getUint32(16), canvas, reason: path);
      expect(data.getUint32(20), canvas, reason: path);
    });
  });
}
