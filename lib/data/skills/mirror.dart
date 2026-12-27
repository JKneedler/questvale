import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Trickster's defining piece (vault: Rogue skill tree): rigs
// one enemy; its next attack hits a random other enemy instead, at full
// size with its own type (a redirect: no crit, no lifesteal, only Redirect
// Damage %). With no other enemy alive it fizzles: the attack hits the
// Rogue and no Shadow is refilled. RogueCombatHooks.decideAttack springs
// it. Not an attack.
// Mastery, Turncoat: the enemy that was hit turns, and its next attack also
// goes at the Mirrored enemy at 50% → 100% of its size (no Shadow).
class Mirror extends BaseActiveSkill {
  static const skillId = 'rogue-2-mirror';

  Mirror({super.id = skillId, required super.data, required super.level});

  // Turncoat's share of the turned attack, as a percent.
  int get turncoatPercent => mastery.tokenStep(50, 100).round();

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    for (final enemy in targettedEnemies) {
      await combatService.statusEffectService.rig(enemy.id, RogueTrick.mirror);
    }
  }
}
