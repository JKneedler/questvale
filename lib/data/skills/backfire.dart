import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3, the Trickster's answer to lone bosses (vault: Rogue skill tree):
// rigs one enemy; its next attack hits itself, at full size and its own
// type (a redirect: no crit, no lifesteal, only Redirect Damage %).
// RogueCombatHooks.decideAttack springs it. Not an attack.
// Mastery, Double Cross: after hitting itself the enemy is left rigged
// with a free Tripwire, which springs for +0% → +50% damage (tokens).
class Backfire extends BaseActiveSkill {
  static const skillId = 'rogue-3-backfire';

  Backfire({super.id = skillId, required super.data, required super.level});

  // Double Cross's Tripwire bonus, as a percent.
  int get doubleCrossBonus => mastery.tokenStep(0, 50).round();

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    for (final enemy in targettedEnemies) {
      await combatService.statusEffectService
          .rig(enemy.id, RogueTrick.backfire);
    }
  }
}
