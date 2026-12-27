import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3 (vault: Warrior skill tree): spends all Rage (min 50). Requires
// being below 50% HP (SkillGate.belowHalfHealth, at cast only). 3% → 5%
// damage per Rage spent, ignores 50% of Armor, heals 25% of the damage
// dealt. Mastery, Frenzied Rampage: for 6h → 12h after, hits on you give
// double Rage.
class Rampage extends BaseActiveSkill {
  static const skillId = 'warrior-3-rampage';
  static const armorIgnored = 0.5;
  static const healShare = 0.25;

  Rampage({super.id = skillId, required super.data, required super.level});

  // Damage per Rage spent (the damage effect's value).
  double get perRage => data.damageEffect?.valueAtLevel(level) ?? 0.03;

  Duration get frenzyDuration =>
      Duration(minutes: (mastery.tokenStep(6, 12) * 60).round());

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(perRage));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) => description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final spent = context.rageSpent.spent;
    final results = await basicEnemyDamage(
      combatService,
      playerCombatStats,
      targettedEnemies,
      damageMultiplierOverride: perRage * spent,
      armorPiercing: armorIgnored,
    );
    for (final result in results) {
      combatService.bankHeal((result.damageDone * healShare).round());
    }
    if (isMastered) {
      await combatService.statusEffectService.applySelfBuff(
        targetId: context.caster.id,
        encounterId: context.encounterId,
        buff: StatusEffectType.frenziedRampage,
        duration: frenzyDuration,
      );
    }
  }
}
