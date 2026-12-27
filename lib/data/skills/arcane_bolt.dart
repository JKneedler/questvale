import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

class ArcaneBolt extends BaseActiveSkill {
  ArcaneBolt({
    super.id = 'mage-1-arcane_bolt',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  // Deliberately mote-free (see SkillData.moteInteraction on this skill's
  // data) — context.moteResult is always MoteInteractionResult.none for
  // Arcane Bolt, so context is unused here. Also the class's 0-cooldown
  // basic: CombatService.castSkill doesn't arm a cooldown timer for it at
  // all since data.cooldown is 0.
  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (!isMastered || targettedEnemies.isEmpty) {
      await basicEnemyDamage(
          combatService, playerCombatStats, targettedEnemies);
      return;
    }
    // Attuned Bolt (Mastery): strikes with the element of the most
    // recently banked mote instead of Physical, so it can react. Still
    // generates no mote.
    final motes =
        await combatService.characterRepository.getMageMotes(context.caster.id);
    final type = attunedType(motes.lastBanked);
    await combatService.applyDamage(
      DamageData(
        damageMultiplier: (data.damageEffect?.valueAtLevel(level) ?? 1) *
            (type == SkillDamageType.physical
                ? 1
                : mastery.tokenStep(1.0, 1.5)),
        damageType: type,
      ),
      playerCombatStats,
      targettedEnemies.first.id,
    );
  }

  // The element Attuned Bolt strikes with: the last banked mote's, or
  // Physical before any mote has been banked. Pure.
  static SkillDamageType attunedType(MoteElement? lastBanked) {
    switch (lastBanked) {
      case MoteElement.fire:
        return SkillDamageType.fire;
      case MoteElement.ice:
        return SkillDamageType.ice;
      case null:
        return SkillDamageType.physical;
    }
  }
}
