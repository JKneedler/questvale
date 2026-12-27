import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Stalker's spread (vault: Rogue skill tree): 40% → 80% Poison
// damage and 2 Poison stacks on every enemy.
// Mastery, Miasma: the cloud lingers 12h (a Miasma self-buff); each enemy
// attack made in it adds 1 → 3 Poison stacks to the attacker
// (RogueCombatHooks.decideAttack).
class ToxicCloud extends BaseActiveSkill {
  static const skillId = 'rogue-2-toxic_cloud';
  static const miasmaDuration = Duration(hours: 12);

  ToxicCloud({super.id = skillId, required super.data, required super.level});

  int get stacks =>
      (data.statusMagnitude(StatusEffectType.poison)?.valueAtLevel(level) ?? 2)
          .round();

  int get miasmaStacks => mastery.tokenStep(1, 3).round();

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
    for (var i = 0; i < targettedEnemies.length; i++) {
      if (i < results.length && results[i].didKill) continue;
      await BaseActiveSkill.poison(
          combatService, playerCombatStats, targettedEnemies[i], context,
          stacks: stacks);
    }
    if (!isMastered) return;
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.miasma,
      duration: miasmaDuration,
      magnitude: miasmaStacks.toDouble(),
    );
  }
}
