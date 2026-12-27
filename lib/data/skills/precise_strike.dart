import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Rogue skill tree): 150% → 300% Physical to one enemy with
// +15% crit chance on this hit. Reliable damage on an empty bar.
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
    await basicEnemyDamage(combatService, playerCombatStats, targettedEnemies,
        critChanceBonus: critBonus);
  }
}
