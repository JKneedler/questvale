import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';

void main() {
  group('size classes (QUES-50)', () {
    test('boxes are 2pt per canvas pixel', () {
      expect(SpriteSize.small.points, 72);
      expect(SpriteSize.medium.points, 96);
      expect(SpriteSize.large.points, 144);
      expect(SpriteSize.boss.points, 192);
    });

    test('an enemy\'s class comes from its role', () {
      expect(SpriteSize.forRole(EnemyRole.boss), SpriteSize.boss);
      expect(SpriteSize.forRole(EnemyRole.miniBoss), SpriteSize.large);
      expect(SpriteSize.forRole(EnemyRole.normal), SpriteSize.medium);
      expect(SpriteSize.forRole(EnemyRole.elite), SpriteSize.medium);
      expect(SpriteSize.forRole(EnemyRole.companion), SpriteSize.medium);
    });
  });

  group('SpriteFit', () {
    test('art that fits its canvas is drawn at exactly 2pt, unsmoothed', () {
      final fit = SpriteFit.of(48, 48, SpriteSize.medium);
      expect(fit.size, const Size(96, 96));
      expect(fit.filterQuality, FilterQuality.none);
      final small = SpriteFit.of(22, 19, SpriteSize.medium);
      expect(small.size, const Size(44, 38));
      expect(small.filterQuality, FilterQuality.none);
    });

    test('oversized placeholders shrink into the box', () {
      final fit = SpriteFit.of(1024, 1024, SpriteSize.boss);
      expect(fit.size, const Size(192, 192));
      expect(fit.filterQuality, FilterQuality.medium);
      final wide = SpriteFit.of(64, 32, SpriteSize.medium);
      expect(wide.size, const Size(96, 48));
    });
  });

  group('backgroundFit', () {
    test('220px-wide art is 2pt per pixel, cropped at the sides', () {
      final fit = backgroundFit(220, 480, const Size(402, 600));
      expect(fit.size, const Size(440, 960));
      expect(fit.filterQuality, FilterQuality.none);
    });

    test('a placeholder of another size still covers the scene', () {
      final fit = backgroundFit(1024, 1536, const Size(402, 700));
      expect(fit.size.width, greaterThanOrEqualTo(402));
      expect(fit.size.height, greaterThanOrEqualTo(700));
      expect(fit.filterQuality, FilterQuality.medium);
    });
  });

  group('SceneGeometry', () {
    test('the player and the middle slot share one ground line', () {
      const g = SceneGeometry(Size(402, 600), 3);
      expect(g.groundY, 450);
      expect(g.playerBox.bottom, g.groundY);
      expect(g.middleBox(SpriteSize.small).bottom, g.groundY);
      expect(g.middleBox(SpriteSize.boss).bottom, g.groundY);
      expect(g.middleBox(SpriteSize.boss).left,
          g.middleBox(SpriteSize.medium).left);
    });

    test('boxes snap to whole device pixels', () {
      const g = SceneGeometry(Size(375, 500), 3);
      final box = g.playerBox;
      expect((box.left * 3) % 1, 0);
      expect((box.top * 3) % 1, 0);
    });
  });

  group('assignSlots (battlefield layout)', () {
    const a = SlotEnemy('a');
    const b = SlotEnemy('b');
    const c = SlotEnemy('c');
    const boss = SlotEnemy('boss', isBoss: true);

    test('fills the middle first, then upper, then lower', () {
      expect(assignSlots([a], {}), {'a': BattleSlot.middle});
      expect(assignSlots([a, b], {}),
          {'a': BattleSlot.middle, 'b': BattleSlot.upper});
      expect(assignSlots([a, b, c], {}), {
        'a': BattleSlot.middle,
        'b': BattleSlot.upper,
        'c': BattleSlot.lower,
      });
    });

    test('a lone boss takes the middle', () {
      expect(assignSlots([boss], {}), {'boss': BattleSlot.middle});
    });

    test('a boss with company stands at the back, its company guarding', () {
      expect(assignSlots([a, boss, b], {}), {
        'boss': BattleSlot.bossBack,
        'a': BattleSlot.guardUpper,
        'b': BattleSlot.guardLower,
      });
      expect(assignSlots([boss, a], {}),
          {'boss': BattleSlot.bossBack, 'a': BattleSlot.guardUpper});
    });

    test('a boss steps up once its company falls', () {
      final before = assignSlots([a, boss, b], {});
      expect(assignSlots([boss], before), {'boss': BattleSlot.middle});
    });

    test('a summon joins a boss alone: the boss steps back', () {
      final before = assignSlots([boss], {});
      expect(assignSlots([boss, a], before),
          {'boss': BattleSlot.bossBack, 'a': BattleSlot.guardUpper});
    });

    test('survivors keep their place; the middle re-fills when it falls', () {
      final three = assignSlots([a, b, c], {});
      // The middle falls: the first in line steps up, the other stays.
      expect(assignSlots([b, c], three),
          {'b': BattleSlot.middle, 'c': BattleSlot.lower});
      // A back enemy falls: nobody moves.
      expect(assignSlots([a, c], three),
          {'a': BattleSlot.middle, 'c': BattleSlot.lower});
      // A summon takes the free slot.
      expect(
          assignSlots(
              [a, c, b], {'a': BattleSlot.middle, 'c': BattleSlot.lower}),
          {
            'a': BattleSlot.middle,
            'c': BattleSlot.lower,
            'b': BattleSlot.upper
          });
    });

    test('guards keep their side as the boss comes and goes', () {
      final guarded = assignSlots([a, boss, b], {});
      // The lower guard falls and is summoned back as a new enemy.
      final next = assignSlots([
        a,
        boss,
        c
      ], {
        'a': guarded['a']!,
        'boss': guarded['boss']!,
      });
      expect(next['a'], BattleSlot.guardUpper);
      expect(next['c'], BattleSlot.guardLower);
    });
  });

  group('slot boxes', () {
    const g = SceneGeometry(Size(402, 600), 3);

    test('every box stays inside the scene\'s width', () {
      for (final slot in BattleSlot.values) {
        for (final size in SpriteSize.values) {
          final box = g.slotBox(slot, size);
          expect(box.left, greaterThanOrEqualTo(0), reason: '$slot $size');
          expect(box.right, lessThanOrEqualTo(402), reason: '$slot $size');
        }
      }
    });

    test('the stagger: middle on the ground line, back pair behind it', () {
      final middle = g.slotBox(BattleSlot.middle, SpriteSize.medium);
      final upper = g.slotBox(BattleSlot.upper, SpriteSize.medium);
      final lower = g.slotBox(BattleSlot.lower, SpriteSize.medium);
      expect(middle.bottom, g.groundY);
      expect(upper.bottom, lessThan(middle.bottom));
      expect(lower.bottom, greaterThan(middle.bottom));
      expect(upper.left, greaterThan(middle.left));
      expect(lower.left, greaterThan(middle.left));
    });

    test('a boss at the back is behind its guards, centred between them', () {
      final upper = g.slotBox(BattleSlot.guardUpper, SpriteSize.medium);
      final lower = g.slotBox(BattleSlot.guardLower, SpriteSize.medium);
      final boss = g.slotBox(BattleSlot.bossBack, SpriteSize.boss);
      expect(boss.center.dx, greaterThan(upper.center.dx));
      expect(
          boss.center.dy, closeTo((upper.center.dy + lower.center.dy) / 2, 1));
    });
  });
}
