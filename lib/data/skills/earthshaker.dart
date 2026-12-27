import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 4 (vault: Warrior skill tree): needs a Shield, 50 Rage. Consumes
// half the Shield and deals 100% → 200% of the amount consumed to every
// enemy, ignoring Armor (a cast hit: it crits and spends Openings).
// Mastery, Aegis Rebound: the consumed Shield regrows over 6h, 50% → 100%
// of it (StatusEffectService.regrowShields, capped at max HP).
class Earthshaker extends BaseActiveSkill {
  static const skillId = 'warrior-4-earthshaker';
  static const reboundDuration = Duration(hours: 6);

  Earthshaker({super.id = skillId, required super.data, required super.level});

  // Damage per point of Shield consumed.
  double get share => data.damageEffect?.valueAtLevel(level) ?? 1;

  double get reboundShare => isMastered ? mastery.tokenStep(0.5, 1.0) : 0;

  // Half the Shield, rounded (a 1-point Shield is consumed whole). Pure.
  static int consumedFrom(double shield) =>
      shield <= 0 ? 0 : (shield / 2).round().clamp(1, shield.ceil()).toInt();

  // Aegis Rebound's HP per hour for [consumed] at [share]. Pure.
  static double reboundPerHour(int consumed, double share) =>
      consumed * share / reboundDuration.inHours;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(share));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) => description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final id = context.caster.id;
    final shield = await statuses.statusEffectRepository
        .getInstance(id, StatusEffectType.shield);
    final consumed = consumedFrom(shield?.magnitude ?? 0);
    if (consumed <= 0) return;
    final left = shield!.magnitude - consumed;
    if (left <= 0) {
      await statuses.removeEffect(id, StatusEffectType.shield);
    } else {
      await statuses.statusEffectRepository
          .upsertInstance(shield.copyWith(magnitude: left));
    }
    final base = playerCombatStats.baseAttackPower;
    await basicEnemyDamage(
      combatService,
      playerCombatStats,
      targettedEnemies,
      damageMultiplierOverride: base <= 0 ? 0 : consumed * share / base,
      armorPiercing: 1,
    );
    if (reboundShare > 0) {
      await statuses.applySelfBuff(
        targetId: id,
        encounterId: context.encounterId,
        buff: StatusEffectType.aegisRebound,
        duration: reboundDuration,
        stacks: 0,
        magnitude: reboundPerHour(consumed, reboundShare),
      );
    }
  }
}
