import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';

void main() {
  test(
      'every class has 24px art for every slot at every tier (QUES-62, QUES-63)',
      () {
    for (int tier = 1; tier <= 6; tier++) {
      for (final cls in CharacterClass.values) {
        for (final type in EquipmentType.values) {
          if (type.attackFactor != 1 && !_isClassWeapon(cls, type)) continue;
          final item = Equipment(
            id: 'i',
            characterId: 'c',
            rarity: Rarity.common,
            type: type,
            tier: tier,
            attackPower: 0,
            damageType: DamageType.physical,
            armorValue: 0,
            statModifiers: const [],
          );
          final path = item.iconPath(cls);
          final file = File(path);
          expect(file.existsSync(), isTrue, reason: path);
          // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
          final data = ByteData.sublistView(file.readAsBytesSync());
          expect(data.getUint32(16), 24, reason: path);
          expect(data.getUint32(20), 24, reason: path);
        }
      }
    }
  });

  test('only tiers 1-6 have gear art', () {
    final names = Directory('images/equipment')
        .listSync()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.png'));
    for (final name in names) {
      final tier =
          int.parse(RegExp(r'-(\d+)\.png$').firstMatch(name)!.group(1)!);
      expect(tier, inInclusiveRange(1, 6), reason: name);
    }
    expect(names.length, 120);
  });
}

// Each class's two weapon types.
bool _isClassWeapon(CharacterClass cls, EquipmentType type) {
  switch (cls) {
    case CharacterClass.mage:
      return type == EquipmentType.staff || type == EquipmentType.wandAndFocus;
    case CharacterClass.warrior:
      return type == EquipmentType.twoHandedSword ||
          type == EquipmentType.swordAndShield;
    case CharacterClass.rogue:
      return type == EquipmentType.bow || type == EquipmentType.daggers;
  }
}
