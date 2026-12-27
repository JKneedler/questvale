import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';

// Tier 5 capstone (vault: Warrior skill tree): all Rage (min 80), needs
// below 50% HP. One enemy takes 6% → 10% damage per Rage spent, +10% per
// Frenzy stack (all consumed) and +1% per 1% of the Warrior's HP missing
// (both +% lines); it heals 100% of the damage dealt. Mastery, Death's
// Door: cast at or below 10% → 25% HP, it deals double damage.
class Deathblow extends BaseActiveSkill {
  static const skillId = 'warrior-5-deathblow';
  static const perFrenzyStack = 0.1;

  Deathblow({super.id = skillId, required super.data, required super.level});

  double get perRage => data.damageEffect?.valueAtLevel(level) ?? 0.06;

  double get deathsDoor => isMastered ? mastery.tokenStep(0.10, 0.25) : 0;

  // The missing-HP line for [currentHealth] of [maxHealth]. Pure.
  static double missingHealthLine(int currentHealth, int maxHealth) =>
      maxHealth <= 0 ? 0 : (1 - currentHealth / maxHealth).clamp(0.0, 1.0);

  // Whether Death's Door doubles the hit at [threshold]. Pure.
  static bool atDeathsDoor(
          int currentHealth, int maxHealth, double threshold) =>
      threshold > 0 && currentHealth <= maxHealth * threshold;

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
    if (targettedEnemies.isEmpty) return;
    final statuses = combatService.statusEffectService;
    final id = context.caster.id;
    final frenzy = await WarriorCombatHooks.frenzyStacks(statuses, id);
    if (frenzy > 0) await statuses.removeEffect(id, StatusEffectType.frenzy);
    final hp = context.caster.currentHealth;
    final max = playerCombatStats.maxHealth;
    final doubled = atDeathsDoor(hp, max, deathsDoor);
    final results = await basicEnemyDamage(
      combatService,
      playerCombatStats,
      [targettedEnemies.first],
      damageMultiplierOverride:
          perRage * context.rageSpent.spent * (doubled ? 2 : 1),
      extraDamageLines: [
        if (frenzy > 0) perFrenzyStack * frenzy,
        missingHealthLine(hp, max),
      ],
    );
    combatService.bankHeal(results.first.damageDone);
  }
}
