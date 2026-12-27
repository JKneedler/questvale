import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// The Rogue's basic attack (vault: Rogue skill tree, Tier 1): 100%
// Physical to one enemy, 1 AP, no cooldown. It never spends Shadow or
// restarts the lurk delay (its skills.json category is basic).
class QuickStrike extends BaseActiveSkill {
  static const skillId = 'rogue-1-quick_strike';

  QuickStrike({
    super.id = skillId,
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
    await basicEnemyDamage(combatService, playerCombatStats, targettedEnemies);
  }
}
