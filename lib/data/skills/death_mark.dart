import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/ambush.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 5, the Assassin's capstone (vault: Rogue skill tree): needs a full
// bar and spends it for 100% + 500% → 800% Physical (Deep Shadows grows
// it). If the target is left below 20% health, it dies
// (CombatService.castExecuteBelow).
// Mastery, Marked for Death: if it kills, the mark jumps to a random other
// enemy; the Rogue's next ambush on it within 12h → 24h hits as a Death
// Mark (RogueCombatHooks.castHitOverride).
class DeathMark extends BaseActiveSkill {
  static const skillId = 'rogue-5-death_mark';
  static const executeBelow = 0.2;

  DeathMark({super.id = skillId, required super.data, required super.level});

  double get bonusAtFull => data.damageEffect?.valueAtLevel(level) ?? 5.0;

  int get markHours => mastery.tokenStep(12, 24).round();

  double multiplierFor(int spent, {double depth = 0}) =>
      ShadowService.ambushMultiplier(
          base: Ambush.baseMultiplier,
          bonusAtFull: bonusAtFull,
          spent: spent,
          depth: depth);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(multiplierFor(100)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) {
    final full = (multiplierFor(100) *
            playerCombatStats.attackPowerFor(SkillDamageType.physical))
        .round();
    return '$description ($full damage.)';
  }

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    combatService.castExecuteBelow = executeBelow;
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, [target],
        damageMultiplierOverride: multiplierFor(context.shadowSpent.spent,
            depth: context.shadowSpent.depth));
    if (!isMastered || results.isEmpty || !results.first.didKill) return;
    final next = CombatService.pickOtherLiving(
        await combatService.livingEnemies(context.encounterId),
        {target.id},
        combatService.random);
    if (next == null) return;
    await combatService.statusEffectService.setMarker(
        next.id, CombatMarkerType.deathMark,
        stacks: markHours, setAt: Clock.now());
  }
}
