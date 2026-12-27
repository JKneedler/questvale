import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';
import 'package:questvale/services/status_effect_service.dart';

// Tier 5, the Stalker's capstone (vault: Rogue skill tree): every enemy's
// Poison jumps to max stacks, and for 24h every enemy in a later fight of
// this quest enters at max Poison (a plague marker on the Rogue, read by
// RogueCombatHooks.catchUp). Deals no damage: no lurk pause.
// Mastery, Black Death: while it lasts, an enemy that dies Poisoned bursts
// for its remaining Poison damage, at 50% → 100%, on every other enemy
// (RogueCombatHooks.onEnemyKilled).
class Plague extends BaseActiveSkill {
  static const skillId = 'rogue-5-plague';
  static const lasts = Duration(hours: 24);

  Plague({super.id = skillId, required super.data, required super.level});

  double get blackDeathShare => mastery.tokenStep(0.5, 1.0);

  @override
  String get description => data.description;

  // Puts [enemy]'s Poison at the Rogue's cap, once (marks it plagued).
  static Future<void> maxPoison(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      Enemy enemy,
      String encounterId) async {
    await BaseActiveSkill.poisonOn(
        combatService, playerCombatStats, enemy, encounterId,
        stacks: playerCombatStats.poisonStackCap);
    await combatService.statusEffectService
        .setMarker(enemy.id, CombatMarkerType.plagued);
  }

  // Black Death's raw burst: every tick left of [stacks] × [tickDamage],
  // at [share]. Pure.
  static double burst(
      {required int stacks,
      required double tickDamage,
      required Duration remaining,
      required double share}) {
    final every = StatusEffectService.poisonTickInterval.inMilliseconds;
    if (remaining <= Duration.zero || stacks <= 0) return 0;
    final ticks = (remaining.inMilliseconds / every).ceil();
    return stacks * tickDamage * ticks * share;
  }

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    for (final enemy in targettedEnemies) {
      await maxPoison(
          combatService, playerCombatStats, enemy, context.encounterId);
    }
    final statuses = combatService.statusEffectService;
    await statuses.setMarker(context.caster.id, CombatMarkerType.plague,
        stacks: lasts.inHours,
        setAt: Clock.now(),
        refId: await RogueCombatHooks.questOf(statuses, context.encounterId));
  }
}
