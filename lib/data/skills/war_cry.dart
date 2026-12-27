import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 1 (vault: Warrior skill tree): 10 Rage, 1 AP. A 12h self-buff:
// +20% → 40% damage, pooled with the other +% lines on every hit
// (StatusEffectService.selfBuffDamageBonus). Recasting refreshes it.
// Mastery, Rising Fury: while it lasts each direct enemy attack adds +3%,
// up to +15% → +30% (WarriorCombatHooks; stacks − 1 = attacks counted).
class WarCry extends BaseActiveSkill {
  static const skillId = 'warrior-1-war_cry';
  static const duration = Duration(hours: 12);

  WarCry({super.id = skillId, required super.data, required super.level});

  static const furyPerHit = 0.03;

  // Rising Fury's most added on top (token steps).
  double get furyCap => mastery.tokenStep(0.15, 0.3);

  double get damageBonus =>
      data.statusMagnitude(StatusEffectType.warCry)?.valueAtLevel(level) ?? 0.2;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(damageBonus));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) => description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    await combatService.statusEffectService.applySelfBuff(
      targetId: context.caster.id,
      encounterId: context.encounterId,
      buff: StatusEffectType.warCry,
      duration: duration,
      magnitude: damageBonus,
    );
  }
}
