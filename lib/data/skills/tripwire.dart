import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';

// Tier 1, the Trickster lean (vault: Rogue skill tree): rigs one enemy.
// Its next attack trips: it lands at half damage (the trick's share in
// the damage-reduction pool) and the enemy takes 150% → 300% Physical as
// self-firing damage. Springing is RogueCombatHooks.onPlayerHit; the
// damage component is the sprung hit. A trick, so not an attack: it
// doesn't restart Shadow's lurk delay.
class Tripwire extends BaseActiveSkill {
  static const skillId = 'rogue-1-tripwire';
  static const defaultMultiplier = 1.5;

  Tripwire({super.id = skillId, required super.data, required super.level});

  double get springMultiplier =>
      data.damageEffect?.valueAtLevel(level) ?? defaultMultiplier;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(springMultiplier));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description.replaceAll(
          'x%',
          '${(springMultiplier * playerCombatStats.attackPowerWith(DamageType.physical, source: DamageSource.selfFiring, extraLines: [
                    playerCombatStats.statModifierStats.trickDamage
                  ])).round()}');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    for (final enemy in targettedEnemies) {
      await combatService.statusEffectService
          .rig(enemy.id, RogueTrick.tripwire);
    }
  }
}
