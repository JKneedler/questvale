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
}
