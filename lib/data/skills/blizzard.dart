import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';

// Tier 4, the Cryomancer's big area skill (vault: Mage skill tree): Ice
// damage to every enemy, +y% (its statusMagnitude) against Slowed or Frozen
// ones. Generates 1 Ice mote.
//
// Whiteout (Mastery): the storm lingers, hitting every enemy again every
// 3h, 4 → 6 times (token steps), as self-firing damage (no crit, no
// reactions) on the shared tick engine (StatusEffectService.applyField).
class Blizzard extends BaseActiveSkill {
  Blizzard({
    super.id = 'mage-4-blizzard',
    required super.data,
    required super.level,
  });

  double get controlledBonus =>
      data.statusMagnitude(StatusEffectType.slow)?.valueAtLevel(level) ?? 0.5;

  int get whiteoutHits => mastery.tokenStep(4, 6).round();

  @override
  String get description => data.description
      .replaceFirst('x%', percentText(data.damageEffect?.valueAtLevel(level)))
      .replaceFirst('y%', percentText(controlledBonus));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceFirst('x%', '${realDamageAmount(playerCombatStats)}')
          .replaceFirst('y%', percentText(controlledBonus));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final base = data.damageEffect?.valueAtLevel(level) ?? 1;
    for (final enemy in targettedEnemies) {
      final controlled = await statuses.isFrozen(enemy.id) ||
          await statuses.has(enemy.id, StatusEffectType.slow);
      await combatService.applyDamage(
        DamageData(
          damageMultiplier: base * (controlled ? 1 + controlledBonus : 1),
          damageType: SkillDamageType.ice,
        ),
        playerCombatStats,
        enemy.id,
      );
    }
    if (!isMastered) return;
    await statuses.applyField(
      casterId: context.caster.id,
      encounterId: context.encounterId,
      field: StatusEffectType.whiteout,
      rawPerHit: base *
          playerCombatStats.attackPowerWith(DamageType.ice,
              source: DamageSource.selfFiring),
      hits: whiteoutHits,
      controlledBonus: controlledBonus,
    );
  }
}
