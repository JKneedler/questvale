import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2 Burn spread (vault: Mage skill tree): light Fire damage to every
// enemy, then a Burn stack on each one it didn't kill. Generates 1 Fire
// mote per cast, however many it hits. The hit lands before the Burn, so
// it can react on a charged Slow first.
class FlameSurge extends BaseActiveSkill {
  FlameSurge({
    super.id = 'mage-2-flame_surge',
    required super.data,
    required super.level,
  });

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
        combatService, playerCombatStats, targettedEnemies);
    for (var i = 0; i < results.length; i++) {
      if (results[i].didKill) continue;
      await BaseActiveSkill.burn(
          combatService, playerCombatStats, targettedEnemies[i], context);
    }
  }
}
