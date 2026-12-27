import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 4, the Trickster's area skill (vault: Rogue skill tree): rigs every
// enemy that isn't already rigged with a Smoke Bomb: its next attack lands
// at half damage, and each is a sprung trick (+25 Shadow; re-arms under
// Overflow at a full bar). Not an attack.
// Mastery, Vanishing Act: for 2h → 4h after the bomb, none of the
// Rogue's hits pause the Shadow refill (RogueCombatHooks.castRestartsLurk).
class SmokeBomb extends BaseActiveSkill {
  static const skillId = 'rogue-4-smoke_bomb';

  SmokeBomb({super.id = skillId, required super.data, required super.level});

  Duration get vanishingAct =>
      Duration(minutes: (mastery.tokenStep(2, 4) * 60).round());

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    for (final enemy in targettedEnemies) {
      // A trick already set stays: the bomb doesn't undo a Mirror.
      if (await statuses.hasMarker(enemy.id, CombatMarkerType.rigged)) {
        continue;
      }
      await statuses.rig(enemy.id, RogueTrick.smokeBomb);
    }
    if (!isMastered) return;
    await statuses.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.vanishingAct,
      duration: vanishingAct,
    );
  }
}
