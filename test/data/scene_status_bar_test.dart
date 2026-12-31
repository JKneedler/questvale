import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';

List<dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as List<dynamic>;

// QUES-51: quest screens pick light or dark status-bar icons from the
// zone's "darkScene" flag.
void main() {
  final gameData = GameData.fromJson(
    materialsJson: _json('data/materials.json'),
    questZonesJson: _json('data/quest_zones.json'),
  );
  Map<String, dynamic> zoneJson({bool? darkScene}) => {
        'id': 'test-zone',
        'name': 'Test Zone',
        'requiredLevel': 1,
        'maxLevel': 10,
        'minFloors': 1,
        'maxFloors': 1,
        'minEncountersPerFloor': 1,
        'maxEncountersPerFloor': 1,
        'completionMinGold': 0,
        'completionMaxGold': 0,
        'completionExp': 0,
        'enemies': const [],
        if (darkScene != null) 'darkScene': darkScene,
      };

  group('choosing the status-bar style from zone data', () {
    test('a zone flagged darkScene gets light icons', () {
      final zone = gameData.questZoneFromJson(zoneJson(darkScene: true));
      expect(zone.darkScene, isTrue);
      expect(sceneOverlayStyle(zone), SystemUiOverlayStyle.light);
    });

    test('without the flag, icons stay dark', () {
      final zone = gameData.questZoneFromJson(zoneJson());
      expect(zone.darkScene, isFalse);
      expect(sceneOverlayStyle(zone), SystemUiOverlayStyle.dark);
      final unflagged = gameData.questZoneFromJson(zoneJson(darkScene: false));
      expect(sceneOverlayStyle(unflagged), SystemUiOverlayStyle.dark);
    });

    test('copyWith keeps the flag', () {
      final zone = gameData.questZoneFromJson(zoneJson(darkScene: true));
      expect(zone.copyWith(name: 'Renamed').darkScene, isTrue);
    });
  });

  test('the dark zones are flagged, the rest are not', () {
    final dark = {
      for (final zone in gameData.questZones)
        if (zone.darkScene) zone.name,
    };
    expect(dark, {
      'Verdant Hollow',
      'Ember Caverns',
      'Obsidian Depths',
      'Tomb of Whispers',
      'Eclipsed Citadel',
      'Heart of the Abyss',
    });
    final fieldlands =
        gameData.questZones.firstWhere((z) => z.name == 'Fieldlands');
    expect(sceneOverlayStyle(fieldlands), SystemUiOverlayStyle.dark);
  });

  test('dev zones follow the same rule: unflagged, dark icons', () {
    for (final json in _json('data/dev_zones.json')) {
      final zone = gameData.questZoneFromJson(json as Map<String, dynamic>);
      expect(sceneOverlayStyle(zone), SystemUiOverlayStyle.dark,
          reason: zone.name);
    }
  });

  // What iOS reads: the style annotated at the status bar's spot. HomePage
  // sets the theme's style around every tab; the quest scene overrides it
  // while it shows, and leaving hands it back.
  group('on screen', () {
    final ember =
        gameData.questZones.firstWhere((z) => z.name == 'Ember Caverns');
    final fieldlands =
        gameData.questZones.firstWhere((z) => z.name == 'Fieldlands');

    SystemUiOverlayStyle? styleAtStatusBar(WidgetTester tester) =>
        tester.layers.first.find<SystemUiOverlayStyle>(const Offset(20, 10));

    Future<NavigatorState> pumpApp(
        WidgetTester tester, SystemUiOverlayStyle appStyle) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        home: AnnotatedRegion<SystemUiOverlayStyle>(
          value: appStyle,
          child: Navigator(
            key: navigator,
            onGenerateRoute: (_) =>
                MaterialPageRoute(builder: (_) => const SizedBox.expand()),
          ),
        ),
      ));
      return navigator.currentState!;
    }

    Future<void> enterQuest(
        WidgetTester tester, NavigatorState nav, QuestZone zone) async {
      nav.push(MaterialPageRoute(
        builder: (_) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: sceneOverlayStyle(zone),
          child: const SizedBox.expand(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a dark zone shows light icons, even on a light theme',
        (tester) async {
      final nav = await pumpApp(tester, SystemUiOverlayStyle.dark);
      await enterQuest(tester, nav, ember);
      expect(styleAtStatusBar(tester), SystemUiOverlayStyle.light);
      nav.pop();
      await tester.pumpAndSettle();
      expect(styleAtStatusBar(tester), SystemUiOverlayStyle.dark);
    });

    testWidgets('a light zone shows dark icons, even on a dark theme',
        (tester) async {
      final nav = await pumpApp(tester, SystemUiOverlayStyle.light);
      await enterQuest(tester, nav, fieldlands);
      expect(styleAtStatusBar(tester), SystemUiOverlayStyle.dark);
      nav.pop();
      await tester.pumpAndSettle();
      expect(styleAtStatusBar(tester), SystemUiOverlayStyle.light);
    });
  });
}
