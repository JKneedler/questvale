import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Warrior skill tree): a Shield of 15% → 35% of max HP for
// 12h. While it holds, hits that land on it give +25% Rage — marked by the
// Braced self-buff, which ends with the shield (WarriorCombatHooks).
class Brace extends BaseActiveSkill {
  static const skillId = 'warrior-1-brace';
  static const shieldDuration = Duration(hours: 12);
  // Extra Rage on hits that land on Brace's shield.
  static const rageBonus = 0.25;

  Brace({super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.shieldEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) => data
      .description
      .replaceAll('x% of Max HP', '${realShieldAmount(playerCombatStats)} HP');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    await statuses.applyShield(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      magnitude: realShieldAmount(playerCombatStats),
      duration: shieldDuration,
      maxMagnitude: playerCombatStats.shieldCap,
    );
    await statuses.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.braced,
      duration: shieldDuration,
    );
  }
}
