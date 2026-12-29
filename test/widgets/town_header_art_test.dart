import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/world_tab/town/town_visit_sheet.dart';

class _NoPersistence implements ThemePersistence {
  @override
  Future<String?> loadThemeId() async => null;
  @override
  Future<void> saveThemeId(String themeId) async {}
}

void main() {
  test('the header is 48px art at 2pt', () {
    expect(TownHeaderArt.artHeight, 96);
  });

  test('headers not drawn yet are reported missing (QUES-15)', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(
        await TownVisitSheet.assetExists('images/headers/forge.png'), isFalse);
    expect(await TownVisitSheet.assetExists('images/rooms/chest-closed.png'),
        isTrue);
  });

  testWidgets('title box and close button sit over the art', (tester) async {
    await tester.pumpWidget(BlocProvider(
      create: (_) => ThemeCubit(persistence: _NoPersistence()),
      child: const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: TownHeaderArt(
                title: 'Forge',
                asset: 'images/backgrounds/fieldlands-encounter.png'),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('Forge'), findsOneWidget);
    expect(find.byType(QvSheetCloseButton), findsOneWidget);
    expect(tester.getSize(find.byType(TownHeaderArt)).height,
        TownHeaderArt.totalHeight);
  });
}
