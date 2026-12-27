import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 5 capstone (vault: Warrior skill tree): 60 Rage. A 12h stance:
// retaliation strikes back for 100% of each hit's raw size, and the Shield
// regrows 5% → 10% of max HP every whole hour (with Shield Strength %, up
// to the Shield cap; StatusEffectService.regrowShields). Mastery, Payback:
// when the stance ends, 25% → 50% of all the damage its Shield absorbed
// hits every enemy (self-firing, ignores Armor; WarriorCombatHooks).
class Unbreakable extends BaseActiveSkill {
  static const skillId = 'warrior-5-unbreakable';
  static const stanceDuration = Duration(hours: 12);
  static const retaliationShare = 1.0;

  Unbreakable({super.id = skillId, required super.data, required super.level});

  // Share of max HP regrown each hour.
  double get regrowShare =>
      data.statusMagnitude(StatusEffectType.shield)?.valueAtLevel(level) ??
      0.05;

  double get paybackShare => isMastered ? mastery.tokenStep(0.25, 0.5) : 0;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(regrowShare));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description.replaceAll('x% of max HP',
          '${BaseActiveSkill.shieldAmount(regrowShare, playerCombatStats)} HP');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.unbreakable,
      duration: stanceDuration,
      stacks: 0,
      magnitude: BaseActiveSkill.shieldAmount(regrowShare, playerCombatStats)
          .toDouble(),
    );
  }
}
