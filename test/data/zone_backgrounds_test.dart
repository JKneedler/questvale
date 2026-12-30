import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every zone has a 220x480 background (QUES-55)', () {
    final zones = jsonDecode(File('data/quest_zones.json').readAsStringSync())
        as List<dynamic>;
    expect(zones.length, 12);
    for (final zone in zones) {
      // The name the scene builds (SceneBackground): lowercased, spaces kept.
      final path =
          'images/backgrounds/${(zone['name'] as String).toLowerCase()}-encounter.png';
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: path);
      // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
      final data = ByteData.sublistView(file.readAsBytesSync());
      expect(data.getUint32(16), 220, reason: path);
      expect(data.getUint32(20), 480, reason: path);
    }
  });
}
