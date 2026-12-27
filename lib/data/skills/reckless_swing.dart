import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Warrior skill tree): 30 Rage. 200% → 350% Physical to one
// enemy, healing 25% of the damage it dealt (HP actually removed).
class RecklessSwing extends BaseActiveSkill {
  static const skillId = 'warrior-1-reckless_swing';
  static const healShare = 0.25;

  RecklessSwing(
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
        combatService, playerCombatStats, targettedEnemies);
    for (final result in results) {
      combatService.bankHeal((result.damageDone * healShare).round());
    }
  }
}
