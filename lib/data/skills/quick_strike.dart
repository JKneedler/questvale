import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// The Rogue's basic attack (vault: Rogue skill tree, Tier 1): 100%
// Physical to one enemy, 1 AP, no cooldown. It never spends Shadow or
// restarts the lurk delay (its skills.json category is basic).
// Mastery, Lingering Strike: against an already Poisoned target it adds 1
// Poison stack (never starts one); tokens add +0% → +30% damage against
// Poisoned targets.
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
    if (!isMastered || targettedEnemies.isEmpty) {
      await basicEnemyDamage(
          combatService, playerCombatStats, targettedEnemies);
      return;
    }
    final target = targettedEnemies.first;
    final poisoned =
        await combatService.statusEffectService.poisonStacks(target.id) > 0;
    final bonus = mastery.tokenStep(0, 0.3);
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, [target],
        extraDamageLines: [if (poisoned && bonus > 0) bonus]);
    if (!poisoned || results.isEmpty || results.first.didKill) return;
    await BaseActiveSkill.poison(
        combatService, playerCombatStats, target, context);
  }
}
