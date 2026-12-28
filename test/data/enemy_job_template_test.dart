import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/zone_reward_budget.dart';

// Every normal enemy is authored in Fieldlands terms as its job's template
// × its rarity, then × the zone step (vault: Combat Formulas, Enemy
// Scaling, "Job templates"; B11). Zone data stores the real numbers and an
// authoring-only "job"; this checks health against the rule within ±25%,
// the slack the zone notes use for archetypes.
const _commonHealth = 13.0;

const _jobHealth = {
  'fodder': 0.6,
  'bruiser': 1.5,
  'lesson': 1.0,
  'skirmisher': 0.8,
  'support': 0.9,
  'caster': 0.8,
  'glassCannon': 0.6,
};

const _rarity = {
  Rarity.common: 1.0,
  Rarity.uncommon: 1.25,
  Rarity.rare: 1.5,
  Rarity.epic: 2.0,
  Rarity.legendary: 2.5,
};

void main() {
  final zonesJson =
      jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List;
  final zones = GameData.fromJson(
    materialsJson:
        jsonDecode(File('data/materials.json').readAsStringSync()) as List,
    questZonesJson: zonesJson,
  ).questZones;

  test('every designed normal enemy has a job, sized by its template', () {
    for (var i = 0; i < zones.length; i++) {
      final zone = zones[i];
      final raw = {
        for (final e in (zonesJson[i] as Map)['enemies'] as List)
          (e as Map)['id']: e,
      };
      for (final enemy in zone.normalEnemies) {
        // Split fragments never spawn on their own; their splitter carries them.
        if (enemy.spawnRate == 0) continue;
        final job = raw[enemy.id]?['job'] as String?;
        expect(_jobHealth, contains(job), reason: '${zone.id} ${enemy.id}');
        final expected = _commonHealth *
            _jobHealth[job]! *
            _rarity[enemy.rarity]! *
            ZoneRewardBudget.zoneMultiplier(i + 1);
        // A splitter is sized with the fragment it leaves behind.
        final split = enemy.splitsInto == null
            ? 0
            : zone.enemies.firstWhere((e) => e.id == enemy.splitsInto).health;
        expect(enemy.health + split, closeTo(expected, max(1, expected / 4)),
            reason: '${zone.id} ${enemy.id}');
      }
    }
  });

  test('every zone has at most one mini-boss and one boss', () {
    for (final zone in zones) {
      bool live(EnemyData e) => !e.retired;
      expect(
          zone.enemies
              .where((e) => live(e) && e.role == EnemyRole.miniBoss)
              .length,
          lessThanOrEqualTo(1),
          reason: zone.id);
      expect(
          zone.enemies.where((e) => live(e) && e.role == EnemyRole.boss).length,
          lessThanOrEqualTo(1),
          reason: zone.id);
    }
  });
}
