import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3 Pyromancer burst (vault: Mage skill tree). Requires ≥2 Fire and
// spends every Fire mote to detonate the target's Burn: everything it had
// left lands at once, +x% per mote spent (its statusMagnitude), and the
// Burn ends. The Burn's ticks were fixed at application, so the
// detonation lands as self-firing Fire damage (no crit, no reaction),
// through the target's resist and Weakness now. Burn Damage % already sits
// in each tick. Nothing happens without a Burn (the motes are still spent).
//
// Afterburn (Mastery): 25% → 50% of the stacks stay behind (token steps).
class Combust extends BaseActiveSkill {
  Combust({
    super.id = 'mage-3-combust',
    required super.data,
    required super.level,
  });

  double get bonusPerMote =>
      data.statusMagnitude(StatusEffectType.burn)?.valueAtLevel(level) ?? 0.2;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(bonusPerMote));

  // The detonation's raw damage for [remaining] Burn damage and [motes]
  // spent. Pure.
  static double detonation(int remaining, int motes, double bonusPerMote) =>
      remaining * (1 + bonusPerMote * motes);

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final burst = await combatService.statusEffectService.detonateBurn(
        target.id,
        keepShare: isMastered ? mastery.tokenStep(0.25, 0.5) : 0);
    if (burst == null || burst.rawDamage <= 0) return;
    await combatService.applySelfFiringDamage(
      cause: CombatEventCause.burst,
      raw: detonation(
          burst.rawDamage, context.moteResult.motesConsumed, bonusPerMote),
      damageType: DamageType.fire,
      playerCombatStats: playerCombatStats,
      enemyId: target.id,
    );
  }
}
