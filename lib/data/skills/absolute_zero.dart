import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';

// Tier 5, the Cryomancer's capstone (vault: Mage skill tree). Requires ≥3
// Ice and spends every Ice mote to Freeze every enemy, no Slow needed, for
// N hours per mote (its statusMagnitude). Thawed and the 12h Freeze cap
// still apply. When each Freeze ends — by running out or by Shatter — that
// enemy shatters for x% of attack power as Ice damage per hour it was
// Frozen (self-firing: no crit, no reactions). The rate is fixed now, in
// the enemy's absoluteZero marker; StatusEffectService lands it.
//
// Sundering Cold (Mastery): Shatter on any enemy holding this Freeze
// shatters every one of them at once (see Shatter). Tokens raise the
// shatter damage, ×1 → ×1.5.
class AbsoluteZero extends BaseActiveSkill {
  static const rimeEternalSkillId = 'mage-5-rime_eternal';

  AbsoluteZero({
    super.id = 'mage-5-absolute_zero',
    required super.data,
    required super.level,
  });

  double get hoursPerMote =>
      data.statusMagnitude(StatusEffectType.freeze)?.valueAtLevel(level) ?? 1.5;

  double get shatterPerHour => data.damageEffect?.valueAtLevel(level) ?? 0.25;

  double get sunderingScale => isMastered ? mastery.tokenStep(1, 1.5) : 1;

  // The Freeze for [motes] spent. Pure.
  static Duration freezeFor(int motes, double hoursPerMote) =>
      Duration(minutes: (motes * hoursPerMote * 60).round());

  String _hours(double hours) => hours == hours.roundToDouble()
      ? '${hours.round()}h'
      : '${hours.toStringAsFixed(2).replaceAll(RegExp(r'0$'), '')}h';

  @override
  String get description => data.description
      .replaceAll('Nh', _hours(hoursPerMote))
      .replaceAll('x%', percentText(shatterPerHour));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final motes = context.moteResult.motesConsumed;
    if (motes <= 0) return;
    final perHour = (shatterPerHour *
            sunderingScale *
            playerCombatStats.attackPowerWith(DamageType.ice,
                source: DamageSource.selfFiring))
        .round();
    final rime =
        context.caster.skills.any((s) => s.skillId == rimeEternalSkillId);
    for (final enemy in targettedEnemies) {
      final froze = await statuses.applyFreeze(
        targetId: enemy.id,
        encounterId: context.encounterId,
        duration: freezeFor(motes, hoursPerMote),
        durationMultiplier: playerCombatStats.statusDurationMultiplier,
      );
      if (!froze) continue;
      await statuses.setMarker(enemy.id, CombatMarkerType.absoluteZero,
          stacks: perHour);
      if (rime) {
        await statuses.setMarker(enemy.id, CombatMarkerType.rimeEternal);
      }
    }
  }
}
