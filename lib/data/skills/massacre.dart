import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/ambush.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 4, the Assassin's area skill (vault: Rogue skill tree): an ambush
// on every enemy. Spends all Shadow for 100% + up to 100% → 200% Physical
// to each, scaled to the Shadow spent (Deep Shadows grows it); Exposed
// targets always crit (every ambush hit does).
// Mastery, Red Harvest: Exposed targets are hit as if by Eviscerate,
// ignoring 50% → 100% of their Armor.
class Massacre extends BaseActiveSkill {
  static const skillId = 'rogue-4-massacre';

  Massacre({super.id = skillId, required super.data, required super.level});

  double get bonusAtFull => data.damageEffect?.valueAtLevel(level) ?? 1.0;

  double get redHarvestPiercing => mastery.tokenStep(0.5, 1.0);

  double multiplierFor(int spent, {double depth = 0}) =>
      ShadowService.ambushMultiplier(
          base: Ambush.baseMultiplier,
          bonusAtFull: bonusAtFull,
          spent: spent,
          depth: depth);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(bonusAtFull));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) {
    final full = (multiplierFor(100) *
            playerCombatStats.attackPowerFor(SkillDamageType.physical))
        .round();
    return '$description At full Shadow: $full damage each.';
  }

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final multiplier = multiplierFor(context.shadowSpent.spent,
        depth: context.shadowSpent.depth);
    for (final target in targettedEnemies) {
      final exposed = isMastered &&
          await combatService.statusEffectService.statusEffectRepository
                  .getInstance(target.id, StatusEffectType.exposed) !=
              null;
      await basicEnemyDamage(combatService, playerCombatStats, [target],
          damageMultiplierOverride: multiplier,
          armorPiercing: exposed ? redHarvestPiercing : 0);
    }
  }
}
