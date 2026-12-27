import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3, the Stalker's answer to Poison resist (vault: Rogue skill tree):
// a dart for 60% → 120% Poison damage, 2 Poison stacks and Poison Weakness
// 20% → 40% for 8h.
// Mastery, Eat Through: the Weakness spreads to every Poisoned enemy, and
// tokens add +0% → +20% to it.
class Corrode extends BaseActiveSkill {
  static const skillId = 'rogue-3-corrode';
  static const weaknessDuration = Duration(hours: 8);
  static const stacks = 2;

  Corrode({super.id = skillId, required super.data, required super.level});

  double get weakness =>
      (data
              .statusMagnitude(StatusEffectType.weaknessPoison)
              ?.valueAtLevel(level) ??
          0.2) +
      (isMastered ? mastery.tokenStep(0, 0.2) : 0);

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceAll('y%', percentText(weakness));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceAll('y%', percentText(weakness));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final statuses = combatService.statusEffectService;
    Future<void> weaken(String id) => statuses.applyWeakness(
        targetId: id,
        encounterId: context.encounterId,
        damageType: DamageType.poison,
        amount: weakness,
        duration: weaknessDuration,
        durationMultiplier: playerCombatStats.statusDurationMultiplier);

    final results =
        await basicEnemyDamage(combatService, playerCombatStats, [target]);
    if (results.isEmpty || !results.first.didKill) {
      // Weakness first, so the stacks land through the lowered resist.
      await weaken(target.id);
      await BaseActiveSkill.poison(
          combatService, playerCombatStats, target, context,
          stacks: stacks);
    }
    if (!isMastered) return;
    for (final enemy
        in await combatService.livingEnemies(context.encounterId)) {
      if (enemy.id == target.id) continue;
      if (await statuses.poisonStacks(enemy.id) > 0) await weaken(enemy.id);
    }
  }
}
