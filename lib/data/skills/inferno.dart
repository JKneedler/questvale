import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 4, the Pyromancer's big area skill (vault: Mage skill tree): heavy
// Fire damage to every enemy and a Burn stack on each survivor. Generates
// 1 Fire mote.
//
// Conflagration (Mastery): each enemy it Burns gains extra stacks equal to
// the number of enemies Burning, up to 3 → 5 (token steps).
class Inferno extends BaseActiveSkill {
  Inferno({
    super.id = 'mage-4-inferno',
    required super.data,
    required super.level,
  });

  int get bonusStackCap => mastery.tokenStep(3, 5).round();

  // Conflagration's extra stacks with [burning] enemies Burning. Pure.
  static int conflagrationStacks(int burning, int cap) =>
      burning.clamp(0, cap).toInt();

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies);
    final burned = <Enemy>[];
    for (var i = 0; i < results.length; i++) {
      if (results[i].didKill) continue;
      if (await BaseActiveSkill.burn(
          combatService, playerCombatStats, targettedEnemies[i], context)) {
        burned.add(targettedEnemies[i]);
      }
    }
    if (!isMastered || burned.isEmpty) return;
    final living = await combatService.livingEnemies(context.encounterId);
    final burning = await combatService.statusEffectService
        .idsWith(living.map((e) => e.id), StatusEffectType.burn);
    final extra = conflagrationStacks(burning.length, bonusStackCap);
    if (extra <= 0) return;
    for (final enemy in burned) {
      await BaseActiveSkill.burn(
          combatService, playerCombatStats, enemy, context,
          stacks: extra);
    }
  }
}
