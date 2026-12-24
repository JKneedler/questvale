import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/frost_armor.dart';
import 'package:questvale/services/combat_service.dart';

class HoarfrostBurst extends BaseActiveSkill {
  HoarfrostBurst({
    super.id = 'mage-1-hoarfrost_burst',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  // The template only carries one 'x%' placeholder but this skill has two
  // independent per-mote magnitudes (damage and shield), so it's rewritten
  // wholesale rather than reused via replaceAll — same real per-mote
  // amounts basicEnemyDamage/applyShield's multipliers use in execute()
  // below.
  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      'Detonates every banked Ice mote on a single enemy, dealing '
      '${_withPotency(realDamageAmount(playerCombatStats), playerCombatStats)} '
      'Ice Damage and granting a '
      '${_withPotency(realShieldAmount(playerCombatStats), playerCombatStats)} '
      'HP shield, both per mote consumed.';

  // Both halves of the payoff scale with Mote Potency.
  static int _withPotency(int amount, PlayerCombatStats playerCombatStats) =>
      (amount * BaseActiveSkill.motePotencyMultiplier(playerCombatStats))
          .round();

  // Ice's mote payoff, symmetric with Ember Burst — damage scales with
  // Ice motes consumed, then by Mote Potency (see EmberBurst's doc
  // comment). The shield half (the shield-kind effect component, per mote
  // consumed, same %-of-max-HP-per-mote shape as the damage half) is this
  // skill's second consumer of StatusEffectService.applyShield alongside
  // Frost Armor (Skill System Foundations, subtask 4) — reuses FrostArmor.
  // shieldDuration rather than inventing its own number, since the vault
  // doesn't specify one for this skill.
  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final motesConsumed = context.moteResult.motesConsumed;
    final potency = BaseActiveSkill.motePotencyMultiplier(playerCombatStats);
    final multiplier =
        (data.damageEffect?.valueAtLevel(level) ?? 0) * motesConsumed * potency;
    await basicEnemyDamage(combatService, playerCombatStats, targettedEnemies,
        damageMultiplierOverride: multiplier);

    final shieldMagnitude = ((data.shieldEffect?.valueAtLevel(level) ?? 0) *
            motesConsumed *
            potency *
            playerCombatStats.maxHealth)
        .round();
    await combatService.statusEffectService.applyShield(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      magnitude: shieldMagnitude,
      duration: FrostArmor.shieldDuration,
      maxMagnitude: playerCombatStats.maxHealth,
    );
  }
}
