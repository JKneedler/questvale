import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 2 (vault: Warrior skill tree): 20 Rage. 160% → 280% Physical to one
// enemy. On an Open target (checked before the hit spends the Opening) it
// also Staggers it: the next attack is pushed back 2h, once per attack.
// Mastery, Exploit: if it kills an Open target, the Opening jumps to 1 → 3
// other enemies that aren't Open.
class Punish extends BaseActiveSkill {
  static const skillId = 'warrior-2-punish';
  static const stagger = Duration(hours: 2);

  Punish({super.id = skillId, required super.data, required super.level});

  // How many enemies Exploit's Opening jumps to (token steps).
  int get exploitJumps => mastery.tokenStep(1, 3).round();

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
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final statuses = combatService.statusEffectService;
    final wasOpen = await statuses.hasMarker(target.id, CombatMarkerType.open);
    final results =
        await basicEnemyDamage(combatService, playerCombatStats, [target]);
    if (!wasOpen) return;
    if (!results.first.didKill) {
      await EnemyAttackSchedulingService(db: combatService.db)
          .pushBack(target.id, stagger);
      return;
    }
    if (!isMastered) return;
    final others = (await combatService.livingEnemies(target.encounterId))
        .where((e) => e.id != target.id);
    var jumps = exploitJumps;
    for (final other in others) {
      if (jumps <= 0) break;
      if (await statuses.hasMarker(other.id, CombatMarkerType.open)) continue;
      await statuses.setMarker(other.id, CombatMarkerType.open);
      jumps--;
    }
  }
}
