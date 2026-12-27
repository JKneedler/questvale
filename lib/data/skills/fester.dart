import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3, the Stalker manipulates its status (vault: Rogue skill tree):
// needs a target with at least 5 Poison stacks (gate). Light Poison damage
// (40% → 80%); the Poison's duration resets to full and its attack
// weakening doubles for that time (the festering marker,
// StatusEffectService.isFestering).
// Mastery, Wither: the Festering enemy also loses 2% → 4% Armor per Poison
// stack for that time (Weakness (Physical), strongest wins).
class Fester extends BaseActiveSkill {
  static const skillId = 'rogue-3-fester';

  Fester({super.id = skillId, required super.data, required super.level});

  double get witherPerStack => mastery.tokenStep(0.02, 0.04);

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  // Poison's full duration for this Rogue (Venomcraft and Status Duration
  // included).
  static Duration fullPoison(PlayerCombatStats stats) => Duration(
      milliseconds:
          ((BaseActiveSkill.poisonDuration + stats.poisonDurationBonus)
                      .inMilliseconds *
                  stats.statusDurationMultiplier)
              .round());

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final results =
        await basicEnemyDamage(combatService, playerCombatStats, [target]);
    if (results.isNotEmpty && results.first.didKill) return;
    final statuses = combatService.statusEffectService;
    final duration = fullPoison(playerCombatStats);
    if (!await statuses.resetDotDuration(
        targetId: target.id,
        effectType: StatusEffectType.poison,
        encounterId: context.encounterId,
        duration: duration)) {
      return;
    }
    await statuses.setMarker(target.id, CombatMarkerType.festering,
        stacks: (duration.inMinutes / 60).ceil(), setAt: Clock.now());
    if (!isMastered) return;
    final stacks = await statuses.poisonStacks(target.id);
    await statuses.applyWeakness(
        targetId: target.id,
        encounterId: context.encounterId,
        damageType: DamageType.physical,
        amount: stacks * witherPerStack,
        duration: duration);
  }
}
