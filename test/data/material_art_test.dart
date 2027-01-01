import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// Material icons are 18px (16px art plus a 1px outline), drawn at 2pt
// (QUES-67). The five legacy drops under images/enemies/drops/ keep their
// placeholders and aren't checked.
void main() {
  test('every material in images/materials is its own 18px icon', () {
    final materials = jsonDecode(File('data/materials.json').readAsStringSync())
        as List<dynamic>;
    final paths = materials
        .map((m) => m['image'] as String)
        .where((p) => p.startsWith('images/materials/'))
        .toList();
    expect(paths.length, 79);
    expect(paths.toSet().length, paths.length);
    for (final path in paths) {
      // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
      final data = ByteData.sublistView(File(path).readAsBytesSync());
      expect(data.getUint32(16), 18, reason: path);
      expect(data.getUint32(20), 18, reason: path);
    }
  });
}
