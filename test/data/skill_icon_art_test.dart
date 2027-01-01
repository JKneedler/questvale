import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // Every class's final skill icons have landed (QUES-64 to QUES-66).
  test('every skill icon is 20px, one file per skill', () {
    final skills = jsonDecode(File('data/skills.json').readAsStringSync())
        as List<dynamic>;
    final paths = skills.map((s) => s['iconPath'] as String).toList();
    expect(paths, isNotEmpty);
    expect(paths.toSet().length, paths.length);
    for (final path in paths) {
      // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
      final data = ByteData.sublistView(File(path).readAsBytesSync());
      expect(data.getUint32(16), 20, reason: path);
      expect(data.getUint32(20), 20, reason: path);
    }
  });
}
