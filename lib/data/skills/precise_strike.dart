import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Rogue skill tree): 150% → 300% Physical to one enemy with
// +15% crit chance on this hit. Reliable damage on an empty bar.
// Mastery, Flurry: on a crit it strikes again at 50% → 100% (one extra
// strike, rolled on its own, no +15%).
class PreciseStrike extends BaseActiveSkill {
  static const skillId = 'rogue-1-precise_strike';
  static const critBonus = 0.15;

  PreciseStrike(
      {super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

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
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies,
        critChanceBonus: critBonus);
    if (!isMastered || results.isEmpty) return;
    final first = results.first;
    if (!first.isCrit || first.didKill) return;
    await basicEnemyDamage(
        combatService, playerCombatStats, [targettedEnemies.first],
        damageMultiplierOverride:
            (data.damageEffect?.valueAtLevel(level) ?? 1) *
                mastery.tokenStep(0.5, 1.0));
  }
}
