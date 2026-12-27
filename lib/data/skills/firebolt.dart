import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

class Firebolt extends BaseActiveSkill {
  // Injectable for deterministic proc-roll tests, same pattern as
  // EnemyAttackSchedulingService.selectMove's optional Random.
  final Random random;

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
    if (!damageResults.first.didKill) {
      await _rollBurn(
          combatService, playerCombatStats, targettedEnemies.first, context);
    }
    if (!isMastered) return;

    // Fireburst (Mastery): a second enemy takes 50% → 100% of the hit, and
    // can Burn too. Still 1 mote per cast.
    final second = CombatService.pickOtherLiving(
        await combatService.livingEnemies(context.encounterId),
        {targettedEnemies.first.id},
        random);
    if (second == null) return;
    final secondHit = await combatService.applyDamage(
      DamageData(
        damageMultiplier: (data.damageEffect?.valueAtLevel(level) ?? 1) *
            mastery.tokenStep(0.5, 1.0),
        damageType: SkillDamageType.fire,
      ),
      playerCombatStats,
      second.id,
    );
    if (!secondHit.didKill) {
      await _rollBurn(combatService, playerCombatStats, second, context);
    }
  }

  Future<void> _rollBurn(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      Enemy target,
      SkillCastContext context) async {
    final procChance = data.statusEffectChances
            .firstWhereOrNull(
                (e) => e.statusEffectType == StatusEffectType.burn)
            ?.valueAtLevel(level) ??
        0;
    if (random.nextDouble() >= procChance) return;
    await BaseActiveSkill.burn(
        combatService, playerCombatStats, target, context);
  }
}
