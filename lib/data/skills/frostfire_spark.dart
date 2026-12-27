import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Duelist's spender (vault: Mage skill tree). Needs one Fire
// and one Ice mote, spends one of each, and hits one enemy for a Fire part
// and an Ice part: one crit roll, each part resisted on its own, and each
// part can react (Thermal Shock) on its own. A hybrid, so it generates no
// mote.
class FrostfireSpark extends BaseActiveSkill {
  FrostfireSpark({
    super.id = 'mage-2-frostfire_spark',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  // The template reads "x% Fire and y% Ice": each part's real amount.
  @override
  String combatDescription(PlayerCombatStats playerCombatStats) {
    final parts = hybridParts();
    String amount(int i) => i < parts.length
        ? '${(parts[i].damageMultiplier * playerCombatStats.attackPowerFor(parts[i].damageType)).round()}'
        : '0';
    return data.description
        .replaceFirst('x%', amount(0))
        .replaceFirst('x%', amount(1));
  }

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    await hybridEnemyDamage(
        combatService, playerCombatStats, targettedEnemies.first);
  }
}
