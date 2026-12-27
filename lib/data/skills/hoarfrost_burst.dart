import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/frost_armor.dart';
import 'package:questvale/helpers/shared_enums.dart';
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
      '${realDamageAmount(playerCombatStats)} Ice Damage and granting a '
      '${realShieldAmount(playerCombatStats)} HP shield, both per mote '
      'consumed.';

  // Ice's mote payoff, symmetric with Ember Burst: damage and a shield,
  // both scaling with Ice motes consumed. The shield is a share of max HP
  // per mote, grown by Shield Strength %; it reuses Frost Armor's 12h.
  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final motesConsumed = context.moteResult.motesConsumed;
    final multiplier =
        (data.damageEffect?.valueAtLevel(level) ?? 0) * motesConsumed;
    await basicEnemyDamage(combatService, playerCombatStats, targettedEnemies,
        damageMultiplierOverride: multiplier);

    await combatService.statusEffectService.applyShield(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      magnitude: BaseActiveSkill.shieldAmount(
          (data.shieldEffect?.valueAtLevel(level) ?? 0) * motesConsumed,
          playerCombatStats),
      duration: FrostArmor.shieldDuration,
      maxMagnitude: playerCombatStats.maxHealth,
    );

    // Hoarfrost Aegis (Mastery): a 12h → 24h self-buff (token steps); any
    // enemy whose hit lands on your shield meanwhile is Slowed
    // (MageCombatHooks.onPlayerHit).
    if (isMastered) {
      await combatService.statusEffectService.applySelfBuff(
        targetId: context.caster.id,
        encounterId: context.encounterId,
        buff: StatusEffectType.hoarfrostAegis,
        duration: aegisDuration,
      );
    }
  }

  Duration get aegisDuration =>
      Duration(minutes: (mastery.tokenStep(12, 24) * 60).round());
}
