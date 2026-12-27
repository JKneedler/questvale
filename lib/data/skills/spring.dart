import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';

// Tier 3, the Trickster's gate (vault: Rogue skill tree): needs a Rigged
// target. Sets its trick off now at 75% effect, as a sprung trick (+25
// Shadow). Tripwire and Snare spring at once (RogueCombatHooks.springTrick);
// a Mirror or Backfire makes the enemy lash out now: its attack is forced
// (the Rogue's one timer edit) and turned at 75% of its size when it
// resolves. Not an attack: no lurk pause, and the trick is self-firing.
// Mastery, Hair Trigger: springs every Rigged enemy's trick at once, at
// 75% → 100% (tokens).
class Spring extends BaseActiveSkill {
  static const skillId = 'rogue-3-spring';
  static const strength = 0.75;

  Spring({super.id = skillId, required super.data, required super.level});

  double get effectStrength =>
      isMastered ? mastery.tokenStep(strength, 1.0) : strength;

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final hooks = combatService.castHooks;
    if (hooks is! RogueCombatHooks) return;
    final statuses = combatService.statusEffectService;
    final targets = isMastered
        ? [
            for (final enemy
                in await combatService.livingEnemies(context.encounterId))
              if (await statuses.hasMarker(enemy.id, CombatMarkerType.rigged))
                enemy
          ]
        : targettedEnemies.take(1).toList();
    for (final enemy in targets) {
      final marker =
          await statuses.getMarker(enemy.id, CombatMarkerType.rigged);
      final trick =
          marker == null ? null : RogueTrick.fromStacks(marker.stacks);
      if (trick == null) continue;
      if (trick.sprungOnHit) {
        final sprung = await hooks.springTrick(
            combatService, enemy.id, trick, context.encounterId,
            strength: effectStrength,
            extra: RogueTrick.extraOf(marker!.stacks));
        if (sprung.lifestealHeal > 0) {
          combatService.bankHeal(sprung.lifestealHeal);
        }
      } else {
        // The turned attack resolves on the next reconcile, at this share.
        await statuses.rig(enemy.id, trick,
            extra: (effectStrength * 100).round());
        await EnemyAttackSchedulingService(db: combatService.db)
            .forceAttackNow(enemy.id);
      }
    }
  }
}
