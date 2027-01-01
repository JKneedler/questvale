import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// Classes whose final 20px skill icons have landed (QUES-15 batches), by
// the class index in data/skills.json: 0 Warrior (QUES-64), 1 Rogue (QUES-65). Add each class
// as its batch lands.
const Set<int> landedIconClasses = {0, 1};

void main() {
  test('landed skill icons are 20px, one file per skill', () {
    final skills = jsonDecode(File('data/skills.json').readAsStringSync())
        as List<dynamic>;
    for (final cls in landedIconClasses) {
      final paths = skills
          .where((s) => s['class'] == cls)
          .map((s) => s['iconPath'] as String)
          .toList();
      expect(paths.toSet().length, paths.length, reason: 'class $cls');
      for (final path in paths) {
        // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
        final data = ByteData.sublistView(File(path).readAsBytesSync());
        expect(data.getUint32(16), 20, reason: path);
        expect(data.getUint32(20), 20, reason: path);
      }
    }
  });
}
