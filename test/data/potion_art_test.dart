import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/potion.dart';

// Potion and Health Flask art is 24px (22px art plus a 1px outline), drawn
// at 2pt (QUES-68).
void main() {
  test('every potion and flask tier has its own 24px art', () {
    final paths = [
      for (final p in Potion.all) p.artPath,
      for (final f in HealthFlask.tiers) f.artPath,
    ];
    expect(paths.length, 18);
    expect(paths.toSet().length, paths.length);
    for (final path in paths) {
      // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
      final data = ByteData.sublistView(File(path).readAsBytesSync());
      expect(data.getUint32(16), 24, reason: path);
      expect(data.getUint32(20), 24, reason: path);
    }
  });
}
