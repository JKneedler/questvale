import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3, the Pyromancer's answer to Fire resist (vault: Mage skill tree):
// Fire damage and Fire Weakness (its statusMagnitude, in resist points)
// for 8h. Weakness is how a Fire-immune enemy can be made to Burn.
// Generates 1 Fire mote.
//
// Scorching Ray (Mastery): also hits every other Burning enemy, Weakening
// them all; tokens grow the Weakness ×1 → ×1.5.
class Scorch extends BaseActiveSkill {
  static const weaknessDuration = Duration(hours: 8);

  Scorch({
    super.id = 'mage-3-scorch',
    required super.data,
    required super.level,
  });

  double get weaknessAmount =>
      (data
              .statusMagnitude(StatusEffectType.weaknessFire)
              ?.valueAtLevel(level) ??
          0.2) *
      (isMastered ? mastery.tokenStep(1.0, 1.5) : 1);

  @override
  String get description => data.description
      .replaceFirst('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceFirst('y%', percentText(weaknessAmount));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceFirst('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceFirst('y%', percentText(weaknessAmount));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final targets = [targettedEnemies.first];
    if (isMastered) {
      final living = await combatService.livingEnemies(context.encounterId);
      final burning = await combatService.statusEffectService
          .idsWith(living.map((e) => e.id), StatusEffectType.burn);
      targets.addAll(living.where(
          (e) => burning.contains(e.id) && e.id != targettedEnemies.first.id));
    }
    for (final enemy in targets) {
      final result = await combatService.applyDamage(
        DamageData(
          damageMultiplier: data.damageEffect?.valueAtLevel(level) ?? 1,
          damageType: data.damageEffect!.damageType!,
        ),
        playerCombatStats,
        enemy.id,
      );
      if (result.didKill) continue;
      await combatService.statusEffectService.applyWeakness(
        targetId: enemy.id,
        encounterId: context.encounterId,
        damageType: DamageType.fire,
        amount: weaknessAmount,
        duration: weaknessDuration,
        durationMultiplier: playerCombatStats.statusDurationMultiplier,
      );
    }
  }
}
