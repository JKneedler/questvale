import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/absolute_zero.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Cryomancer's lockdown — "chill it, then lock it" (vault:
// Mage skill tree): Ice damage to one enemy, and if that enemy is already
// Slowed it's Frozen for this skill's hours (its statusMagnitude). Thawed
// and the 12h Freeze cap still apply. Generates 1 Ice mote.
class IceSpike extends BaseActiveSkill {
  IceSpike({
    super.id = 'mage-2-ice_spike',
    required super.data,
    required super.level,
  });

  Duration get freezeDuration {
    final hours =
        data.statusMagnitude(StatusEffectType.freeze)?.valueAtLevel(level) ?? 3;
    return Duration(minutes: (hours * 60).round());
  }

  String get _hoursText {
    final minutes = freezeDuration.inMinutes;
    return minutes % 60 == 0
        ? '${minutes ~/ 60}h'
        : '${(minutes / 60).toStringAsFixed(1)}h';
  }

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceAll('Nh', _hoursText);

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceAll('Nh', _hoursText);

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies);
    if (results.isEmpty || results.first.didKill) return;
    final froze = await combatService.statusEffectService.freezeIfSlowed(
      targetId: targettedEnemies.first.id,
      encounterId: context.encounterId,
      duration: freezeDuration,
      durationMultiplier: playerCombatStats.statusDurationMultiplier,
    );
    // Rime Eternal (Tier 5 passive): left Slowed when this Freeze ends.
    if (froze &&
        context.caster.skills
            .any((s) => s.skillId == AbsoluteZero.rimeEternalSkillId)) {
      await combatService.statusEffectService
          .setMarker(targettedEnemies.first.id, CombatMarkerType.rimeEternal);
    }
    // Lingering Cold (Mastery): the enemy's first attack after this Freeze
    // is weakened by 50% → 80% (token steps). Frozen enemies can't attack,
    // so marking it now weakens exactly that attack.
    if (froze && isMastered) {
      await combatService.statusEffectService.setMarker(
          targettedEnemies.first.id, CombatMarkerType.lingeringCold,
          stacks: lingeringColdPercent);
    }
  }

  int get lingeringColdPercent => mastery.tokenStep(50, 80).round();
}
