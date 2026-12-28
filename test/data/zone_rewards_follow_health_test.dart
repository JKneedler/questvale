import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/services/zone_reward_budget.dart';

// Rewards follow health (vault: Combat Formulas, Enemy Scaling; Equipment/
// Overview, "Gear chance follows health"; B11): every designed enemy's
// exp, gold and gear chance in the shipped data match ZoneRewardBudget.
void main() {
  final zones = GameData.fromJson(
    materialsJson:
        jsonDecode(File('data/materials.json').readAsStringSync()) as List,
    questZonesJson:
        jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
  ).questZones;

  double gear(EnemyData e) => e.drops
      .where((d) => d.kind == DropKind.gear)
      .fold<double>(0, (a, d) => a + d.dropChance);

  test('every enemy pays for its health', () {
    for (var i = 0; i < zones.length; i++) {
      final zone = zones[i];
      for (final enemy in zone.shownEnemies) {
        final why = '${zone.id} ${enemy.id}';
        if (enemy.role == EnemyRole.companion) {
          // The boss pays the room.
          expect(enemy.experience, 0, reason: why);
          expect(enemy.maxGold, 0, reason: why);
          continue;
        }
        expect(enemy.experience,
            closeTo(ZoneRewardBudget.expFor(i + 1, zone, enemy), 0.51),
            reason: why);
        expect((enemy.minGold + enemy.maxGold) / 2,
            closeTo(ZoneRewardBudget.goldFor(i + 1, zone, enemy), 0.51),
            reason: why);
        if (enemy.role == EnemyRole.normal) {
          expect(gear(enemy),
              closeTo(ZoneRewardBudget.gearChanceFor(i + 1, enemy), 0.0005),
              reason: why);
        }
      }
    }
  });

  test('designed enemies drop no materials (B11)', () {
    for (final zone in zones) {
      for (final enemy in zone.enemies) {
        expect(enemy.drops.where((d) => d.kind == DropKind.material), isEmpty,
            reason: '${zone.id} ${enemy.id}');
      }
    }
  });
}
