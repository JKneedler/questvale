import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2 (vault: Warrior skill tree): 30 Rage. A 12h self-buff: each direct
// enemy attack on the Warrior strikes back for 30% → 60% of its raw size
// (Physical, ignores Armor, never crits, never spends Openings —
// WarriorCombatHooks.strikeBack). Mastery, Wrath: the strike-back also
// hits every other enemy for 25% → 50% of it.
class Retaliate extends BaseActiveSkill {
  static const skillId = 'warrior-2-retaliate';
  static const duration = Duration(hours: 12);

  Retaliate({super.id = skillId, required super.data, required super.level});

  double get share =>
      data.statusMagnitude(StatusEffectType.retaliate)?.valueAtLevel(level) ??
      0.3;

  // Wrath's share for the other enemies (token steps); 0 unless Mastered.
  double get wrathShare => isMastered ? mastery.tokenStep(0.25, 0.5) : 0;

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
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.retaliate,
      duration: duration,
      magnitude: share,
    );
  }
}
