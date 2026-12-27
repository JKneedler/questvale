import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3 (vault: Warrior skill tree): 30 Rage. Requires a Shield
// (SkillGate.shield). Deals 100% attack + 50% → 100% of the Shield's
// remaining amount as Physical damage, ignoring Armor; the shield stays.
// Mastery, Unbroken Wall: 25% → 50% of the damage dealt refills the Shield
// (capped at max HP).
class ShieldSlam extends BaseActiveSkill {
  static const skillId = 'warrior-3-shield_slam';
  static const refillDuration = Duration(hours: 12);

  ShieldSlam({super.id = skillId, required super.data, required super.level});

  // Share of the shield added to the hit.
  double get shieldShare =>
      data.statusMagnitude(StatusEffectType.shield)?.valueAtLevel(level) ?? 0.5;

  double get refillShare => isMastered ? mastery.tokenStep(0.25, 0.5) : 0;

  // The hit's multiplier of attack power: 1 + the shield part over base
  // attack. Pure.
  static double multiplierFor(
          {required double shield,
          required double share,
          required double baseAttack}) =>
      1 + (baseAttack <= 0 ? 0 : shield * share / baseAttack);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(shieldShare));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) => description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final statuses = combatService.statusEffectService;
    final shield = (await statuses.statusEffectRepository
                .getInstance(context.caster.id, StatusEffectType.shield))
            ?.magnitude ??
        0;
    final results = await basicEnemyDamage(
      combatService,
      playerCombatStats,
      [targettedEnemies.first],
      damageMultiplierOverride: multiplierFor(
          shield: shield,
          share: shieldShare,
          baseAttack: playerCombatStats.baseAttackPower),
      armorPiercing: 1,
    );
    final refill = (results.first.damageDone * refillShare).round();
    if (refill > 0) {
      await statuses.applyShield(
        targetId: context.caster.id,
        encounterId: context.encounterId,
        magnitude: refill,
        duration: refillDuration,
        maxMagnitude: playerCombatStats.maxHealth,
      );
    }
  }
}
