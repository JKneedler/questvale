import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';

class Firebolt extends BaseActiveSkill {
  // Injectable for deterministic proc-roll tests, same pattern as
  // EnemyAttackSchedulingService.selectMove's optional Random.
  final Random random;

  // Burn's per-application shape belongs to Firebolt (the source), not to
  // StatusEffectService (which only owns Burn's intrinsic tick cadence) —
  // vault: "5% ATK over 6h".
  static const burnDuration = Duration(hours: 6);
  static const burnMagnitudePercentOfAttackPower = 0.05;

  Firebolt({
    super.id = 'mage-1-firebolt',
    required super.data,
    required super.level,
    Random? random,
  }) : random = random ?? Random();

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  // Fire's mote generator (see SkillData.moteInteraction/moteElement on
  // this skill's data — CombatService.castSkill already resolved the
  // generate call into context.moteResult before this runs). Burn's 20%
  // proc chance (the statusEffectChance component tagged burn) is the
  // reference DoT case for the Skill System Foundations ticket's
  // status-effect runtime model — rolled here, applied via
  // StatusEffectService if it lands. Skipped entirely if the hit killed
  // the target (nothing left to burn).
  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final damageResults = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies);
    if (targettedEnemies.isEmpty || damageResults.isEmpty) return;
    if (damageResults.first.didKill) return;

    final procChance = data.statusEffectChances
            .firstWhereOrNull(
                (e) => e.statusEffectType == StatusEffectType.burn)
            ?.valueAtLevel(level) ??
        0;
    if (random.nextDouble() >= procChance) return;

    // Snapshotted now, at cast time — Burn ticks later reuse this exact
    // number rather than re-reading the caster's (possibly changed) stats
    // at tick time. See StatusEffectService.applyBurn's doc comment.
    // The tick is self-firing Fire damage, so its +% pool is Fire % plus
    // Burn Damage % (and Elite & Boss % against one), added together once
    // (B10), fixed now like the rest of steps 1–3.
    final tickDamage = (burnMagnitudePercentOfAttackPower *
            playerCombatStats.attackPowerWith(
              DamageType.fire,
              source: DamageSource.selfFiring,
              targetIsEliteOrBoss: combatService
                      .enemyDataFor(targettedEnemies.first)
                      ?.role
                      .isEliteOrBoss ??
                  false,
              extraLines: [
                playerCombatStats.statModifierStats.burnDamageMultiplier
              ],
            ))
        .round();
    await combatService.statusEffectService.applyBurn(
      targetId: targettedEnemies.first.id,
      encounterId: context.encounterId,
      tickDamage: tickDamage,
      applicationDuration: burnDuration,
      durationMultiplier: playerCombatStats.statusDurationMultiplier,
    );
  }
}
