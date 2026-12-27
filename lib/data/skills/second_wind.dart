import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3 (vault: Warrior skill tree): 40 Rage. Heal 20% → 40% of max HP.
// Mastery, Battle Trance: also cleanses enemy DoTs (Burn, Poison) and makes
// the Warrior immune to new DoTs and Slow for 2h → 6h.
class SecondWind extends BaseActiveSkill {
  static const skillId = 'warrior-3-second_wind';

  SecondWind({super.id = skillId, required super.data, required super.level});

  double get healShare => data.healEffect?.valueAtLevel(level) ?? 0.2;

  Duration get tranceDuration =>
      Duration(minutes: (mastery.tokenStep(2, 6) * 60).round());

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(healShare));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description.replaceAll('x% of max HP',
          '${(playerCombatStats.maxHealth * healShare).round()} HP');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    combatService.bankHeal((playerCombatStats.maxHealth * healShare).round());
    if (!isMastered) return;
    final statuses = combatService.statusEffectService;
    final id = context.caster.id;
    for (final dot in const [
      StatusEffectType.burn,
      StatusEffectType.poison,
      StatusEffectType.slow
    ]) {
      await statuses.removeEffect(id, dot);
    }
    await statuses.applySelfBuff(
      targetId: id,
      encounterId: context.encounterId,
      buff: StatusEffectType.battleTrance,
      duration: tranceDuration,
    );
  }
}
