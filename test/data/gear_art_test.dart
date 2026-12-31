import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';

void main() {
  test('every class has 24px Tier I art for every slot (QUES-62)', () {
    for (final cls in CharacterClass.values) {
      for (final type in EquipmentType.values) {
        if (type.attackFactor != 1 && !_isClassWeapon(cls, type)) continue;
        final item = Equipment(
          id: 'i',
          characterId: 'c',
          rarity: Rarity.common,
          type: type,
          tier: 1,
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
