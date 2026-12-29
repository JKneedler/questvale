import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/widgets/qv_pixel_art.dart';

void main() {
  group('pixelArtFit (QUES-15)', () {
    test('a 20px skill icon is drawn at exactly 2pt in the 62pt button', () {
      final fit = pixelArtFit(20, 20, 46, 44);
      expect(fit.size, const Size(40, 40));
      expect(fit.filterQuality, FilterQuality.none);
    });

    test('an 18px material is 36pt', () {
      final fit = pixelArtFit(18, 18, 36, 36);
      expect(fit.size, const Size(36, 36));
      expect(fit.filterQuality, FilterQuality.none);
    });

    test('small art is never stretched up to fill', () {
      expect(pixelArtFit(16, 16, 36, 36).size, const Size(32, 32));
    });

    test('art too big for its box shrinks to fit, smoothed', () {
      final fit = pixelArtFit(512, 512, 36, 36);
      expect(fit.size, const Size(36, 36));
      expect(fit.filterQuality, FilterQuality.medium);
    });
  });

  test('every skill icon file exists, one per Mage skill', () {
    final skills = jsonDecode(File('data/skills.json').readAsStringSync())
        as List<dynamic>;
    final mage = <String>{};
    for (final s in skills) {
      final path = s['iconPath'] as String;
      expect(File(path).existsSync(), isTrue, reason: path);
      if (s['class'] == 2) mage.add(path);
    }
    expect(mage.length, 36);
    expect(mage.every((p) => p.startsWith('images/skills/mage_')), isTrue);
  });

  test('potion and Flask art paths (QUES-15)', () {
    expect(HealthFlask.ofTier(3).artPath, 'images/potions/health-flask-3.png');
    expect(Potion.all.map((p) => p.artPath).toSet().length, 12);
    expect(Potion.all.first.artPath, 'images/potions/fieldgrass-tonic.png');
    for (final tier in HealthFlask.tiers) {
      expect(tier.artPath, startsWith('images/potions/health-flask-'));
    }
  });

  testWidgets('art not drawn yet shows its fallback at the fallback\'s size',
      (tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: QvPixelArt.item('images/potions/not-drawn-yet.png',
            orElse: (_) =>
                const SizedBox(key: Key('fallback'), width: 36, height: 36)),
      ),
    ));
    for (int i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.byKey(const Key('fallback')), findsOneWidget);
    expect(tester.getSize(find.byType(QvPixelArt)), const Size(36, 36));
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('drawn art shows at 2pt in a 48pt box', (tester) async {
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: QvPixelArt.item('images/rooms/chest-closed.png',
            orElse: (_) => const SizedBox(key: Key('fallback'))),
      ),
    ));
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
    }
    expect(find.byKey(const Key('fallback')), findsNothing);
    expect(tester.getSize(find.byType(QvPixelArt)), const Size(48, 48));
    // The 16px placeholder chest at exactly 2pt.
    expect(tester.getSize(find.byType(RawImage)), const Size(32, 32));
  });
}
