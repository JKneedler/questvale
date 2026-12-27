import 'dart:math';

import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Pyromancer's engine (vault: Mage skill tree): spends every
// banked Fire mote to put Burn stacks on one enemy instead of dealing
// damage (2 per mote). Each stack burns for this skill's own per-stack
// size (its statusMagnitude), which grows with level.
class Kindle extends BaseActiveSkill {
  static const stacksPerMote = 2;

  Kindle({
    super.id = 'mage-2-kindle',
    required super.data,
    required super.level,
  });

  double get percentPerStack =>
      data.statusMagnitude(StatusEffectType.burn)?.valueAtLevel(level) ??
      BaseActiveSkill.burnTickPercentOfAttackPower;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(percentPerStack));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description.replaceAll('x% of attack power',
          '${max(1, (percentPerStack * playerCombatStats.fireAttackPower).round())}');

  // The stacks a cast spending [motes] Fire motes puts on. Pure.
  static int stacksFor(int motes) => max(0, motes) * stacksPerMote;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    await BaseActiveSkill.burn(
        combatService, playerCombatStats, targettedEnemies.first, context,
        stacks: stacksFor(context.moteResult.motesConsumed),
        percentOfAttackPower: percentPerStack);
  }
}
