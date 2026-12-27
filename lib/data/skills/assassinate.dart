import 'dart:math';

import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/ambush.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 2, the Assassin's finisher (vault: Rogue skill tree): an ambush
// like Ambush (needs 40, spends all), 100% + up to 150% → 300% scaled to
// the Shadow spent, then ×(1 + 10% → 15% for every 10% of health the
// target is missing). Ambush is the opener, Assassinate the finisher.
// Mastery, Panic: a kill Exposes every other enemy for 4h → 8h.
class Assassinate extends BaseActiveSkill {
  static const skillId = 'rogue-2-assassinate';

  Assassinate({super.id = skillId, required super.data, required super.level});

  double get bonusAtFull => data.damageEffect?.valueAtLevel(level) ?? 1.5;

  // The execute bonus per 10% of health missing.
  double get perTenthMissing => 0.10 + 0.0125 * (level - 1);

  Duration get panicDuration =>
      Duration(minutes: (mastery.tokenStep(4, 8) * 60).round());

  // Whole tenths of health [enemy] is missing (0–10). Pure.
  static int tenthsMissing(int currentHealth, int maxHealth) {
    if (maxHealth <= 0) return 0;
    final missing = 1 - currentHealth.clamp(0, maxHealth) / maxHealth;
    return min(10, (missing * 10 + 1e-9).floor());
  }

  // The hit's multiplier for [spent] Shadow on a target missing [tenths].
  // Pure.
  double multiplierFor(int spent, int tenths) =>
      ShadowService.ambushMultiplier(
          base: Ambush.baseMultiplier, bonusAtFull: bonusAtFull, spent: spent) *
      (1 + perTenthMissing * tenths);

  @override
  String get description => data.description
      .replaceAll('x%', percentText(bonusAtFull))
      .replaceAll('y%', percentText(perTenthMissing));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final maxHealth =
        combatService.enemyDataFor(target)?.health ?? target.currentHealth;
    final spent = context.shadowSpent.spent;
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, [target],
        damageMultiplierOverride: multiplierFor(
            spent, tenthsMissing(target.currentHealth, maxHealth)));
    await Ambush.deadfall(combatService, context, target);
    if (!isMastered || results.isEmpty || !results.first.didKill) return;
    for (final other
        in await combatService.livingEnemies(context.encounterId)) {
      if (other.id == target.id) continue;
      await combatService.statusEffectService.applyExposed(
          targetId: other.id,
          encounterId: context.encounterId,
          duration: panicDuration,
          durationMultiplier: playerCombatStats.statusDurationMultiplier);
    }
  }
}
