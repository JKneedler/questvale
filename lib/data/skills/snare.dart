import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Trickster → Assassin bridge (vault: Rogue skill tree): rigs
// one enemy; when it attacks it's caught, the attack lands at 75% (the
// trick's share in the damage-reduction pool) and it's Exposed for 8h.
// RogueCombatHooks.onPlayerHit springs it. Not an attack.
// Mastery, Deadfall: if the enemy is below 30% → 50% health when it
// springs, the Rogue's next ambush on it costs only the minimum Shadow
// (the deadfall marker; Ambush.deadfall).
class Snare extends BaseActiveSkill {
  static const skillId = 'rogue-2-snare';
  static const exposedFor = Duration(hours: 8);

  Snare({super.id = skillId, required super.data, required super.level});

  // Deadfall's health threshold.
  double get deadfallThreshold => mastery.tokenStep(0.3, 0.5);

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    for (final enemy in targettedEnemies) {
      await combatService.statusEffectService.rig(enemy.id, RogueTrick.snare);
    }
  }
}
