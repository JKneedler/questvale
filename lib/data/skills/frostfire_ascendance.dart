import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 5, the Duelist's capstone — a stance, not a nuke (vault: Mage skill
// tree). Spends 1 Fire and 1 Ice for a 12h self-buff: every Fire or Ice
// hit you cast also lands the other element's part at x% (its
// statusMagnitude). The added part is a cast hit with the same crit, so it
// can react; it generates no mote. Hybrid skills already have both parts
// and gain nothing. CombatService applies it (_ascend).
//
// Undying Ascendance (Mastery): each reaction while Ascendant pushes the
// buff's end back 30 min, up to +6h → +9h in total (token steps).
class FrostfireAscendance extends BaseActiveSkill {
  static const duration = Duration(hours: 12);

  FrostfireAscendance({
    super.id = CombatService.ascendanceSkillId,
    required super.data,
    required super.level,
  });

  double get partShare =>
      data.statusMagnitude(StatusEffectType.ascendance)?.valueAtLevel(level) ??
      0.5;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(partShare));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    // Recasting restarts the 12h and Undying's allowance.
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.ascendance,
      duration: duration,
      stacks: (partShare * 100).round(),
    );
  }
}
