import 'dart:math';

import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Stalker's defining piece (vault: Rogue skill tree): plants a
// dormant dose (the dormantToxin marker, set now with 1 stack) that ripens
// +1 stack per hour up to 8. The Rogue's next cast hit on the enemy bursts
// it into that many Poison stacks (RogueCombatHooks.afterCastHit); each
// ticks for 4% → 6% of attack power. Deals no damage, so not an attack.
// Recasting replants it at 1.
// Mastery, Ripe Venom: a dose that ripened 4h or more also applies Poison
// Weakness, 20% → 40%, for 8h when it bursts.
class DormantToxin extends BaseActiveSkill {
  static const skillId = 'rogue-2-dormant_toxin';
  static const maxStacks = 8;
  static const ripeHours = 4;
  static const ripeWeaknessDuration = Duration(hours: 8);

  DormantToxin({super.id = skillId, required super.data, required super.level});

  double get percentPerStack =>
      data.statusMagnitude(StatusEffectType.poison)?.valueAtLevel(level) ??
      BaseActiveSkill.poisonTickPercentOfAttackPower;

  double get ripeWeakness => mastery.tokenStep(0.2, 0.4);

  // The dose's stacks at [now]: its planted stacks plus one per whole hour
  // since, up to 8. Pure.
  static int ripened(CombatMarker marker, DateTime now) {
    final since = marker.setAt;
    final hours = since == null || now.isBefore(since)
        ? 0
        : now.difference(since).inHours;
    return min(maxStacks, marker.stacks + hours);
  }

  // Whether the dose has ripened [ripeHours] or more. Pure.
  static bool isRipe(CombatMarker marker, DateTime now) {
    final since = marker.setAt;
    return since != null && now.difference(since).inHours >= ripeHours;
  }

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(percentPerStack));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    for (final enemy in targettedEnemies) {
      await combatService.statusEffectService.setMarker(
          enemy.id, CombatMarkerType.dormantToxin,
          stacks: 1, setAt: Clock.now());
    }
  }
}
