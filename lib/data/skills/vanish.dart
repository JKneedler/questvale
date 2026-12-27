import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Tier 2, the dip after a strike (vault: Rogue skill tree): ends the lurk
// delay now (the refill starts at once), and for 12h the next attack on the
// Rogue deals 30% → 40% less. A self-buff, so not an attack.
// Mastery, Smoke and Mirrors: that attack misses entirely instead, and the
// attacker is Exposed for 2h → 6h (RogueCombatHooks.decideAttack). The
// buff's stacks say which: 1 = softened, 2 = a miss.
class Vanish extends BaseActiveSkill {
  static const skillId = 'rogue-2-vanish';
  static const duration = Duration(hours: 12);
  static const softens = 1;
  static const misses = 2;

  Vanish({super.id = skillId, required super.data, required super.level});

  double get damageReduction =>
      data.statusMagnitude(StatusEffectType.vanish)?.valueAtLevel(level) ?? 0.3;

  Duration get exposeAfterMiss =>
      Duration(minutes: (mastery.tokenStep(2, 6) * 60).round());

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(damageReduction));

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    await ShadowService(characterRepository: combatService.characterRepository)
        .endLurk(context.caster.id);
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.vanish,
      duration: duration,
      stacks: isMastered ? misses : softens,
      magnitude: damageReduction,
    );
  }
}
