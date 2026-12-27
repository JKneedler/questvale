import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Rogue skill tree): for 12h, the next attack on the Rogue
// deals 50% less, and the Rogue's next damaging cast gains +25% crit
// chance. One self-buff holds both parts: stacks 2 while the defensive part
// is unused (1 once used), magnitude the crit bonus (0 once used); it ends
// when both are used (RogueCombatHooks). A self-buff, so not an attack.
class Shadowstep extends BaseActiveSkill {
  static const skillId = 'rogue-1-shadowstep';
  static const duration = Duration(hours: 12);
  static const damageReduction = 0.5;
  static const critBonus = 0.25;
  static const defenceUnused = 2;

  Shadowstep({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.shadowstep,
      duration: duration,
      stacks: defenceUnused,
      magnitude: critBonus,
    );
  }
}
