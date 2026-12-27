import 'dart:math';

import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1, the Stalker lean (vault: Rogue skill tree): 80% Physical and
// 2 → 4 Poison stacks on one enemy, no chance roll. Each stack ticks for
// 4% attack power every 30 min for 6h and weakens the enemy's attacks.
// Mastery, Contagion: the Poison also lands on a random other enemy at
// 50% → 100% of the stacks.
class Envenom extends BaseActiveSkill {
  static const skillId = 'rogue-1-envenom';

  Envenom({super.id = skillId, required super.data, required super.level});

  int get stacks =>
      (data.statusMagnitude(StatusEffectType.poison)?.valueAtLevel(level) ?? 2)
          .round();

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceAll('y ', '$stacks ');

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceAll('y ', '$stacks ');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies);
    final target = targettedEnemies.first;
    if (results.isNotEmpty && results.first.didKill) return;
    await BaseActiveSkill.poison(
        combatService, playerCombatStats, target, context,
        stacks: stacks);
    if (!isMastered) return;
    final other = CombatService.pickOtherLiving(
        await combatService.livingEnemies(context.encounterId),
        {target.id},
        combatService.random);
    if (other == null) return;
    await BaseActiveSkill.poison(
        combatService, playerCombatStats, other, context,
        stacks: contagionStacks(stacks, mastery.tokenStep(0.5, 1.0)));
  }

  // The second enemy's stacks: [share] of [stacks], at least 1. Pure.
  static int contagionStacks(int stacks, double share) =>
      max(1, (stacks * share).round());
}
