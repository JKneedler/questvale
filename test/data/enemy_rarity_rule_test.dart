import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Enemy rarity is an authoring rule (vault: Combat Formulas, Enemy
// Scaling): a rarer normal enemy's health, hit size and rewards are its
// zone's base × its rarity's multiplier. Checked on each rarity's average
// within a zone, within ±25%: single enemies vary around it by archetype
// (a frail hard-hitting hawk, a tanky wolf).
const _multiplier = {
  Rarity.common: 1.0,
  Rarity.uncommon: 1.25,
  Rarity.rare: 1.5,
  Rarity.epic: 2.0,
  Rarity.legendary: 2.5,
};

double _average(Iterable<double> values) =>
    values.reduce((a, b) => a + b) / values.length;

double _hit(EnemyData e) => _average(e.attacks.map((a) => a.damage.toDouble()));

void main() {
  final zones = GameData.fromJson(
    materialsJson:
        jsonDecode(File('data/materials.json').readAsStringSync()) as List,
    questZonesJson:
        jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
  ).questZones;

  test('rarer normal enemies follow the rarity multipliers', () {
    final stats = <String, double Function(EnemyData)>{
      'health': (e) => e.health.toDouble(),
      'hit': _hit,
      'exp': (e) => e.experience.toDouble(),
      'gold': (e) => (e.minGold + e.maxGold) / 2,
    };
    for (final zone in zones) {
      final normal = zone.normalEnemies;
      final common = normal.where((e) => e.rarity == Rarity.common).toList();
      if (common.isEmpty) continue;
      for (final rarity in Rarity.values.skip(1)) {
        final rarer = normal.where((e) => e.rarity == rarity).toList();
        if (rarer.isEmpty) continue;
        stats.forEach((name, stat) {
          final ratio = _average(rarer.map(stat)) / _average(common.map(stat));
          expect(ratio, closeTo(_multiplier[rarity]!, _multiplier[rarity]! / 4),
              reason: '${zone.id} ${rarity.name} $name');
        });
      }
    }
  });

  test('every zone has at most one mini-boss and one boss', () {
    for (final zone in zones) {
      expect(zone.enemies.where((e) => e.role == EnemyRole.miniBoss).length,
          lessThanOrEqualTo(1),
          reason: zone.id);
      expect(zone.enemies.where((e) => e.role == EnemyRole.boss).length,
          lessThanOrEqualTo(1),
          reason: zone.id);
    }
  });
}
