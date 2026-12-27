import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3, the Cryomancer's damage on its own terms (vault: Mage skill
// tree). Ice damage; if the target is Frozen, the Freeze ends first (it's
// Thawed) and the hit gets +y% (its statusMagnitude) — and, no longer
// Frozen, it takes full damage. A skill, never a general rule, so other Ice
// hits don't break your locks. Generates 1 Ice mote.
//
// Glacial Patience (Mastery): +10% more per hour the target was Frozen, up
// to 8h → 12h (token steps).
class Shatter extends BaseActiveSkill {
  static const patiencePerHour = 0.10;

  Shatter({
    super.id = 'mage-3-shatter',
    required super.data,
    required super.level,
  });

  double get shatterBonus =>
      data.statusMagnitude(StatusEffectType.freeze)?.valueAtLevel(level) ?? 1.5;

  double get patienceHourCap => mastery.tokenStep(8, 12);

  // Glacial Patience's extra for [frozenFor], capped. Pure.
  static double patienceBonus(Duration frozenFor, double hourCap) {
    final hours = frozenFor.inMinutes / 60;
    return patiencePerHour * hours.clamp(0, hourCap);
  }

  @override
  String get description => data.description
      .replaceFirst('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceFirst('y%', percentText(shatterBonus));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceFirst('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceFirst('y%', percentText(shatterBonus));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final held =
        await combatService.statusEffectService.shatterFreeze(target.id);
    var multiplier = data.damageEffect?.valueAtLevel(level) ?? 1;
    if (held != null) {
      multiplier *= 1 +
          shatterBonus +
          (isMastered ? patienceBonus(held, patienceHourCap) : 0);
    }
    await combatService.applyDamage(
      DamageData(
          damageMultiplier: multiplier,
          damageType: data.damageEffect!.damageType!),
      playerCombatStats,
      target.id,
    );
  }
}
