import 'dart:math';

import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3 (vault: Warrior skill tree): 40 Rage. Requires an Open target
// (SkillGate.openTarget, checked at cast). 250% → 400% Physical; spends the
// Opening (counter bonus) and Sunders the target: Armor −30% → −50% for
// 12h, after this hit. Mastery, Executioner: +1% damage per 1% of HP the
// target is missing, up to +50% → +100%.
class SunderingStrike extends BaseActiveSkill {
  static const skillId = 'warrior-3-sundering_strike';
  static const sunderDuration = Duration(hours: 12);

  SunderingStrike(
      {super.id = skillId, required super.data, required super.level});

  double get sunder =>
      data
          .statusMagnitude(StatusEffectType.weaknessPhysical)
          ?.valueAtLevel(level) ??
      0.3;

  // Executioner's cap (token steps); 0 unless Mastered.
  double get executionerCap => isMastered ? mastery.tokenStep(0.5, 1.0) : 0;

  // Executioner's +% for a target at [currentHealth] of [maxHealth]. Pure.
  static double executionerLine(int currentHealth, int maxHealth, double cap) {
    if (cap <= 0 || maxHealth <= 0) return 0;
    final missing = (1 - currentHealth / maxHealth).clamp(0.0, 1.0);
    return min(cap, missing).toDouble();
  }

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceAll('y%', percentText(sunder));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceAll('y%', percentText(sunder));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final maxHealth =
        combatService.enemyDataFor(target)?.health ?? target.currentHealth;
    final execute =
        executionerLine(target.currentHealth, maxHealth, executionerCap);
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, [target],
        extraDamageLines: [if (execute > 0) execute]);
    if (results.first.didKill) return;
    await combatService.statusEffectService.applyWeakness(
      targetId: target.id,
      encounterId: context.encounterId,
      damageType: DamageType.physical,
      amount: sunder,
      duration: sunderDuration,
      durationMultiplier: playerCombatStats.statusDurationMultiplier,
    );
  }
}
