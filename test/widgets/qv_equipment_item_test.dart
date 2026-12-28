import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';

class _NoPersistence implements ThemePersistence {
  @override
  Future<String?> loadThemeId() async => null;
  @override
  Future<void> saveThemeId(String themeId) async {}
}

void main() {
  // The gear builder's preview: a dev sheet opens above the game's
  // providers, so there's no PlayerCubit and the class is passed in.
  testWidgets('renders with a given class and no PlayerCubit', (tester) async {
    const item = Equipment(
      id: 'item',
      characterId: 'character',
      rarity: Rarity.legendary,
      type: EquipmentType.staff,
      tier: 2,
      attackPower: 14,
      damageType: DamageType.physical,
      armorValue: 0,
      statModifiers: [],
    );
    await tester.pumpWidget(BlocProvider(
      create: (_) => ThemeCubit(persistence: _NoPersistence()),
      child: const MaterialApp(
        home: Scaffold(
          body: QvEquipmentItem(
              equipment: item,
              showName: true,
              characterClass: CharacterClass.mage),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('Willow Staff'), findsOneWidget);
  });
}
