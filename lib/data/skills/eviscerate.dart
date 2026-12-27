import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/ambush.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 3, the Assassin's answer to Armor (vault: Rogue skill tree): an
// ambush that needs an Exposed target (gate), so it always crits. 100% +
// up to 150% → 300%, scaled to the Shadow spent, ignoring 50% of the
// target's Armor.
// Mastery, Shadow Pierce: a kill passes 50% → 100% of the overkill to a
// random other enemy, ignoring its Armor entirely (self-firing).
class Eviscerate extends BaseActiveSkill {
  static const skillId = 'rogue-3-eviscerate';
  static const armorPiercing = 0.5;

  Eviscerate({super.id = skillId, required super.data, required super.level});

  double get bonusAtFull => data.damageEffect?.valueAtLevel(level) ?? 1.5;

  double get overkillShare => mastery.tokenStep(0.5, 1.0);

  double multiplierFor(int spent, {double depth = 0}) =>
      ShadowService.ambushMultiplier(
          base: Ambush.baseMultiplier,
          bonusAtFull: bonusAtFull,
          spent: spent,
          depth: depth);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(bonusAtFull));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, [target],
        damageMultiplierOverride: multiplierFor(context.shadowSpent.spent,
            depth: context.shadowSpent.depth),
        armorPiercing: armorPiercing);
    await Ambush.deadfall(combatService, context, target);
    if (!isMastered || results.isEmpty || !results.first.didKill) return;
    final overkill = results.first.overkill;
    if (overkill <= 0) return;
    final next = CombatService.pickOtherLiving(
        await combatService.livingEnemies(context.encounterId),
        {target.id},
        combatService.random);
    if (next == null) return;
    await combatService.applySelfFiringDamage(
      cause: CombatEventCause.burst,
      raw: overkill * overkillShare,
      damageType: DamageType.physical,
      playerCombatStats: playerCombatStats,
      enemyId: next.id,
      ignoreArmor: true,
    );
  }
}
