import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Duelist's spender (vault: Mage skill tree). Needs one Fire
// and one Ice mote, spends one of each, and hits one enemy for a Fire part
// and an Ice part: one crit roll, each part resisted on its own, and each
// part can react (Thermal Shock) on its own. A hybrid, so it generates no
// mote.
class FrostfireSpark extends BaseActiveSkill {
  FrostfireSpark({
    super.id = 'mage-2-frostfire_spark',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  // The template reads "x% Fire and y% Ice": each part's real amount.
  @override
  String combatDescription(PlayerCombatStats playerCombatStats) {
    final parts = hybridParts();
    String amount(int i) => i < parts.length
        ? '${(parts[i].damageMultiplier * playerCombatStats.attackPowerFor(parts[i].damageType)).round()}'
        : '0';
    return data.description
        .replaceFirst('x%', amount(0))
        .replaceFirst('x%', amount(1));
  }

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    if (!isMastered) {
      await hybridEnemyDamage(
          combatService, playerCombatStats, targettedEnemies.first);
      return;
    }

    // Seeking Spark (Mastery): each part finds an enemy it can react with
    // — the Fire part a charged Slowed/Frozen one, the Ice part a charged
    // Burning one — or else strikes the target. One crit roll for the
    // cast; each part's damage grows ×1 → ×1.5 with tokens.
    final statuses = combatService.statusEffectService;
    final living = await combatService.livingEnemies(context.encounterId);
    final target = targettedEnemies.first;
    Future<bool> fireReacts(Enemy e) async =>
        await statuses.isCharged(e.id, StatusEffectType.slow) ||
        await statuses.isCharged(e.id, StatusEffectType.freeze);
    Future<bool> iceReacts(Enemy e) async =>
        statuses.isCharged(e.id, StatusEffectType.burn);
    final crit = combatService.rollCrit(playerCombatStats);
    for (final part in hybridParts(scale: mastery.tokenStep(1.0, 1.5))) {
      final reacts =
          part.damageType == SkillDamageType.fire ? fireReacts : iceReacts;
      final candidates = <Enemy>[];
      for (final e in living) {
        if (await reacts(e)) candidates.add(e);
      }
      final aim = seekTarget(target, candidates);
      final fresh = await combatService.enemyRepository.getEnemyById(aim.id);
      if (fresh.currentHealth <= 0) continue;
      await combatService.applyDamage(part, playerCombatStats, aim.id,
          isCrit: crit);
    }
  }

  // Where a Seeking part lands: the chosen target if it can react, else
  // the first enemy that can, else the target. Pure.
  static Enemy seekTarget(Enemy target, List<Enemy> canReact) {
    if (canReact.any((e) => e.id == target.id)) return target;
    return canReact.isNotEmpty ? canReact.first : target;
  }
}
