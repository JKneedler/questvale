import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Warrior skill tree): 30 Rage. 200% → 350% Physical to one
// enemy, healing 25% of the damage it dealt (HP actually removed).
// Mastery, Blood Guard: healing past max HP (its heal plus this cast's
// lifesteal) becomes a Shield: 50% → 100% of the overflow, capped at max HP.
class RecklessSwing extends BaseActiveSkill {
  static const skillId = 'warrior-1-reckless_swing';
  static const healShare = 0.25;
  static const guardDuration = Duration(hours: 12);

  // Share of the overflow Blood Guard keeps (token steps).
  double get guardShare => mastery.tokenStep(0.5, 1.0);

  RecklessSwing(
      {super.id = skillId, required super.data, required super.level});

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
    for (final result in results) {
      combatService.bankHeal((result.damageDone * healShare).round());
    }
    if (!isMastered) return;
    final caster = await combatService.characterRepository
        .getCharacterById(context.caster.id);
    final overflow = caster.currentHealth +
        combatService.pendingHeal -
        playerCombatStats.maxHealth;
    final shield = (overflow * guardShare).round();
    if (shield > 0) {
      await combatService.statusEffectService.applyShield(
        targetId: caster.id,
        encounterId: context.encounterId,
        magnitude: shield,
        duration: guardDuration,
        maxMagnitude: playerCombatStats.maxHealth,
      );
    }
  }
}
