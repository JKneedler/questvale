import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Warrior skill tree): 150% → 300% Physical to one enemy,
// Rage-free — the bread-and-butter hit while the bar is empty.
// Mastery, Relentless: a kill resets its cooldown, and with tokens the next
// Heavy Blow after that reset deals +0% → +50% (a Relentless marker on the
// Warrior, spent by it).
class HeavyBlow extends BaseActiveSkill {
  static const skillId = 'warrior-1-heavy_blow';

  HeavyBlow({super.id = skillId, required super.data, required super.level});

  // The next Heavy Blow's bonus after a reset, as a percent.
  int get relentlessPercent => mastery.tokenStep(0, 50).round();

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final casterId = context.caster.id;
    final relentless =
        await statuses.getMarker(casterId, CombatMarkerType.relentless);
    if (relentless != null) {
      await statuses.clearMarker(casterId, CombatMarkerType.relentless);
    }
    final base = data.damageEffect?.valueAtLevel(level) ?? 1;
    final results = await basicEnemyDamage(
        combatService, playerCombatStats, targettedEnemies,
        damageMultiplierOverride: base * (1 + (relentless?.stacks ?? 0) / 100));
    if (!isMastered || results.isEmpty || !results.first.didKill) return;
    await combatService.scheduledTimerRepository.deleteTimersByOwnerId(
        CombatService.cooldownOwnerId(casterId, data.id));
    if (relentlessPercent > 0) {
      await statuses.setMarker(casterId, CombatMarkerType.relentless,
          stacks: relentlessPercent);
    }
  }
}
