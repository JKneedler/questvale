import 'dart:math';

import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 4 (vault: Warrior skill tree): needs 2+ Open enemies, 40 Rage.
// Strikes every Open enemy in turn for 120% → 200% Physical, spending
// each Opening (the counter bonus); each strike deals +20% more than the
// last (compounding). Mastery, Pincer: then every enemy that wasn't Open
// is hit for 50% → 100% of the first strike.
class Onslaught extends BaseActiveSkill {
  static const skillId = 'warrior-4-onslaught';
  static const growth = 0.2;

  Onslaught({super.id = skillId, required super.data, required super.level});

  double get baseMultiplier => data.damageEffect?.valueAtLevel(level) ?? 1.2;

  double get pincerShare => isMastered ? mastery.tokenStep(0.5, 1.0) : 0;

  // The [index]th strike's multiplier (0 = the first). Pure.
  static double strikeMultiplier(double base, int index) =>
      base * pow(1 + growth, index);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(baseMultiplier));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final open = <Enemy>[];
    final others = <Enemy>[];
    for (final enemy in targettedEnemies) {
      if (enemy.currentHealth <= 0) continue;
      (await statuses.hasMarker(enemy.id, CombatMarkerType.open)
              ? open
              : others)
          .add(enemy);
    }
    for (var i = 0; i < open.length; i++) {
      await basicEnemyDamage(combatService, playerCombatStats, [open[i]],
          damageMultiplierOverride: strikeMultiplier(baseMultiplier, i));
    }
    if (pincerShare > 0 && others.isNotEmpty) {
      await basicEnemyDamage(combatService, playerCombatStats, others,
          damageMultiplierOverride: baseMultiplier * pincerShare);
    }
  }
}
