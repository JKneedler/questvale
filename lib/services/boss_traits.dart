import 'dart:math';

import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// What a boss-specific rule gets to work with when it fires.
class BossTraitContext {
  final EnemyAttackSchedulingService engine;
  final Enemy enemy;
  final EnemyData enemyData;
  final Encounter encounter;
  // Every enemy in the fight as it stands, fallen included.
  final List<Enemy> enemies;
  final EnemyData? Function(Enemy enemy) enemyDataFor;
  final Random random;
  final DateTime at;

  const BossTraitContext({
    required this.engine,
    required this.enemy,
    required this.enemyData,
    required this.encounter,
    required this.enemies,
    required this.enemyDataFor,
    required this.random,
    required this.at,
  });
}

typedef BreakHook = Future<void> Function(
    BossTraitContext context, EnemyBreak enemyBreak);

// Boss and mini-boss traits that the attack-effect kit can't say (vault:
// Zone Design, "Engine Hooks"): each is code keyed by the name zone data
// gives it. Filled in zone by zone (C8).
class BossTraits {
  // A break's "hook".
  static final Map<String, BreakHook> breakHooks = {};
}
