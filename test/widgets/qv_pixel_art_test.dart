import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
