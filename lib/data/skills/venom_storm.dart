import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';

// Tier 4, the Stalker's area skill (vault: Rogue skill tree): bursts every
// Dormant Toxin in play, then 3 → 5 Poison stacks on every enemy. Deals no
// damage itself, so it doesn't pause the Shadow refill.
// Mastery, Neurotoxin: enemies at max Poison after the storm have their
// next attack weakened by an extra 50% → 80%.
class VenomStorm extends BaseActiveSkill {
  static const skillId = 'rogue-4-venom_storm';

  VenomStorm({super.id = skillId, required super.data, required super.level});

  int get stacks =>
      (data.statusMagnitude(StatusEffectType.poison)?.valueAtLevel(level) ?? 3)
          .round();

  int get neurotoxinPercent => mastery.tokenStep(50, 80).round();

  @override
  String get description => data.description.replaceAll('x ', '$stacks ');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final hooks = combatService.castHooks;
    final statuses = combatService.statusEffectService;
    for (final enemy in targettedEnemies) {
      if (hooks is RogueCombatHooks) {
        await hooks.burstDormantToxin(
            combatService, enemy, context.encounterId);
      }
      await BaseActiveSkill.poison(
          combatService, playerCombatStats, enemy, context,
          stacks: stacks);
    }
    if (!isMastered) return;
    for (final enemy in targettedEnemies) {
      if (await statuses.poisonStacks(enemy.id) >=
          playerCombatStats.poisonStackCap) {
        await statuses.setMarker(enemy.id, CombatMarkerType.neurotoxin,
            stacks: neurotoxinPercent);
      }
    }
  }
}
