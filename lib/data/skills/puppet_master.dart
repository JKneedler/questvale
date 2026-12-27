import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 5, the Trickster's capstone (vault: Rogue skill tree): a 12h stance.
// Every enemy attack is turned onto another enemy at random; a lone enemy
// hits itself at 50% (RogueCombatHooks.decideAttack). Not sprung tricks:
// no Shadow, and Smoke and Mirrors waits until the stance ends.
// Mastery, Strings Attached: each turned attack Exposes the enemy it hits
// for 2h → 6h.
class PuppetMaster extends BaseActiveSkill {
  static const skillId = 'rogue-5-puppet_master';
  static const lasts = Duration(hours: 12);
  static const loneShare = 0.5;

  PuppetMaster({super.id = skillId, required super.data, required super.level});

  Duration get stringsAttached =>
      Duration(minutes: (mastery.tokenStep(2, 6) * 60).round());

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.puppetMaster,
      duration: lasts,
    );
  }
}
