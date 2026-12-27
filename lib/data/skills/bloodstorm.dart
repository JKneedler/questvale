import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';

// Tier 4 (vault: Warrior skill tree): 50 Rage. 150% → 250% Physical to
// every enemy, healing 20% of each hit, +10% damage per Frenzy stack held
// (a +% line; the stacks stay). Mastery, Feeding Frenzy: each enemy it
// kills adds 1 → 2 Frenzy stacks, even below the cap.
class Bloodstorm extends BaseActiveSkill {
  static const skillId = 'warrior-4-bloodstorm';
  static const healShare = 0.2;
  static const perFrenzyStack = 0.1;

  Bloodstorm({super.id = skillId, required super.data, required super.level});

  int get stacksPerKill => isMastered ? mastery.tokenStep(1, 2).round() : 0;

  @override
  String get description => data.description
      .replaceAll('x%', percentText(data.damageEffect?.valueAtLevel(level)));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description
          .replaceAll('x%', '${realDamageAmount(playerCombatStats)}');

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final id = context.caster.id;
    final frenzy = await WarriorCombatHooks.frenzyStacks(statuses, id);
    final results = await basicEnemyDamage(
      combatService,
      playerCombatStats,
      targettedEnemies,
      extraDamageLines: [if (frenzy > 0) perFrenzyStack * frenzy],
    );
    var kills = 0;
    for (final result in results) {
      combatService.bankHeal((result.damageDone * healShare).round());
      if (result.didKill) kills++;
    }
    if (kills > 0 && stacksPerKill > 0) {
      await WarriorCombatHooks.addFrenzy(statuses,
          characterId: id,
          encounterId: context.encounterId,
          add: kills * stacksPerKill,
          perStack: playerCombatStats.statModifierStats.frenzyPerStack);
    }
  }
}
