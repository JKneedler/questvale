import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';

// Tier 5 capstone (vault: Warrior skill tree): 30 Rage. Every enemy's next
// attack is pulled to the pull floor (~5 min), so they land together; each
// is Rallied: its hit gives double Rage and leaves a double Opening
// (WarriorCombatHooks). Mastery, Rallying Banner: for 12h → 24h every
// enemy that hits the Warrior is left Open twice.
class CallToArms extends BaseActiveSkill {
  static const skillId = 'warrior-5-call_to_arms';

  CallToArms({super.id = skillId, required super.data, required super.level});

  Duration get bannerDuration =>
      Duration(minutes: (mastery.tokenStep(12, 24) * 60).round());

  @override
  String get description => data.description;

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) => description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final engine = EnemyAttackSchedulingService(db: combatService.db);
    final statuses = combatService.statusEffectService;
    for (final enemy in targettedEnemies) {
      if (enemy.currentHealth <= 0) continue;
      await engine.pullForward(enemy.id);
      await statuses.setMarker(enemy.id, CombatMarkerType.rallied);
    }
    if (isMastered) {
      await statuses.applySelfBuff(
        targetId: context.caster.id,
        encounterId: context.encounterId,
        buff: StatusEffectType.rallyingBanner,
        duration: bannerDuration,
      );
    }
  }
}
